pragma ComponentBehavior: Bound
import QtQuick
import "../code/utils.js" as Utils

CustomBorder {
    id: foregroundBorder
    required property var sourceRect

    x: sourceRect.x
    y: sourceRect.y
    width: sourceRect.width
    height: sourceRect.height
    z: 100000

    visible: sourceRect.isWidget
        && sourceRect.borderEnabled
        && Math.min(width, height) > 1

    horizontal: sourceRect.horizontal
    unifyBgType: sourceRect.unifyBgType
    corners: ({
        "topLeftRadius": sourceRect.topLeftRadius,
        "topRightRadius": sourceRect.topRightRadius,
        "bottomLeftRadius": sourceRect.bottomLeftRadius,
        "bottomRightRadius": sourceRect.bottomRightRadius
    })
    cfgBorder: sourceRect.cfg.border
    panelTouchingTop: sourceRect.panelTouchingTop
    panelTouchingBottom: sourceRect.panelTouchingBottom
    panelTouchingLeft: sourceRect.panelTouchingLeft
    panelTouchingRight: sourceRect.panelTouchingRight
    flattenPanelBordersOnEdge: sourceRect.cfg.flattenOnDeFloat ?? false

    borderColor: Utils.getColor(
        sourceRect.cfg.border.color,
        sourceRect.targetIndex,
        sourceRect.color,
        sourceRect.itemType,
        foregroundBorder
    )

    Behavior on borderColor {
        enabled: sourceRect.animatePropertyChanges
        ColorAnimation {
            duration: sourceRect.animationDuration
            easing.type: sourceRect.animationEasingType
        }
    }
}
