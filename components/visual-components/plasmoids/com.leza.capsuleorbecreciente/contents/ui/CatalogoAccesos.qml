import QtQuick
import QtQml.Models
import org.kde.plasma.private.kicker 0.1 as Kicker

// El identificador persistente nunca se interpreta como comando ni URL.
Item {
    id: catalogo
    property var interfaz
    readonly property var aplicaciones: catalogoKde.count > 0 ? catalogoKde.modelForRow(0) : null
    property var entradas: []
    property var porId: ({})

    Kicker.RootModel {
        id: catalogoKde
        appletInterface: catalogo.interfaz
        autoPopulate: true
        flat: true
        sorted: true
        showAllApps: true
        showAllAppsCategorized: false
        showRecentApps: false
        showRecentDocs: false
        showRecentFolders: false
    }
    DelegateModel {
        id: filas
        model: catalogo.aplicaciones
        delegate: Item {}
    }
    function idKde(fila) {
        if (!fila || fila.isParent)
            return ""
        const favorito = String(fila.favoriteId || "")
        return /^applications:[^\/\\]+\.desktop$/.test(favorito) ? favorito.slice(13) : ""
    }
    function sincronizar() {
        const todas = []
        const indice = Object.create(null)
        for (let i = 0; i < filas.items.count; ++i) {
            const dato = filas.items.get(i).model
            const id = idKde(dato)
            if (!id || indice[id])
                continue
            const ficha = { id: id, nombre: String(dato.display), icono: dato.decoration,
                            detalle: String(dato.description || "") }
            indice[id] = ficha
            todas.push(ficha)
        }
        porId = indice
        entradas = todas
    }
    function lanzar(id) {
        if (!id || !aplicaciones)
            return false
        // Resolver la fila nuevamente: una instalación puede reordenar el catálogo.
        for (let i = 0; i < filas.items.count; ++i)
            if (idKde(filas.items.get(i).model) === id)
                return aplicaciones.trigger(i, "", null)
        return false
    }
    Connections {
        target: catalogo.aplicaciones
        function onModelReset() { Qt.callLater(catalogo.sincronizar) }
        function onRowsInserted() { Qt.callLater(catalogo.sincronizar) }
        function onRowsRemoved() { Qt.callLater(catalogo.sincronizar) }
        function onDataChanged() { Qt.callLater(catalogo.sincronizar) }
        function onLayoutChanged() { Qt.callLater(catalogo.sincronizar) }
    }
    onAplicacionesChanged: Qt.callLater(sincronizar)
    Component.onCompleted: Qt.callLater(sincronizar)
}
