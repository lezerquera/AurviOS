        // BEGIN visual-only Capsule layer
        Loader {
            id: capsuleVisual
            anchors.fill: parent
            z: 0
            source: Qt.resolvedUrl("capsule-generations/cbe441126449b4314307f996b64e3b78f2a934b10f1241292225266ab636896f/CapsuleLockArtwork.qml")
            onLoaded: {
                item.clockVisible = Qt.binding(function() { return clock.visible; });
                item.clockLeft = Qt.binding(function() { return clock.x; });
            }
        }
        // END visual-only Capsule layer

