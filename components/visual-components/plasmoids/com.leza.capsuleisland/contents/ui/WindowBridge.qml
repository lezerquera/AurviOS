import org.kde.ki18n
import QtQuick
import QtQml.Models
import org.kde.taskmanager as TaskManager

// La fila solo sirve para leer roles durante la señal nativa. Nunca se guarda
// un delegado ni un número de fila como identidad (Plasma ordena por actividad).
Item {
    id: bridge
    visible: false

    signal applicationOpened(string name, var icon)
    signal attentionRequested(string name, var icon)

    property bool armed: false
    property var byWindow: new Map()

    readonly property int isWindowRole: TaskManager.AbstractTasksModel.IsWindow
    readonly property int startupRole: TaskManager.AbstractTasksModel.IsStartup
    readonly property int windowIdsRole: TaskManager.AbstractTasksModel.WinIdList
    readonly property int attentionRole: TaskManager.AbstractTasksModel.IsDemandingAttention
    readonly property int appNameRole: TaskManager.AbstractTasksModel.AppName
    readonly property int appIdRole: TaskManager.AbstractTasksModel.AppId

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated
        filterByCurrentVirtualDesktop: false
        filterByActivity: false
        filterByScreen: false
        filterHidden: true
        separateLaunchers: true
        hideActivatedLaunchers: true

        onRowsInserted: function(parent, first, last) {
            if (!parent.valid)
                bridge.observe(first, last, true)
        }
        onRowsAboutToBeRemoved: function(parent, first, last) {
            if (!parent.valid) {
                for (let row = first; row <= last; ++row)
                    bridge.byWindow.delete(bridge.identity(tasks.index(row, 0)))
            }
        }
        onDataChanged: function(top, bottom, roles) {
            if (top.parent.valid || bottom.parent.valid)
                return
            if (!roles || !roles.length || roles.indexOf(bridge.attentionRole) !== -1 ||
                    roles.indexOf(bridge.windowIdsRole) !== -1 || roles.indexOf(bridge.isWindowRole) !== -1)
                bridge.observe(top.row, bottom.row, false)
        }
        onModelReset: bridge.seed()
    }

    // ItemSelectionModel keeps persistent native indexes only for new rows
    // still awaiting a stable identity; moves/reset never reuse a row number.
    ItemSelectionModel {
        id: pendingRows
        model: tasks
    }

    function identity(index) {
        if (!index.valid || tasks.data(index, isWindowRole) !== true)
            return ""
        const ids = tasks.data(index, windowIdsRole)
        if (!ids || ids.length !== 1)
            return ""
        // WinIdList contiene QUuid en Wayland e ID entero en X11.
        const id = String(ids[0]).toLowerCase()
        return /^(\{[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\}|[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}|[1-9][0-9]{0,9})$/.test(id)
                && id.replace(/[{}-]/g, "") !== "00000000000000000000000000000000" ? id.replace(/[{}]/g, "") : ""
    }

    function observe(first, last, inserted) {
        for (let row = first; row <= last; ++row) {
            const index = tasks.index(row, 0)
            const key = identity(index)
            if (!key) {
                if (bridge.armed && inserted && index.valid &&
                        (tasks.data(index, isWindowRole) === true || tasks.data(index, startupRole) === true))
                    pendingRows.select(index, ItemSelectionModel.Select)
                continue
            }
            const pending = pendingRows.isSelected(index)
            if (pending)
                pendingRows.select(index, ItemSelectionModel.Deselect)
            const prev = byWindow.get(key)
            const demanding = tasks.data(index, attentionRole) === true
            const opened = (inserted || pending) && prev === undefined
            const asksAttention = demanding && (prev === false || opened)
            byWindow.set(key, demanding)
            if (!armed || (!opened && !asksAttention))
                continue
            const name = String(tasks.data(index, appNameRole) || tasks.data(index, Qt.DisplayRole)
                    || tasks.data(index, appIdRole) || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Application"))
            const icon = tasks.data(index, Qt.DecorationRole) || "application-x-executable"
            if (identity(index) !== key)
                continue
            if (opened)
                bridge.applicationOpened(name, icon)
            if (asksAttention && identity(index) === key)
                bridge.attentionRequested(name, icon)
        }
    }

    function seed() {
        pendingRows.clearSelection()
        byWindow = new Map()
        observe(0, tasks.rowCount() - 1, false)
    }

    // No presentar como aperturas las ventanas que ya existían al cargar Island.
    Timer {
        interval: 1400
        running: true
        onTriggered: {
            bridge.seed()
            bridge.armed = true
        }
    }
}
