import QtQuick 2.15
import QtQuick.Layouts 1.15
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

    Plasmoid.backgroundHints: PlasmaCore.Types.ShadowBackground | PlasmaCore.Types.ConfigurableBackground
    preferredRepresentation: compactRepresentation

    readonly property real logicalWidth: Plasmoid.containment.screenGeometry.width
    readonly property bool narrowOutput: logicalWidth > 0 && logicalWidth < 1540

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
        // La tira mide solo lo que ocupan los botones.
        Layout.preferredWidth: strip.implicitWidth + 16
        Layout.minimumHeight: 40
        Layout.preferredHeight: 40


        // Fondo propio de la tira: cápsula oscura neutra que se integra
        // con paneles oscuros (v1.0.10: corrige el fondo blanco de v1.0.9).
        Rectangle {
            id: capsuleBody
            anchors.centerIn: parent
            width: parent.width - 4
            height: 38
            radius: 19
            color: Qt.rgba(0, 0, 0, 0.40)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.18)

            CapsuleAurora {
                anchors.fill: parent
                anchors.margins: 1
                topLeftRadius: 18
                topRightRadius: 18
                bottomLeftRadius: 18
                bottomRightRadius: 18
            }

        }

        Row {
            id: strip
            anchors.centerIn: parent
            spacing: 2

            QuickButton {
                host: root
                iconName: "camera-photo"
                label: i18n("Spectacle · screenshot")
                command: "spectacle"
                visible: plasmoid.configuration.showCapture !== false
            }
            QuickButton {
                host: root
                iconName: "edit-select"
                label: i18n("Region → clipboard")
                command: "spectacle -r -b -c"
                visible: plasmoid.configuration.showRegion !== false
            }

            Divider {}

            QuickButton {
                host: root
                iconName: "audio-input-microphone"
                label: i18n("Mute / unmute microphone")
                command: "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"
                visible: plasmoid.configuration.showMic !== false
            }
            QuickButton {
                host: root
                iconName: "system-lock-screen"
                label: i18n("Lock screen")
                command: "loginctl lock-session"
                visible: plasmoid.configuration.showLock !== false
            }

            Divider {}

            QuickButton {
                host: root
                iconName: "utilities-terminal"
                label: "Terminal (Yakuake / Konsole)"
                command: "sh -c 'qdbus org.kde.yakuake /yakuake/window org.kde.yakuake.toggleWindowState 2>/dev/null || konsole'"
                visible: plasmoid.configuration.showTerm !== false
            }
            QuickButton {
                host: root
                iconName: "utilities-system-monitor"
                label: "Aurvi Vigía"
                command: "/usr/bin/capsule-vigia-ui"
                visible: plasmoid.configuration.showMonitor !== false
            }
            QuickButton {
                host: root
                iconName: "accessories-calculator"
                label: i18n("Calculator")
                command: "kcalc"
                visible: plasmoid.configuration.showCalc !== false
            }
            QuickButton {
                host: root
                iconName: "system-file-manager"
                label: i18n("Files")
                command: "dolphin"
                visible: plasmoid.configuration.showFiles !== false
            }
        }
    }

    // Representación completa (popup). Plasma 6 la necesita definida para que
    // la compacta se muestre bien. De momento es una tarjeta simple.
    fullRepresentation: Item {
        Layout.minimumWidth: 280
        Layout.preferredWidth: 280
        Layout.minimumHeight: 110
        Layout.preferredHeight: 110

        Rectangle {
            anchors.centerIn: parent
            width: 280
            height: 110
            radius: 16
            color: Qt.rgba(0, 0, 0, 0.85)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.25)

            Text {
                anchors.centerIn: parent
                text: i18n("Quick · v1.0.13\neight quick actions in the strip")
                horizontalAlignment: Text.AlignHCenter
                color: "white"
                font.pixelSize: 14
            }
        }
    }
}
