import Aurvi.Studio 1.0 as Studio
import QtQuick
import org.kde.kirigami as Kirigami
Rectangle {
    id: button
    property string label: ''
    property string icon: ''
    property bool accent: false
    property var interactionSpec
    property bool interactionMotionAllowed: false
    signal clicked()
    width: label ? Math.max(54, caption.implicitWidth + 26) : 40
    height: 34
    radius: height / 2
    readonly property color accentTarget: accent ? '#304dd8ff' : '#16ffffff'
    property color displayedAccent: accentTarget
    color: displayedAccent
    border.width: accent ? 1 : 0
    border.color: '#705cddff'
    scale: pressMotion.value
    Studio.MotionValue { id:pressMotion;targetValue:button.interactionMotionAllowed&&mouse.pressed?0.94:1;role:mouse.pressed?"press":"release";spec:button.interactionSpec;motionAllowed:button.interactionMotionAllowed;baseMs:140;preserveHistoricalLinear:true }
    Behavior on displayedAccent { enabled: button.interactionMotionAllowed; ColorAnimation { duration:140 } }
    onAccentTargetChanged: displayedAccent=accentTarget
    onInteractionMotionAllowedChanged: if(!interactionMotionAllowed)displayedAccent=accentTarget
    Text { id: caption; anchors.centerIn: parent; text: button.label; color: 'white'; font.pixelSize: 12 }
    Kirigami.Icon { anchors.centerIn: parent; width: 20; height: 20; source: button.icon; visible: !button.label }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label || icon
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    Studio.InteractionRim {
        anchors.fill: parent
        corner: button.radius; spec: button.interactionSpec
        active: button.enabled && (mouse.containsMouse || mouse.pressed); suppressed: button.accent
        pressed: mouse.pressed; motionAllowed: button.interactionMotionAllowed
    }
    MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: button.clicked() }
}
