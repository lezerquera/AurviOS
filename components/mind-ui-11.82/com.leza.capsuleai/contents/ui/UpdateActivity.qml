import org.kde.ki18n
import QtQuick
import QtQuick.Controls
import QtQuick.Window
import QtQuick.Layouts
ColumnLayout {
    id: root
    property var evidence: ({})
    readonly property var activity: evidence.activity || ({packages:[],checks:[],log:[],task:null})
    property bool opened: false
    property bool technical: false
    readonly property string batch: evidence.batch || ""
    onBatchChanged: { opened=false; technical=false }
    Timer {
        id: layoutTargets
        interval: 140
        onTriggered: { activityToggle.locate(); techToggle.locate() }
    }
    Connections {
        target: root.Window.window
        function onVisibleChanged() { layoutTargets.restart() }
    }
    spacing: 6
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        ChatButton {
            id: activityToggle
            objectName: "updateActivityToggle"
            function locate() {
                if (!visible) return
                const p=mapToGlobal(width/2,height/2)
                console.warn("CAPSULE_UPDATE_TARGET activity",Math.round(p.x),Math.round(p.y))
            }
            onVisibleChanged: layoutTargets.restart()
            text: root.opened ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide update activity") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View update activity")
            onClicked: {
                root.opened=!root.opened
                layoutTargets.restart()
                console.warn("CAPSULE_UPDATE_DETAIL",root.batch,root.evidence.seq,root.opened)
            }
        }
        ChatButton {
            id: techToggle
            objectName: "updateTechnicalToggle"
            function locate() {
                if (!visible) return
                const p=mapToGlobal(width/2,height/2)
                console.warn("CAPSULE_UPDATE_TARGET technical",Math.round(p.x),Math.round(p.y))
            }
            onVisibleChanged: layoutTargets.restart()
            visible: root.opened
            text: root.technical ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide technical log") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View technical log")
            onClicked: {
                root.technical=!root.technical
                console.warn("CAPSULE_UPDATE_TECHNICAL",root.batch,root.evidence.seq,root.technical)
            }
        }
    }
    ColumnLayout {
        visible: root.opened
        Layout.fillWidth: true
        spacing: 5
        Text { text:"Paquetes del lote"; color:"#e3f5fc"; font.bold:true; font.pixelSize:15 }
        Repeater {
            model: root.activity.packages
            delegate: ColumnLayout {
                id: row
                required property var modelData
                readonly property bool installed: modelData.state === "Instalado"
                readonly property bool active: ["En curso","In progress"].includes(modelData.state)
                Layout.fillWidth: true
                spacing: 3
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: row.modelData.name
                        color: "#dbeef6"; font.pixelSize: 14
                    }
                    Text {
                        visible: row.width > 390
                        textFormat: Text.PlainText
                        text: row.modelData.fromVersion && row.modelData.toVersion ?
                              row.modelData.fromVersion+" → "+row.modelData.toVersion : ""
                        color: "#9cb7c7"; font.pixelSize: 13
                    }
                    Text {
                        Layout.preferredWidth: 95
                        horizontalAlignment: Text.AlignRight
                        text: row.modelData.state
                        color: row.active ? "#ffd394" : row.installed ? "#9bdae6" : "#9cb7c7"
                        font.pixelSize: 13
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 2
                    radius: 1
                    color: row.installed ? "#72d7cf" : "#284759"
                    // Un indicador sin porcentaje no pretende representar avance medido.
                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        visible: row.active
                        width: Math.min(20, parent.width)
                        height: parent.height
                        radius: 1
                        color: "#ffd394"
                    }
                }
            }
        }
        Text {
            visible: !root.activity.packages.length
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The available evidence does not yet identify the packages.")
            color:"#9cb7c7"; wrapMode:Text.Wrap; Layout.fillWidth:true
        }
        Text {
            visible: !!root.activity.task
            text: root.activity.task ? "Tarea posterior · "+root.activity.task.name+" — "+root.activity.task.state : ""
            color:"#dbeef6"; font.pixelSize:14; wrapMode:Text.Wrap; Layout.fillWidth:true; textFormat:Text.PlainText
        }
        Text {
            visible: root.activity.checks.length>0
            text: "Comprobaciones"; color:"#e3f5fc"; font.bold:true; font.pixelSize:15
        }
        Repeater {
            model:root.activity.checks
            delegate: Text {
                required property var modelData
                Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
                font.pixelSize:13
                color:["Sin verificar","Not verified"].includes(modelData.state)?"#ffd394":"#9cb7c7"
                text:modelData.label+" · "+modelData.state
            }
        }
        Text {
            visible:root.technical
            Layout.fillWidth:true; wrapMode:Text.WrapAnywhere; textFormat:Text.PlainText
            color:"#9cb7c7"; font.pixelSize:12; font.family:"monospace"
            text: root.activity.log.join("\n")
        }
    }
    onEvidenceChanged: {
        layoutTargets.restart()
        if(opened && evidence.seq)
            console.warn("CAPSULE_UPDATE_DETAIL_LIVE",batch,evidence.seq,
                         (evidence.activity || activity).packages.map(p=>p.state).join(","),
                         evidence.activity && evidence.activity.task ? evidence.activity.task.state : "-",
                         evidence.activity ? evidence.activity.checks.length : 0)
    }
}
