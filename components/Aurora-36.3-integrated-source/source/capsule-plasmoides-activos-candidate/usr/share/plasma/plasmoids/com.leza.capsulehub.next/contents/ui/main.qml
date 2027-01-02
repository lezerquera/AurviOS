import Aurvi.Studio 1.0 as Studio
import QtQuick 2.15
import "DateDisplay.js" as DateDisplay
import QtQuick.Layouts 1.15
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support

PlasmoidItem {
    id: root
    Studio.PopupStyle { id: popupStyle }
    property bool aurviBottomCompact: false
    property bool aurviBottomUltra: false

    Plasmoid.backgroundHints: PlasmaCore.Types.ShadowBackground | PlasmaCore.Types.ConfigurableBackground
    preferredRepresentation: compactRepresentation
    // El tooltip nativo de Plasma es una ventana propia del shell: siempre se ve
    // completo (la tarjeta flotante personalizada quedaba recortada por el panel).
    // Al pasar el cursor sobre la zona del clima muestra el detalle meteorológico.
    readonly property real outputWidth: Plasmoid.containment.screenGeometry.width
    readonly property bool narrowBottom: Plasmoid.location === PlasmaCore.Types.BottomEdge
        && outputWidth > 0 && (outputWidth <= 1100 || aurviBottomCompact)
    property bool wxTipMode: false
    property string wxTipSubText: ""
    toolTipMainText: wxTipMode ? tempText + " · " + condText : timeText + " · " + tempText + " " + condText
    toolTipSubText: wxTipMode ? wxTipSubText : sysLine + "\n" + wxDetail + (narrowBottom ? "\nNET ↓" + netDownStr + " ↑" + netUpStr + (localDateTime ? "\n" + Qt.formatDate(localDateTime, Qt.locale().dateFormat(Locale.ShortFormat)) : "") : "")

    // ---- datos compartidos ----
    property var localDateTime
    readonly property string timeText: localDateTime
        ? DateDisplay.formatTime(localDateTime, Plasmoid.configuration.use24h) : "--:--"
    readonly property int dateFormat: Plasmoid.configuration.dateFormat
    readonly property var calendarDate: localDateTime
        ? DateDisplay.calendar(localDateTime, dateFormat) : { top: "---", center: "--", bottom: "---" }
    property string tempText: "--"
    property string condText: "…"
    property string wxDetail: ""
    property string wxKind: "cloud"
    property bool wxNight: false
    property string sysLine: "…"
    property real cpuPct: 0
    property real ramPct: 0
    property real gpuPct: 0
    // valores visuales interpolados (la métrica real no cambia, solo su representación)
    property real displayCpuPct: 0
    property real displayRamPct: 0
    property real displayGpuPct: 0
    Behavior on displayCpuPct { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    Behavior on displayRamPct { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    Behavior on displayGpuPct { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
    // color del anillo del orbe según la condición meteorológica
    property color wxRingColor: {
        if (wxKind === "clear") return wxNight ? "#A666FF" : "#FFD966";
        if (wxKind === "storm") return "#A666FF";
        if (wxKind === "rain") return "#4DD9FF";
        if (wxKind === "snow") return "#D2FFF4";
        if (wxKind === "fog") return "#9FAFC9";
        return wxNight ? "#B49ADD" : "#A9DCE8";
    }
    // historiales de métricas para el popup (se reasignan en cada poll)
    property var cpuHist: []
    property var ramHist: []
    property var gpuHist: []
    function pushSample(arr, v) {
        var s = arr.slice(0)
        s.push(Math.max(0, Math.min(100, v)))
        while (s.length > 20) s.shift()
        return s
    }
    property string wxFeelsText: ""
    property string wxHumText: ""
    property string sysDetail: ""
    property string netVal: "--"
    property string netDownStr: "--"
    property string netUpStr: "--"
    property real netRate: 0
    // pronóstico extendido (misma llamada a Open-Meteo, sin polling extra)
    property var wxDaily: []        // [{dow, kind, tmax, tmin, pop}] x5
    property var wxHourly: []       // 24 temperaturas desde la hora actual
    property string wxUnit: "°C"
    property string wxWindText: ""
    property string wxPopText: ""
    property real wxSunriseH: 6.5   // horas decimales para el tinte del cielo
    property real wxSunsetH: 18.5
    property real pCpuT: -1
    property real pCpuI: -1
    property real pRx: -1
    property real pTx: -1
    property real pT: -1

    function wmoToInfo(code) {
        if (code === 0) return ["clear", i18n("Clear")];
        if (code <= 3) return ["cloud", code === 1 ? i18n("Mostly clear") : code === 2 ? i18n("Partly cloudy") : i18n("Cloudy")];
        if (code <= 48) return ["fog", i18n("Fog")];
        if (code <= 57) return ["rain", i18n("Drizzle")];
        if (code <= 67) return ["rain", i18n("Rain")];
        if (code <= 77) return ["snow", i18n("Snow grains")];
        if (code <= 82) return ["rain", i18n("Showers")];
        if (code <= 86) return ["snow", i18n("Snow")];
        if (code === 95) return ["storm", i18n("Thunderstorm")];
        return ["storm", i18n("Thunderstorm with hail")];
    }
    function fmtRate(b) {
        if (b < 0) return "--";
        if (b < 1024) return Math.round(b) + "B";
        if (b < 1048576) return (b / 1024).toFixed(1) + "K";
        return (b / 1048576).toFixed(1) + "M";
    }
    function fmtNet(b) { // compacto para el chip: "1.2K", "12K", "3M"
        if (b < 0) return "--";
        if (b < 1024) return Math.round(b) + "";
        if (b < 10240) return (b / 1024).toFixed(1) + "K";
        if (b < 1048576) return Math.round(b / 1024) + "K";
        return (b / 1048576).toFixed(1) + "M";
    }
    function spark(vals) { // mini gráfico de barras en texto para el tooltip nativo
        var blocks = ["▁", "▂", "▃", "▄", "▅", "▆", "▇", "█"];
        if (!vals || vals.length < 2) return "";
        var mn = Math.min.apply(null, vals), mx = Math.max.apply(null, vals);
        if (mx - mn < 0.5) mx = mn + 0.5;
        var out = "", cols = 12;
        for (var c = 0; c < cols; c++) {
            var v = vals[Math.round(c * (vals.length - 1) / (cols - 1))];
            out += blocks[Math.round((v - mn) / (mx - mn) * 7)];
        }
        return Math.round(mn) + "° " + out + " " + Math.round(mx) + "°";
    }

    property int weatherRequestId: 0

    function fetchWeather() {
        var requestId = ++weatherRequestId;
        var lat = plasmoid.configuration.latitude;
        var lon = plasmoid.configuration.longitude;
        var unit = plasmoid.configuration.unit;
        var unitSym = unit === "fahrenheit" ? "°F" : "°C";
        var url = "https://api.open-meteo.com/v1/forecast?latitude=" + lat
            + "&longitude=" + lon
            + "&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m"
            + "&hourly=temperature_2m,precipitation_probability"
            + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,precipitation_probability_max"
            + "&timezone=auto&temperature_unit=" + unit + "&wind_speed_unit=kmh&forecast_days=7";
        var xhr = new XMLHttpRequest();
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE || requestId !== weatherRequestId
                    || lat !== Plasmoid.configuration.latitude || lon !== Plasmoid.configuration.longitude
                    || unit !== Plasmoid.configuration.unit) return;

            if (xhr.status === 200) {
                try {
                    var j = JSON.parse(xhr.responseText);
                    var info = wmoToInfo(j.current.weather_code);
                    wxKind = info[0];
                    wxNight = (j.current.is_day === 0);
                    condText = info[1];
                    tempText = Math.round(j.current.temperature_2m) + unitSym;
                    wxFeelsText = i18n("Feels like ") + Math.round(j.current.apparent_temperature) + unitSym;
                    wxHumText = i18n("Humidity ") + j.current.relative_humidity_2m + "%";
                    wxUnit = unitSym;
                    wxWindText = Math.round(j.current.wind_speed_10m) + " km/h";
                    var fmt = function(iso) { return iso ? iso.slice(11, 16) : "--:--"; };
                    wxDetail = i18n("Feels like ") + Math.round(j.current.apparent_temperature) + unitSym
                        + " · 💧 " + j.current.relative_humidity_2m + "%"
                        + "\n↑ " + Math.round(j.daily.temperature_2m_max[0]) + unitSym
                        + " ↓ " + Math.round(j.daily.temperature_2m_min[0]) + unitSym
                        + " · 🌧 " + (j.daily.precipitation_probability_max[0] || 0) + "%"
                        + "\n🌅 " + fmt(j.daily.sunrise[0]) + "  🌇 " + fmt(j.daily.sunset[0])
                        + "  · 🔆 UV " + j.daily.uv_index_max[0].toFixed(1);
                    // curva de 24h desde la hora actual + probabilidad de lluvia ahora
                    var nowH = j.current.time.slice(0, 13) + ":00";
                    var hi = j.hourly.time.indexOf(nowH);
                    if (hi < 0) hi = 0;
                    var temps24 = [];
                    for (var h = 0; h < 24 && (hi + h) < j.hourly.temperature_2m.length; h++)
                        temps24.push(j.hourly.temperature_2m[hi + h]);
                    wxHourly = temps24;
                    wxPopText = (j.hourly.precipitation_probability[hi] || 0) + "%";
                    // texto del tooltip meteorológico (ventana propia de Plasma, sin recortes)
                    var tipLines = [];
                    if (wxFeelsText !== "") tipLines.push(wxFeelsText + " · " + wxHumText);
                    if (wxPopText !== "") tipLines.push(i18n("Rain ") + wxPopText + i18n(" · Wind ") + wxWindText);
                    var sp = spark(temps24);
                    if (sp !== "") tipLines.push("24h " + sp);
                    wxTipSubText = tipLines.join("\n");
                    // amanecer/atardecer en horas decimales (tinte del cielo)
                    var toH = function(iso) { return iso ? parseInt(iso.slice(11, 13), 10) + parseInt(iso.slice(14, 16), 10) / 60 : -1; };
                    var sr = toH(j.daily.sunrise[0]), ss = toH(j.daily.sunset[0]);
                    if (sr > 0) wxSunriseH = sr;
                    if (ss > 0) wxSunsetH = ss;
                    // pronóstico 5 días
                    
                    var fc = [];
                    for (var d = 0; d < 5 && d < j.daily.time.length; d++) {
                        var fdt = new Date(j.daily.time[d] + "T12:00:00");
                        var finfo = wmoToInfo(j.daily.weather_code[d]);
                        fc.push({
                            dow: d === 0 ? i18n("TODAY") : Qt.locale().dayName(fdt.getDay(), Locale.ShortFormat).toUpperCase().replace(/\.$/, ""),
                            kind: finfo[0],
                            tmax: Math.round(j.daily.temperature_2m_max[d]),
                            tmin: Math.round(j.daily.temperature_2m_min[d]),
                            pop: j.daily.precipitation_probability_max[d] || 0
                        });
                    }
                    wxDaily = fc;
                } catch (e) { condText = i18n("Weather error"); }
            } else if (tempText === "--") {
                condText = i18n("Weather unavailable");
            }
        };
        xhr.open("GET", url);
        xhr.send();
    }

    Plasma5Support.DataSource {
        id: timeDs
        engine: "time"
        connectedSources: ["Local"]
        onDataChanged: {
            const date = data["Local"]?.DateTime
            if (date)
                root.localDateTime = date
        }
        intervalAlignment: Plasma5Support.Types.AlignToMinute
        interval: 15000
    }

    Plasma5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            var out = data["stdout"];
            disconnectSource(sourceName);
            if (!out) return;
            var m = {};
            var lines = out.trim().split("\n");
            for (var i = 0; i < lines.length; i++) {
                var kv = lines[i].trim().split(/\s+/);
                for (var k = 0; k < kv.length; k++) {
                    var p = kv[k].split("=");
                    if (p.length === 2) m[p[0]] = parseFloat(p[1]);
                }
            }
            if (pCpuT >= 0 && m["CPU_T"] !== undefined) {
                var dT = m["CPU_T"] - pCpuT, dI = m["CPU_I"] - pCpuI;
                if (dT > 0) cpuPct = Math.max(0, Math.min(100, (1 - dI / dT) * 100));
            }
            if (m["CPU_T"] !== undefined) { pCpuT = m["CPU_T"]; pCpuI = m["CPU_I"]; }
            if (m["MEM_T"]) ramPct = (1 - m["MEM_A"] / m["MEM_T"]) * 100;
            if (m["GPU_U"] !== undefined && m["GPU_U"] >= 0) gpuPct = m["GPU_U"];
            // solo se suaviza la representación visual (Behavior); la métrica real no cambia
            displayCpuPct = cpuPct;
            displayRamPct = ramPct;
            displayGpuPct = gpuPct;
            cpuHist = pushSample(cpuHist, cpuPct);
            ramHist = pushSample(ramHist, ramPct);
            gpuHist = pushSample(gpuHist, gpuPct);
            var now = Date.now();
            if (pT > 0 && m["NET_RX"] !== undefined) {
                var dt = (now - pT) / 1000;
                if (dt > 0) {
                    var dRx = (m["NET_RX"] - pRx) / dt, dTx = (m["NET_TX"] - pTx) / dt;
                    netVal = "↓ " + fmtRate(dRx) + " ↑ " + fmtRate(dTx);
                    netDownStr = fmtNet(dRx);
                    netUpStr = fmtNet(dTx);
                    netRate = dRx + dTx;
                }
            }
            if (m["NET_RX"] !== undefined) { pRx = m["NET_RX"]; pTx = m["NET_TX"]; pT = now; }
            sysLine = "CPU " + Math.round(cpuPct) + "% · RAM " + Math.round(ramPct) + "% · GPU " + Math.round(gpuPct) + "%";
            sysDetail = sysLine + " · " + (m["CPU_C"] || 0) + "°/" + (m["GPU_C"] || 0) + "°"
                + "\n💽 / " + (m["DISK_P"] || 0) + "%   " + netVal;
        }
        function exec(cmd) { if (cmd) connectSource(cmd); }
    }
    function poll() {
        var sh = Qt.resolvedUrl("../scripts/stats.sh").toString().replace("file://", "");
        executable.exec("bash '" + sh + "' " + plasmoid.configuration.iface);
    }
    Connections {
        target: Plasmoid.configuration
        function onLatitudeChanged() { weatherSettingsRefresh.restart(); }
        function onLongitudeChanged() { weatherSettingsRefresh.restart(); }
    }

    // Plasma guarda ambas coordenadas al aplicar el formulario.
    Timer {
        id: weatherSettingsRefresh
        interval: 0
        onTriggered: {
            tempText = "--";
            condText = i18n("Actualizando…");
            wxDetail = "";
            wxTipSubText = "";
            wxFeelsText = "";
            wxHumText = "";
            wxWindText = "";
            wxPopText = "";
            wxDaily = [];
            wxHourly = [];
            wxKind = "cloud";
            wxNight = false;
            wxSunriseH = 6.5;
            wxSunsetH = 18.5;
            fetchWeather();
        }
    }

    Component.onCompleted: { fetchWeather(); poll(); }
    Timer { interval: 600000; running: true; repeat: true; onTriggered: fetchWeather() }
    Timer {
        interval: 3000
        running: true
        repeat: true
        onTriggered: poll()
    }

    // ---- tira compacta para el panel ----
    compactRepresentation: Item {
        id: ribbon
        property var aurviStudioSurface: null
        // Fit the existing capsule to the output's logical width; never feed
        // parent-assigned width back into Plasma's elastic panel hints.
        readonly property real screenWidth: root.outputWidth
        readonly property real comfort: screenWidth > 0 ? Math.max(0, Math.min(1, (screenWidth - 1280) / 470)) : 1
        function widthBetween(compact, normal) { return Math.round(compact + (normal - compact) * comfort) }
        Layout.minimumWidth: root.aurviBottomUltra ? 96 : root.narrowBottom ? Math.ceil(row.implicitWidth + 6) : widthBetween(382, 608)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: strip.implicitHeight
        Layout.preferredHeight: strip.implicitHeight
        activeFocusOnTab: root.aurviBottomUltra
        Accessible.role: Accessible.Button
        Accessible.name: i18n("System details")
        Keys.onReturnPressed: root.expanded = !root.expanded
        Keys.onSpacePressed: root.expanded = !root.expanded

        Rectangle {
            id: strip
            objectName: "aurviStudioOwnedSurface"
            x: (parent.width-width)/2
            y: (parent.height-height)/2
            width: ribbon.aurviStudioSurface ? ribbon.aurviStudioSurface.w : ribbon.Layout.preferredWidth
            implicitHeight: root.aurviBottomUltra ? 42 : row.implicitHeight + 8
            height: ribbon.aurviStudioSurface ? ribbon.aurviStudioSurface.h : implicitHeight
            radius: 10
            topLeftRadius: ribbon.aurviStudioSurface ? ribbon.aurviStudioSurface.tl : 10
            topRightRadius: ribbon.aurviStudioSurface ? ribbon.aurviStudioSurface.tr : 10
            bottomLeftRadius: ribbon.aurviStudioSurface ? ribbon.aurviStudioSurface.bl : 10
            bottomRightRadius: ribbon.aurviStudioSurface ? ribbon.aurviStudioSurface.br : 10
            color: Qt.hsla(0.67, 0.08, 0.10, 0.82)
            border.color: Qt.rgba(1, 1, 1, 0.32)
            border.width: 0
            // este MouseArea va ANTES del contenido para no tapar el hover del orbe
            MouseArea {
                anchors.centerIn: parent
                width: ribbon.Layout.preferredWidth
                height: strip.implicitHeight
                hoverEnabled: true
                onClicked: root.expanded = !root.expanded
            }
            Column {
                visible: root.aurviBottomUltra
                anchors.centerIn:parent
                width:parent.width-8
                spacing:1
                PlasmaComponents.Label {
                    width:parent.width;horizontalAlignment:Text.AlignHCenter
                    text:root.timeText;font.pixelSize:13;font.bold:true;color:"#effaff"
                }
                PlasmaComponents.Label {
                    width:parent.width;horizontalAlignment:Text.AlignHCenter
                    text:i18n("Details") + " ⋯";font.pixelSize:11;color:"#a9d2d9"
                }
            }
            RowLayout {
                id: row
                visible: !root.aurviBottomUltra
                anchors.centerIn: parent
                spacing: ribbon.widthBetween(3, 7)
                Rectangle { // mini calendario con la fecha
                    visible: !root.narrowBottom
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 7
                    clip: true
                    color: Qt.hsla(0.67, 0.08, 0.14, 0.92)
                    border.color: Qt.hsla(0, 0, 1, 0.18)
                    border.width: 1
                    Column {
                        anchors.fill: parent
                        spacing: 0
                        Rectangle {
                            width: parent.width
                            height: 11
                            color: root.wxRingColor
                            opacity: 0.9
                            Behavior on color { ColorAnimation { duration: 600 } }
                            PlasmaComponents.Label {
                                anchors.centerIn: parent
                                text: root.calendarDate.top
                                font.pixelSize: 7
                                font.bold: true
                                font.letterSpacing: 2
                                color: "#10151F"
                            }
                        }
                        PlasmaComponents.Label {
                            width: parent.width
                            height: 14
                            text: root.calendarDate.center
                            font.pixelSize: root.dateFormat === 0 ? 15 : 10
                            font.bold: true
                            color: "#EFFAFF"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        PlasmaComponents.Label {
                            width: parent.width
                            height: 9
                            text: root.calendarDate.bottom
                            font.pixelSize: 7
                            font.letterSpacing: 1
                            color: "#9FAFC9"
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                    }
                }
                PlasmaComponents.Label {
                    text: root.timeText
                    font.pixelSize: ribbon.widthBetween(17, 22)
                    fontSizeMode: root.narrowBottom ? Text.HorizontalFit : Text.FixedSize
                    minimumPixelSize: 12
                    font.bold: true
                    color: "#EFFAFF"
                    Layout.preferredWidth: root.narrowBottom ? 58 : ribbon.widthBetween(67, 96)
                    horizontalAlignment: Text.AlignHCenter
                    clip: true
                }
                Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 22; color: Qt.hsla(0, 0, 1, 0.5) }
                Item {
                    id: wxZone
                    Layout.preferredWidth: root.narrowBottom ? 38 : ribbon.widthBetween(54, 116)
                    Layout.preferredHeight: 34
                    transformOrigin: Item.Center
                    scale: wxHover.containsMouse ? 1.03 : 1.0
                    Behavior on scale { NumberAnimation { duration: 175; easing.type: Easing.InOutQuad } }

                    Rectangle { // halo exterior según la condición
                        anchors.fill: parent
                        anchors.margins: -3
                        radius: 13
                        color: "transparent"
                        border.color: root.wxRingColor
                        border.width: 5
                        opacity: 0.14
                        Behavior on border.color { ColorAnimation { duration: 600 } }
                    }
                    Rectangle { // escenario meteorológico protagonista
                        anchors.fill: parent
                        radius: 10
                        clip: true
                        color: "#10151F"
                        border.color: root.wxRingColor
                        border.width: 1
                        Behavior on border.color { ColorAnimation { duration: 600 } }
                        WeatherScene {
                            id: wxScene
                            anchors.fill: parent
                            kind: root.wxKind
                            night: root.wxNight
                            sunriseH: root.wxSunriseH
                            sunsetH: root.wxSunsetH
                        }
                        Rectangle { // temperatura sobre la escena
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 4
                            width: tempChipLabel.implicitWidth + 10
                            height: 16
                            radius: 5
                            color: Qt.hsla(0.67, 0.10, 0.06, 0.80)
                            PlasmaComponents.Label {
                                id: tempChipLabel
                                anchors.centerIn: parent
                                text: root.tempText
                                font.pixelSize: 12
                                font.bold: true
                                color: "#EFFAFF"
                            }
                        }
                    }

                    MouseArea {
                        id: wxHover
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: root.wxTipMode = true
                        onExited: root.wxTipMode = false
                        onClicked: root.expanded = !root.expanded
                    }
                }
                Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 22; color: Qt.hsla(0, 0, 1, 0.5) }
                RowLayout {
                    spacing: ribbon.widthBetween(3, 6)
                    MeterChip { comfort: ribbon.comfort; label: "CPU"; value: root.displayCpuPct; accent: "#4DD9FF" }
                    MeterChip { comfort: ribbon.comfort; label: "RAM"; value: root.displayRamPct; accent: "#A666FF" }
                    MeterChip { comfort: ribbon.comfort; label: "GPU"; value: root.displayGpuPct; accent: "#40FFA6" }
                    NetChip { visible: !root.narrowBottom; comfort: ribbon.comfort; down: root.netDownStr; up: root.netUpStr; rate: root.netRate }
                }
            }
            // el relámpago ilumina toda la tira (no solo la escena)
            Rectangle {
                anchors.fill: parent
                radius: 10
                color: "#EFFAFF"
                visible: opacity > 0.01
                opacity: wxScene.flashLevel * 1.5
            }
        }
    }

    // ---- popup: centro de control ----
    fullRepresentation: Item {
        id: popup
        Studio.PopupNativeFrame { id: nativeFrame; surface: popup; owner: root; style: popupStyle }
        implicitWidth: 384
        implicitHeight: details.implicitHeight + 28
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight
        Layout.preferredHeight: implicitHeight
        Layout.maximumHeight: implicitHeight

        Rectangle {
            anchors.fill: parent
            color: "#141922"
            radius: 12
            border.color: "#333"
            border.width: 1
            visible: !nativeFrame.ready
        }
        ColumnLayout {
            id: details
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 14
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Rectangle { // escena en tarjeta de vidrio con borde según condición
                    Layout.preferredWidth: 140
                    Layout.preferredHeight: 80
                    radius: 10
                    color: "#10151F"
                    border.color: root.wxRingColor
                    border.width: 1
                    Behavior on border.color { ColorAnimation { duration: 600 } }
                    clip: true
                    WeatherScene {
                        anchors.fill: parent
                        kind: root.wxKind
                        night: root.wxNight
                        sunriseH: root.wxSunriseH
                        sunsetH: root.wxSunsetH
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: root.timeText + " · " + root.tempText
                        font.pixelSize: 18
                        font.bold: true
                        color: "#EFFAFF"
                        wrapMode: Text.WordWrap
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        visible: root.narrowBottom && !!root.localDateTime
                        text: root.localDateTime ? Qt.formatDate(root.localDateTime, Qt.locale().dateFormat(Locale.ShortFormat)) : ""
                        color: "#B8CCD7"
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        visible: root.narrowBottom
                        text: "NET ↓" + root.netDownStr + " ↑" + root.netUpStr
                        font.pixelSize: 12
                        color: "#B8CCD7"
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: root.condText
                        font.pixelSize: 13
                        color: "#EFFAFF"
                        wrapMode: Text.WordWrap
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        visible: root.wxFeelsText !== ""
                        text: root.wxFeelsText + " · " + root.wxHumText
                        font.pixelSize: 11
                        color: "#C9D8ED"
                        wrapMode: Text.WordWrap
                    }
                }
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: root.wxDetail
                font.pixelSize: 12
                color: "#9FAFC9"
                wrapMode: Text.WordWrap
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.hsla(0, 0, 1, 0.25)
                visible: root.wxDaily.length > 0
            }
            PlasmaComponents.Label {
                text: i18n("⛅ FORECAST")
                font.pixelSize: 10
                font.letterSpacing: 2
                font.bold: true
                color: "#C9D8ED"
                visible: root.wxDaily.length > 0
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                visible: root.wxDaily.length > 0
                Repeater {
                    model: root.wxDaily
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        PlasmaComponents.Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.dow
                            font.pixelSize: 9
                            font.bold: true
                            color: "#C9D8ED"
                        }
                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            WxIcon {
                                anchors.centerIn: parent
                                width: 78
                                height: 78
                                scale: 0.48
                                kind: modelData.kind
                            }
                        }
                        PlasmaComponents.Label {
                            Layout.alignment: Qt.AlignHCenter
                            text: modelData.tmax + "° / " + modelData.tmin + "°"
                            font.pixelSize: 10
                            color: "#EFFAFF"
                        }
                        PlasmaComponents.Label {
                            Layout.alignment: Qt.AlignHCenter
                            visible: modelData.pop > 0
                            text: modelData.pop + "%"
                            font.pixelSize: 9
                            color: "#4DD9FF"
                        }
                    }
                }
            }
            PlasmaComponents.Label {
                text: i18n("NEXT 24 HOURS")
                font.pixelSize: 10
                font.letterSpacing: 2
                font.bold: true
                color: "#C9D8ED"
                visible: root.wxHourly.length >= 2
            }
            TempCurve {
                Layout.fillWidth: true
                Layout.preferredHeight: 64
                visible: root.wxHourly.length >= 2
                temps: root.wxHourly
                lineColor: root.wxRingColor
            }
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 1
                color: Qt.hsla(0, 0, 1, 0.25)
            }
            PlasmaComponents.Label {
                text: i18n("💻 SYSTEM")
                font.pixelSize: 10
                font.letterSpacing: 2
                font.bold: true
                color: "#C9D8ED"
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                MetricCard {
                    label: "CPU"
                    value: root.displayCpuPct
                    accent: "#4DD9FF"
                    samples: root.cpuHist
                    Layout.fillWidth: true
                }
                MetricCard {
                    label: "RAM"
                    value: root.displayRamPct
                    accent: "#A666FF"
                    samples: root.ramHist
                    Layout.fillWidth: true
                }
                MetricCard {
                    label: "GPU"
                    value: root.displayGpuPct
                    accent: "#40FFA6"
                    samples: root.gpuHist
                    Layout.fillWidth: true
                }
            }
            PlasmaComponents.Label {
                Layout.fillWidth: true
                text: root.sysDetail
                font.pixelSize: 11
                color: "#9FAFC9"
                wrapMode: Text.WordWrap
            }
        }
    }
}
