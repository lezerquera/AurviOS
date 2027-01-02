// Capsule Welcome — botón cápsula (v0.2.3).
// Botón redondeado estilo Capsule: vidrio oscuro, borde aurora cuando
// es primario, está seleccionado o pasa el cursor por encima.
import QtQuick 2.15
import QtQuick.Controls 2.15
import Aurvi.Studio 1.0 as Studio

Button {
    id: control
    property var appSpec: null
    property bool appMotionAllowed: true
    property bool primary: false
    implicitHeight: 46
    implicitWidth: Math.max(150, contentItem.implicitWidth + leftPadding + rightPadding + 16)
    font.pixelSize: 14
    font.bold: primary
    hoverEnabled: true
    background: Rectangle {
        radius: 23
        color: control.primary ? "#1B2F52"
             : control.checked ? "#1C2A44"
             : "#121826"
        border.color: control.visualFocus ? "#f0faff" : control.primary || control.checked ? "#4DD8FF" : "#3A4358"
        border.width: control.visualFocus || control.primary ? 2 : 1
        Studio.InteractionRim { anchors.fill: parent; corner: parent.radius; spec: control.appSpec; active: control.enabled && (control.hovered || control.down); suppressed: control.visualFocus || control.primary || control.checked || !control.enabled; pressed: control.down; motionAllowed: control.appMotionAllowed }
    }
    contentItem: Text {
        text: control.text
        color: "#FFFFFF"
        font: control.font
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
}
