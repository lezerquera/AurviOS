import org.kde.kirigami as Kirigami
import Aurvi.Studio 1.0 as Studio
import QtQuick

Item {
    id: manager
    Studio.InteractionResolver { id: interaction; consumer: "taskhover"; reportLocal: true; reportGeneral: false }
    readonly property var interactionSpec: interaction.spec
    readonly property bool interactionMotionAllowed: Kirigami.Units.longDuration > 1
    required property var taskRoot
    property var decorations: []
    property var observedItems: new Set()
    property bool complete: false

    function scheduleDiscovery() {
        if (complete && visible)
            Qt.callLater(manager.updateDiscovery);
    }

    function stopObserving() {
        for (const item of observedItems) {
            if (item && item.childrenChanged)
                item.childrenChanged.disconnect(manager.scheduleDiscovery);
        }
        observedItems = new Set();
    }

    function updateDiscovery() {
        if (!complete || !visible)
            return;
        const next = new Set();
        const tasks = new Set();
        discover(taskRoot, 0, next, tasks);
        for (const item of observedItems) {
            if (item && item.childrenChanged && !next.has(item))
                item.childrenChanged.disconnect(manager.scheduleDiscovery);
        }
        for (const item of next) {
            if (!observedItems.has(item))
                item.childrenChanged.connect(manager.scheduleDiscovery);
        }
        observedItems = next;
        decorations = decorations.filter(item => {
            if (!item || typeof item.destroy !== "function")
                return false;
            if (tasks.has(item.task))
                return true;
            removeDecoration(item);
            return false;
        });
    }

    function findIcon(item, depth, observed) {
        if (!item || depth > 3) return null;
        if (String(item).startsWith("Icon(") && item.source !== undefined) return item;
        if (depth < 3) observed.add(item);
        for (const child of item.children || []) {
            if (child.objectName === "capsuleQuickTaskHover")
                continue;
            const result = findIcon(child, depth + 1, observed);
            if (result) return result;
        }
        return null;
    }
    function discover(item, depth, observed, tasks) {
        if (!item || depth > 6) return;
        if (String(item).startsWith("Task_QMLTYPE_") && item.containsMouse !== undefined) {
            tasks.add(item);
            const existing = item.children.find(child => child.objectName === "capsuleQuickTaskHover");
            const icon = findIcon(item, 0, observed);
            if (!existing) {
                if (icon)
                    decorations.push(decoration.createObject(item, { task: item, taskIcon: icon }));
            } else if (existing.taskIcon !== icon) {
                // Disable first so Binding restores the previous icon's scale
                // if that icon still exists (e.g. a delegate reparents it).
                existing.decorating = false;
                existing.taskIcon = icon;
                existing.decorating = icon !== null;
            }
            return;
        }
        if (depth < 6) observed.add(item);
        for (let child of item.children || []) discover(child, depth + 1, observed, tasks);
    }
    function removeDecoration(item) {
        item.decorating = false;
        item.destroy();
    }
    onTaskRootChanged: scheduleDiscovery()
    onVisibleChanged: {
        if (visible)
            scheduleDiscovery();
        else
            stopObserving();
    }
    Component.onCompleted: {
        complete = true;
        scheduleDiscovery();
    }
    Component.onDestruction: {
        complete = false;
        stopObserving();
        for (const item of decorations) {
            if (item && typeof item.destroy === "function")
                removeDecoration(item);
        }
    }
    Component {
        id: decoration
        Rectangle {
            id: glow
            objectName: "capsuleQuickTaskHover"
            required property var task
            required property var taskIcon
            property bool decorating: true
            anchors.fill: parent
            anchors.margins: 3
            z: -0.5
            radius: 11
            color: Qt.rgba(1, 1, 1, 0.07)
            border.width: 0
            border.color: Qt.rgba(1, 1, 1, 0.35)
            Studio.InteractionRim {
                anchors.fill: parent
                corner: glow.radius; spec: manager.interactionSpec
                active: glow.decorating && task.containsMouse; suppressed: false
                pressed: false; motionAllowed: manager.interactionMotionAllowed
            }
            // Scale only the application symbol; the native task frame is unchanged.
            readonly property real iconScale: iconMotion.value
            Studio.MotionValue { id:iconMotion; targetValue:1.2*(task.containsMouse?24/22:1);spec:manager.interactionSpec;motionAllowed:manager.interactionMotionAllowed;role:task.containsMouse?"hover":"release";baseMs:120 }
            Behavior on color { ColorAnimation { duration: 120 } }
            Binding {
                when: glow.decorating
                target: glow.taskIcon
                property: "scale"
                value: glow.iconScale
                restoreMode: Binding.RestoreBindingOrValue
            }
        }
    }
}
