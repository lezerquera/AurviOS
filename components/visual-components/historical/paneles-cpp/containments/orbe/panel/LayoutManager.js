/*
    SPDX-FileCopyrightText: 2013 Marco Martin <mart@kde.org>
    SPDX-FileCopyrightText: 2022 Niccolò Venerandi <niccolo@venerandi.com>

    SPDX-License-Identifier: LGPL-2.0-or-later
*/

var layout;
var root;
var plasmoid;
var marginHighlights;
var appletsModel;

function addApplet(applet, x, y) {
    let appletItem = root.itemFor(applet);
    // don't show applet if it chooses to be hidden but still make it
    // accessible in the panelcontroller
    // Due to the nature of how "visible" propagates in QML, we need to
    // explicitly set it on the container (so the Layout ignores it)
    // as well as the applet (so it reliably knows about), otherwise it can
    // happen that an applet erroneously thinks it's visible, or suddenly
    // starts thinking that way on teardown (virtual desktop pager)
    // leading to crashes
    var middle, new_element = {applet: appletItem}

    appletItem.visible = Qt.binding(function() {
        return applet.status !== PlasmaCore.Types.HiddenStatus || (!root.plasmoid.immutable && root.plasmoid.userConfiguring) || root.plasmoid.corona.editMode;
    });

    // Insert icons to the left of whatever is at the center (usually a Task Manager),
    // if it exists.
    // FIXME TODO: This is a real-world fix to produce a sensible initial position for
    // launcher icons added by launcher menu applets. The basic approach has been used
    // since Plasma 1. However, "add launcher to X" is a generic-enough concept and
    // frequent-enough occurrence that we'd like to abstract it further in the future
    // and get rid of the ugliness of parties external to the containment adding applets
    // of a specific type, and the containment caring about the applet type. In a better
    // system the containment would be informed of requested launchers, and determine by
    // itself what it wants to do with that information.
    if (applet.pluginName === "org.kde.plasma.icon" && x === 0 && y === 0 &&
            (middle = currentLayout.childAt(root.width / 2, root.height / 2))) {
        appletsModel.insert(middle.index, new_element);
    // Fall through to determining an appropriate insert position.
    } else if (x >= 0 && y >= 0) {
        appletsModel.insert(indexAtCoordinates(x, y), new_element)
    } else {
        appletsModel.append(new_element);
    }
    updateMargins();
}

function restore() {
    var configString = String(root.plasmoid.configuration.AppletOrder)

    //array, a cell for encoded item order
    var itemsArray = configString.split(";");

    //map applet id->order in panel
    var idsOrder = new Object();
    //map order in panel -> applet pointer
    var appletsOrder = new Object();

    for (var i = 0; i < itemsArray.length; i++) {
        //property name: applet id
        //property value: order
        idsOrder[itemsArray[i]] = i;
    }

    for (var i = 0; i < root.plasmoid.applets.length; ++i) {
        if (idsOrder[root.plasmoid.applets[i].id] !== undefined) {
            appletsOrder[idsOrder[root.plasmoid.applets[i].id]] = root.plasmoid.applets[i];
        //ones that weren't saved in AppletOrder go to the end
        } else {
            appletsOrder["unordered"+i] = root.plasmoid.applets[i];
        }
    }

    //finally, restore the applets in the correct order
    for (var i in appletsOrder) {
        addApplet(appletsOrder[i], -1, -1)
    }
    //rewrite, so if in the orders there were now invalid ids or if some were missing creates a correct list instead
    save();
}

function save() {
    const ids = layout.children
        .map(child => child?.applet?.plasmoid?.id)
        .filter(id => id !== undefined)

    root.plasmoid.configuration.AppletOrder = ids.join(';');
    root.plasmoid.configuration.writeConfig();
    updateMargins();
}

function reorderApplets(order) {
    let containerById = {};

    for (let i = 0; i < appletsModel.count; ++i) {
        let container = appletsModel.get(i).applet.parent;
        containerById[container.applet.Plasmoid.id] = container
    }

    let i = 0;
    order.forEach((appletId) => {
        if (appletId in containerById) {
            move(containerById[appletId], i);
        }
        ++i;
    });
}

function childAtCoordinates(x, y) {
    if (root.isHorizontal) y = layout.height / 2;
    else x = layout.width / 2;
    // A real container (including native placeholders), or the native end
    // spacer. Auxiliary cells have no index and are additionally masked.
    function valid(item) {
        return item && Number.isInteger(item.index) && item.index >= 0
            && item.index <= appletsModel.count
            && (item.isAppletContainer || !item.applet && item.index === appletsModel.count);
    }
    const horizontal = root.isHorizontal;
    let child = layout.childAt(x,y);
    if (valid(child)) return child;
    const coordinate = horizontal ? x : y;
    let first = null, previous = null, next = null;
    for (const candidate of layout.children) {
        if (!candidate.visible || !valid(candidate)) continue;
        const start = horizontal ? candidate.x : candidate.y;
        const end = start + (horizontal ? candidate.width : candidate.height);
        if (!first || start < (horizontal ? first.x : first.y)) first = candidate;
        if (end <= coordinate && (!previous || end > (horizontal ? previous.x+previous.width : previous.y+previous.height))) previous = candidate;
        if (start >= coordinate && (!next || start < (horizontal ? next.x : next.y))) next = candidate;
    }
    // Preserve the native preference for the preceding item in an interval;
    // the leading empty region resolves to the first real item.
    return previous || next || first;
}

function indexAtCoordinates(x, y) {
    const child = childAtCoordinates(x,y);
    if (!child) return 0; // empty panel: an index, never an object sentinel
    const before = root.plasmoid.formFactor === 3
        ? y < child.y + child.height/2 : x < child.x + child.width/2;
    return Math.max(0, Math.min(appletsModel.count, child.index + (before ? 0 : 1)));
}

function updateMargins() {
    var inThickArea = false;
    for (var i = 0; i < appletsModel.count; ++i) {
        var child = appletsModel.get(i).applet.parent
        if (child.dragging) {child = child.dragging}
        child.inThickArea = inThickArea
        if (child.isMarginSeparator) {
            inThickArea = !inThickArea
        }
    }
}

function move(applet, end) {
    var start = applet.index
    var target = end - (start < end)
    if (start == target) return;
    // Setting oldX,oldY allows for position animations
    for (let i = Math.min(start, end); i <= Math.max(start, end-1); i++) {
        let el = layout.children[i]
        el.oldX = el.x, el.oldY = el.y
    }
    appletsModel.move(start, target, 1)
    save()
}
