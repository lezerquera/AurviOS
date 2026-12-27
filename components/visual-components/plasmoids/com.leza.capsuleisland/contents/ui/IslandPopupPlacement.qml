import QtQuick
import org.capsuleos.popup 1.0
Item {
    id: placement
    signal geometryChanged()
    NoticePlacementLab { id: place; onGeometryChanged: placement.geometryChanged() }
    function plan(anchor, x, y, w, h, observedOnly) {
        return place.plan(anchor, x, y, w, h, observedOnly)
    }
}
