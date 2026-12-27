pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: form

    property real cfg_latitude
    property real cfg_longitude
    property string cfg_weatherLocation
    property var results: []
    property bool searching: false
    property string searchStatus: ""
    property var pendingSearch: null

    function cancelSearch() {
        if (pendingSearch) {
            pendingSearch.onreadystatechange = null
            pendingSearch.abort()
            pendingSearch = null
        }
        searchTimeout.stop()
        searching = false
    }

    Component.onDestruction: cancelSearch()

    Timer {
        id: searchTimeout
        interval: 12000
        onTriggered: {
            form.cancelSearch()
            form.searchStatus = i18n("The search timed out. Try again.")
        }
    }

    function searchCities() {
        const query = citySearch.text.trim()
        if (query.length < 2 || searching)
            return

        results = []
        searchStatus = i18n("Searching…")
        searching = true

        const request = new XMLHttpRequest()
        pendingSearch = request
        request.onreadystatechange = function() {
            if (request.readyState !== XMLHttpRequest.DONE)
                return

            searchTimeout.stop()
            pendingSearch = null
            searching = false
            try {
                if (request.status !== 200)
                    throw new Error(request.status)
                results = JSON.parse(request.responseText).results ?? []
                searchStatus = results.length ? "" : i18n("No cities found.")
            } catch (error) {
                searchStatus = i18n("Search failed. Try again.")
            }
        }
        request.open("GET", "https://geocoding-api.open-meteo.com/v1/search?count=6&language=es&name=" + encodeURIComponent(query))
        searchTimeout.start()
        request.send()
    }

    Kirigami.FormLayout {
        RowLayout {
            Kirigami.FormData.label: i18n("City:")

            Controls.TextField {
                id: citySearch
                Layout.fillWidth: true
                placeholderText: i18n("City name")
                Accessible.name: placeholderText
                selectByMouse: true
                selectionColor: "#263a60"
                selectedTextColor: "#ffffff"
                onAccepted: form.searchCities()
                onTextEdited: {
                    form.cancelSearch()
                    form.searchStatus = ""
                    form.results = []
                }
            }

            Controls.Button {
                text: i18n("Search")
                enabled: !form.searching && citySearch.text.trim().length >= 2
                onClicked: form.searchCities()
            }
        }

        Controls.Label {
            visible: form.searchStatus !== ""
            text: form.searchStatus
        }

        ColumnLayout {
            visible: form.results.length > 0
            Kirigami.FormData.label: i18n("Results:")

            Repeater {
                model: form.results

                Controls.RadioButton {
                    required property var modelData
                    readonly property string locationName: [modelData.name, modelData.admin1,
                        modelData.country || modelData.country_code].filter(Boolean).join(", ")
                    text: locationName
                    checked: form.cfg_latitude === modelData.latitude
                        && form.cfg_longitude === modelData.longitude
                    onClicked: {
                        form.cfg_latitude = modelData.latitude
                        form.cfg_longitude = modelData.longitude
                        form.cfg_weatherLocation = locationName
                    }
                }
            }
        }

        Controls.Label {
            Kirigami.FormData.label: i18n("Location:")
            text: form.cfg_weatherLocation || i18n("%1°, %2°",
                Number(form.cfg_latitude).toLocaleString(Qt.locale(), "f", 4),
                Number(form.cfg_longitude).toLocaleString(Qt.locale(), "f", 4))
            wrapMode: Text.WordWrap
        }
    }
}
