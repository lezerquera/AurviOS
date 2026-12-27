import org.kde.ki18n
import QtQuick
import QtQuick.Layouts

// Una sola barra: tres fases no equivalen a tercios del tiempo.
Item {
    id: rail
    property var evidence: ({})
    property bool reducedMotion: false
    property bool animate: visible
    implicitHeight: 45
    readonly property var labels: [KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Download"),KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installation"),KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check")]
    readonly property var icons: ["⇩","◇","◈"]
    readonly property var startColors: ["#53f7c5","#55d9ff","#b398ff"]
    readonly property var endColors: ["#61e6f2","#a69cff","#f18add"]
    RowLayout {
        anchors.fill: parent
        spacing: 10
        Repeater {
            model: 3
            delegate: ColumnLayout {
                id: part
                required property int index
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: 5
                readonly property var mark: (rail.evidence.parts || [])[index] || ({state:"idle",value:-1})
                readonly property bool measured: typeof mark.value==="number" && mark.value>=0 && mark.value<=1
                readonly property bool done: mark.state==="done"
                readonly property bool skipped: mark.state==="skipped"
                readonly property bool unmeasured: mark.state==="unmeasured"
                readonly property bool current: mark.state==="active" || mark.state==="waiting"
                readonly property bool partial: mark.state==="attention"
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 8
                    radius: 4
                    color: "#1a2a40"
                    border.color: "#30465c"
                    clip: true
                    Rectangle {
                        height: parent.height
                        width: parent.width*(part.done ? 1 : part.measured ? part.mark.value : 0)
                        radius: 4
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: rail.startColors[part.index] }
                            GradientStop { position: 1; color: rail.endColors[part.index] }
                        }
                        Behavior on width {
                            enabled: !part.done && !rail.reducedMotion && rail.animate
                            NumberAnimation { duration:180; easing.type:Easing.OutCubic }
                        }
                        Repeater {
                            model: 17
                            Rectangle {
                                required property int index
                                width: 1;height: parent.height
                                x: (index+1)*part.width/18
                                color:"#352b3c58"
                            }
                        }
                    }
                    Rectangle {
                        width: 9;height: 9;radius: 4.5
                        visible: part.current && part.measured && part.mark.value<1
                        x: Math.max(0,Math.min(parent.width-width,parent.width*part.mark.value-width/2))
                        color: "#e8ffff"
                    }
                    Rectangle {
                        id: sweep
                        property real pos: 0
                        visible: part.current && !part.measured && !rail.reducedMotion
                        width: Math.min(85,parent.width*.46); height: parent.height
                        x: -width+(parent.width+width)*pos
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position:0;color:"transparent" }
                            GradientStop { position:.48;color:rail.endColors[part.index] }
                            GradientStop { position:1;color:"transparent" }
                        }
                        NumberAnimation on pos {
                            running: sweep.visible && rail.animate && rail.visible
                            from: 0; to: 1; duration: 1500; loops: Animation.Infinite
                        }
                    }
                }
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Math.min(6,rail.width*.012)
                    Text {
                        color: part.done ? "#57f5c0" : part.partial ? "#ffb1da" : part.current ? rail.startColors[part.index] : "#8b9db3"
                        text: part.done ? "✓" : part.skipped || part.unmeasured ? "–" : part.partial ? "!" : rail.icons[part.index]
                        font.pixelSize: rail.width<450?14:19
                    }
                    Text {
                        text: part.skipped ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No download") : part.unmeasured ? (rail.width<450?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No download data"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Download without final data")) : rail.labels[part.index]
                        color: part.done ? "#c4e3e7" : part.current ? "#f5fbff" : part.partial ? "#ffb1da" : "#a1afc2"
                        font.pixelSize: rail.width<450?10.5:13.3
                        font.weight: part.current ? Font.DemiBold : Font.Normal
                        Accessible.name: text+", "+(part.done?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "completed"):part.skipped?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no download"):part.unmeasured?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no final measurement"):part.partial?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "needs attention"):part.current?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "in progress"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "waiting"))
                    }
                }
            }
        }
    }
}
