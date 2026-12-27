import QtQuick 2.15
import org.kde.plasma.components as PlasmaComponents

// Valor porcentual del sistema con reacción visual discreta ante actividad alta.
// value: 0..100 — usar el valor interpolado (displayCpuPct / displayRamPct / displayGpuPct).
//   0-69  : aspecto normal, ligeramente atenuado
//   70-84 : brillo/opacidad plena
//   85-100: halo sutil mediante pulso de escala muy lento (sin parpadeos agresivos)
PlasmaComponents.Label {
    id: v
    property real value: 0
    readonly property int heat: value >= 85 ? 2 : value >= 70 ? 1 : 0

    text: Math.round(value) + "%"
    font.pixelSize: 13
    font.bold: true
    color: heat === 2 ? "#FF8ADF" : "#FF66D9"
    opacity: heat === 0 ? 0.8 : 1.0
    transformOrigin: Item.Center

    Behavior on opacity { NumberAnimation { duration: 400; easing.type: Easing.InOutQuad } }
    Behavior on color { ColorAnimation { duration: 400 } }

    SequentialAnimation {
        running: v.heat === 2
        loops: Animation.Infinite
        NumberAnimation { target: v; property: "scale"; from: 1.0; to: 1.07; duration: 1200; easing.type: Easing.InOutSine }
        NumberAnimation { target: v; property: "scale"; from: 1.07; to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
    }
    onHeatChanged: if (heat !== 2) v.scale = 1.0
}
