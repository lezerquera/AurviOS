import org.kde.kirigami as Kirigami
import Aurvi.Studio 1.0 as Studio
import QtQuick 2.15
import QtQuick.Layouts 1.15
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support

// Capsule Quick 1.0.13 — tira de acciones rápidas para la barra superior.
// Sin polling ni temporizadores: cada botón ejecuta su comando y listo.
// Los tooltips usan el tooltip nativo de Plasma (ventana propia del shell),
// que nunca queda recortado por el panel.
// v1.0.10: fondo oscuro neutro (corrige el blanco de v1.0.9 en paneles oscuros).
// v1.0.13: aurora boreal animada — tres bandas de color (verde, cyan, violeta/magenta)
// fluyendo suavemente dentro de la cápsula.
// v1.0.12: más movimiento en la aurora (no más intensidad).
// v1.0.13: la cápsula SIEMPRE llena el ancho disponible (sin opción en
// configuración, para evitar el caché del esquema en Plasma).
PlasmoidItem {
    id: root
    Studio.PopupStyle { id: popupStyle }
    Studio.InteractionResolver { id: interaction; consumer: "quick"; reportLocal: true; reportGeneral: false }
    readonly property var interactionSpec: interaction.spec
    readonly property bool interactionMotionAllowed: Kirigami.Units.longDuration > 1

    Plasmoid.backgroundHints: PlasmaCore.Types.ShadowBackground | PlasmaCore.Types.ConfigurableBackground
    preferredRepresentation: compactRepresentation

    readonly property real logicalWidth: Plasmoid.containment.screenGeometry.width
    readonly property bool narrowOutput: logicalWidth > 0 && logicalWidth < 1540

    // Preferred width is independent of the number currently visible: no feedback loop.
    property real aurviQuickBudget: -1
    readonly property int actionWidth: narrowOutput ? 29 : 36
    readonly property var enabledActions: [
        {id:"capture", group:0, icon:"camera-photo", label:i18n("Spectacle · screenshot"), command:"spectacle", enabled:Plasmoid.configuration.showCapture !== false},
        {id:"region", group:0, icon:"edit-select", label:i18n("Region → clipboard"), command:"spectacle -r -b -c", enabled:Plasmoid.configuration.showRegion !== false},
        {id:"mic", group:1, icon:"audio-input-microphone", label:i18n("Mute / unmute microphone"), command:"wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", enabled:Plasmoid.configuration.showMic !== false},
        {id:"lock", group:1, icon:"system-lock-screen", label:i18n("Lock screen"), command:"loginctl lock-session", enabled:Plasmoid.configuration.showLock !== false},
        {id:"term", group:2, icon:"utilities-terminal", label:"Terminal (Yakuake / Konsole)", command:"sh -c 'qdbus org.kde.yakuake /yakuake/window org.kde.yakuake.toggleWindowState 2>/dev/null || konsole'", enabled:Plasmoid.configuration.showTerm !== false},
        {id:"monitor", group:2, icon:"utilities-system-monitor", label:"Aurvi Vigía", command:"/usr/bin/capsule-vigia-ui", enabled:Plasmoid.configuration.showMonitor !== false},
        {id:"calc", group:2, icon:"accessories-calculator", label:i18n("Calculator"), command:"kcalc", enabled:Plasmoid.configuration.showCalc !== false},
        {id:"files", group:2, icon:"system-file-manager", label:i18n("Files"), command:"dolphin", enabled:Plasmoid.configuration.showFiles !== false}
    ].filter(a=>a.enabled)
    function rowWidth(count, overflow) {
        let n=count, dividers=0;
        for(let i=1;i<count;i++) if(enabledActions[i].group!==enabledActions[i-1].group)dividers++;
        const buttons=n+(overflow?1:0), items=buttons+dividers;
        return buttons*actionWidth+dividers*10+Math.max(0,items-1)*2;
    }
    readonly property real aurviQuickNaturalWidth: enabledActions.length ? rowWidth(enabledActions.length,false)+16 : 0
    readonly property real aurviQuickMinimumWidth: enabledActions.length ? actionWidth+8 : 0
    property var overflowActions: []
    function openOverflow() {
        if(expanded) { expanded=false; return; }
        const compact=compactRepresentationItem;
        if(!compact || !compact.hasOverflow) return;
        overflowActions=enabledActions.slice(compact.visibleCount);
        expanded=true;
    }
    property string defaultTip: i18n("Quick · quick actions")
    property string currentTip: defaultTip
    toolTipMainText: currentTip
    toolTipSubText: "v1.0.13 · Spectacle · micrófono · bloqueo · apps"

    function showTip(t) { currentTip = t; }
    function hideTip() { currentTip = defaultTip; }

    Plasma5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => { disconnectSource(sourceName); }
    }

    function runCommand(cmd) {
        if (cmd) executable.connectSource(cmd);
    }

    component Divider: Item {
        width: 10
        height: 36
        Rectangle {
            width: 1
            height: 20
            anchors.centerIn: parent
            color: Qt.rgba(1, 1, 1, 0.20)
        }
    }

    compactRepresentation: Item {
        id: quickCompact
        property var aurviStudioSurface: null
        // La tira mide solo lo que ocupan los botones.
        Layout.minimumWidth: root.aurviQuickMinimumWidth
        Layout.preferredWidth: root.aurviQuickBudget<0 ? root.aurviQuickNaturalWidth :
            Math.max(Layout.minimumWidth,Math.min(root.aurviQuickNaturalWidth,root.aurviQuickBudget))
        // Actual allocation can be tighter in foreign/unsupported layouts.
        // Shrink immediately; grow only after the width has settled.
        readonly property int fitCount: {
            if(!root.enabledActions.length)return 0;
            const w=width;
            if(root.rowWidth(root.enabledActions.length,false)+8<=w)return root.enabledActions.length;
            let n=0;
            for(let i=1;i<root.enabledActions.length;i++)
                if(root.rowWidth(i,true)+8<=w)n=i;
            return n;
        }
        property int visibleCount: 0
        readonly property bool hasOverflow: visibleCount<root.enabledActions.length
        onFitCountChanged: {
            if(fitCount<visibleCount){growDelay.stop();visibleCount=fitCount}
            else if(fitCount>visibleCount)growDelay.restart()
        }
        Component.onCompleted: visibleCount=fitCount
        Timer { id: growDelay; interval: 220; repeat: false; onTriggered: quickCompact.visibleCount=quickCompact.fitCount }
        readonly property var visibleItems: {
            const result=[];
            for(let i=0;i<Math.min(visibleCount,root.enabledActions.length);i++){
                const a=root.enabledActions[i];
                if(i>0&&a.group!==root.enabledActions[i-1].group)result.push({divider:true,id:"divider"+i});
                result.push(a);
            }
            return result;
        }
        Layout.minimumHeight: 40
        Layout.preferredHeight: 40


        // Fondo propio de la tira: cápsula oscura neutra que se integra
        // con paneles oscuros (v1.0.10: corrige el fondo blanco de v1.0.9).
        Rectangle {
            id: capsuleBody
            objectName: "aurviStudioOwnedSurface"
            x: (parent.width-width)/2
            y: (parent.height-height)/2
            width: quickCompact.aurviStudioSurface ? quickCompact.aurviStudioSurface.w : parent.width - 4
            height: quickCompact.aurviStudioSurface ? quickCompact.aurviStudioSurface.h : 38
            radius: 19
            topLeftRadius: quickCompact.aurviStudioSurface ? quickCompact.aurviStudioSurface.tl : 19
            topRightRadius: quickCompact.aurviStudioSurface ? quickCompact.aurviStudioSurface.tr : 19
            bottomLeftRadius: quickCompact.aurviStudioSurface ? quickCompact.aurviStudioSurface.bl : 19
            bottomRightRadius: quickCompact.aurviStudioSurface ? quickCompact.aurviStudioSurface.br : 19
            color: Qt.rgba(0, 0, 0, 0.40)
            border.width: quickCompact.aurviStudioSurface ? 0 : 1
            border.color: Qt.rgba(1, 1, 1, 0.18)

            CapsuleAurora {
                objectName: "aurviStudioOwnedAurora"
                anchors.fill: parent
                anchors.margins: 1
                topLeftRadius: quickCompact.aurviStudioSurface ? Math.max(0, quickCompact.aurviStudioSurface.tl - 1) : 18
                topRightRadius: quickCompact.aurviStudioSurface ? Math.max(0, quickCompact.aurviStudioSurface.tr - 1) : 18
                bottomLeftRadius: quickCompact.aurviStudioSurface ? Math.max(0, quickCompact.aurviStudioSurface.bl - 1) : 18
                bottomRightRadius: quickCompact.aurviStudioSurface ? Math.max(0, quickCompact.aurviStudioSurface.br - 1) : 18
            }

        }

        Row {
            id: strip
            objectName: "aurviQuickStrip"
            anchors.centerIn: parent
            spacing: 2
            Repeater {
                model: quickCompact.visibleItems
                delegate: Loader {
                    required property var modelData
                    width: modelData.divider ? 10 : root.actionWidth
                    height: 36
                    sourceComponent: modelData.divider ? dividerComponent : buttonComponent
                    Component { id: dividerComponent; Divider {} }
                    Component {
                        id: buttonComponent
                        QuickButton {
                            objectName: "quick-"+modelData.id
                            host: root
                            iconName: modelData.icon
                            label: modelData.label
                            command: modelData.command
                        }
                    }
                }
            }
            QuickButton {
                id: overflow
                objectName: "aurviQuickOverflow"
                host: root
                visible: quickCompact.hasOverflow
                iconName: "view-more-horizontal"
                label: i18n("More quick actions")
                menuButton: true
                onMenuActivated: root.openOverflow()
            }
        }
    }

    // Native Plasma popup; real controls with accessible text and keyboard.
    fullRepresentation: FocusScope {
        id: overflowPanel
        Studio.PopupNativeFrame { id: nativeFrame; surface: overflowPanel; owner: root; style: popupStyle }
        Layout.minimumWidth: 300
        Layout.preferredWidth: 300
        Layout.minimumHeight: overflowCol.implicitHeight+20
        Layout.preferredHeight: Layout.minimumHeight
        Keys.onEscapePressed: root.expanded=false
        function focusFirst() {
            if(root.expanded&&menuRepeater.count) {
                const first=menuRepeater.itemAt(0);
                if(first)first.forceActiveFocus();
            }
        }
        Connections { target: root; function onExpandedChanged(){if(root.expanded)Qt.callLater(overflowPanel.focusFirst)} }
        Component.onCompleted: Qt.callLater(focusFirst)
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "#ed101b29"
            border.width: 1
            border.color: "#618ea8b9"
            visible: !nativeFrame.ready
        }
        ColumnLayout {
            id: overflowCol
            anchors.fill: parent
            anchors.margins: 10
            spacing: 3
            QQC2.Label { text: i18n("More quick actions"); color:"#e7efff";font.bold:true; Layout.fillWidth:true }
            Repeater {
                id: menuRepeater
                model: root.overflowActions
                delegate: QQC2.Button {
                    required property var modelData
                    objectName: "overflow-"+modelData.id
                    text: modelData.label
                    icon.name: modelData.icon
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    focusPolicy: Qt.StrongFocus
                    function activateAction(){const cmd=modelData.command;root.expanded=false;root.runCommand(cmd)}
                    onClicked: activateAction()
                    Keys.onReturnPressed: activateAction()
                    Keys.onEnterPressed: activateAction()
                }
            }
        }
    }
}
