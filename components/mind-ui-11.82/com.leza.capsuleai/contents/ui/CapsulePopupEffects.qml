import QtQuick
import org.capsuleos.popup 1.0

Item {
    function apply(hud, owner) { return paint.suppress(hud, owner) }
    PopupPaintLab { id: paint }
}
