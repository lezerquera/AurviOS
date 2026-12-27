// Capsule Welcome — botón cápsula (v0.2.3).
// Botón redondeado estilo Capsule: vidrio oscuro, borde aurora cuando
// es primario, está seleccionado o pasa el cursor por encima.
import QtQuick 2.15
import QtQuick.Controls 2.15

Button {
    id: control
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
             : control.hovered ? "#182238" : "#121826"
        border.color: control.primary || control.checked || control.hovered ? "#4DD8FF" : "#3A4358"
        border.width: control.primary ? 2 : 1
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
