// Capsule Welcome 0.8.2 — identidad auténtica y consultas verificables.
// Reutiliza una captura AUTENTICA de Capsule OS; no reconstruye Orbe ni Aurora.
import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import Aurvi.Studio 1.0 as Studio
import org.kde.kirigami as Kirigami

ApplicationWindow {
    id: root
    readonly property bool appMotionAllowed: Kirigami.Units.longDuration > 1
    Studio.InteractionResolver { id: interaction; consumer: "welcome"; reportLocal: false; reportGeneral: false }
    readonly property bool initialLayout: !runtime.completed
    visibility: Window.Windowed
    title: qsTr("Welcome to AurviOS")
    // Budget kept out of the window: the two Capsule bars occupy opposite
    // edges. Reserve the larger edge on both sides for centered placement.
    readonly property int panelClearance: 71
    readonly property int availableW: Math.max(1, Screen.desktopAvailableWidth || Screen.width || 800)
    readonly property int availableH: Math.max(1, Screen.desktopAvailableHeight || Screen.height || 600)
    readonly property int usableH: initialLayout
        ? Math.max(1, Math.min(availableH, (Screen.height || availableH) - 2 * panelClearance))
        : availableH
    width: Math.min(1080, availableW)
    height: Math.min(740, usableH)
    minimumWidth: Math.min(640, availableW)
    minimumHeight: Math.min(480, usableH)
    color: "#080D15"
    property int page: 0
    property int tourIndex: 0
    property color ink: "#EFF6FD"
    property color muted: "#9EADBF"
    property color surface: "#111B2A"
    property color line: "#526477"
    property color cyan: "#4DD8FF"
    property color green: "#40FFA6"
    property color violet: "#A666FF"
    property color pink: "#FF66D9"
    property var system: runtime.systemData
    property var ai: runtime.aiData
    property real aiClock: 0
    property string actionStatus: qsTr("Choose a check to view the actual state of your device.")
    property string currentAction: ""
    property bool actionBusy: false
    property string checkSummary: qsTr("No diagnostics have run in this session.")
    property string saveStatus: qsTr("Checking Aurvi Mind settings…")
    Timer { interval: 48; repeat: true; running: root.appMotionAllowed && root.visible && (root.page === 2 || root.page === 1)
        onTriggered: root.aiClock += 0.048 }
    function requestApi(path, args, callback) {
        const xhr = new XMLHttpRequest()
        xhr.open("POST", runtime.bridgeUrl + path)
        xhr.setRequestHeader("Content-Type", "application/json")
        xhr.setRequestHeader("X-Capsule-Token", runtime.bridgeToken)
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            try {
                let answer = JSON.parse(xhr.responseText)
                callback(answer.error ? {error: answer.error} : answer)
            } catch(e) {
                callback({error: qsTr("The response could not be interpreted")})
            }
        }
        xhr.onerror = function() { callback({error: qsTr("Could not contact the local application")}) }
        xhr.send(JSON.stringify(args))
    }
    function refreshEffective() {
        requestApi("/setup", {}, function(r) {
            root.saveStatus = r.error || r.message
        })
    }
    function finishSetup() {
        if (root.finishing) return
        root.finishing = true
        requestApi("/complete", {}, function(r) {
            root.finishing = false
            root.saveStatus = r.error || r.message
            if (r.ready) root.close()
        })
    }
    property bool finishing: false
    onPageChanged: { pageViewport.contentY = 0; if (page === 2 || page === 4) refreshEffective() }
    function runCheck(action) {
        if (root.actionBusy) return
        root.currentAction = action
        root.actionBusy = true
        root.actionStatus = qsTr("Checking: ") + action + "..."
        requestApi("/diagnose", {action:action}, function(r) {
            root.actionBusy = false
            if (r.error) { root.actionStatus = "Error: " + r.error; root.checkSummary = action + ": " + root.actionStatus; return }
            root.checkSummary = String(r.label || action) + ": " + (r.message || qsTr("result available in My device"))
            let lines = []
            if (r.label) lines.push(r.label + " · ")
            if (r.message) lines.push(r.message)
            if (r.data && action !== "updates") {
                if (action === "health") {
                    let d = r.data
                    lines.push("CPU: " + d.cpu + "\nRAM: " + (d.memoria ? d.memoria.usado_pct + qsTr("% used") : qsTr("Unavailable")) + "\n" + (d.disco && d.disco.tipo || qsTr("Disk")) + ": " + (d.disco ? d.disco.libre + qsTr(" free") : qsTr("Unavailable")))
                } else if (action === "mirrors") {
                    for (let i=0; i<r.data.length; i++) lines.push(r.data[i].archivo + " — " + r.data[i].servidores + qsTr(" active servers"))
                } else if (action === "storage") {
                    lines.push((r.data.disco.tipo || qsTr("Disk")) + ": " + r.data.disco.libre + qsTr(" free · ") + r.data.disco.usado_pct + qsTr(" used"))
                    lines.push(r.data.instantaneas.nota || (qsTr("Visible snapshots: ") + r.data.instantaneas.lista.length))
                }
            }
            root.actionStatus = lines.join("\n")
        })
    }
    property var nav: [qsTr("Welcome"), qsTr("Discover AurviOS"), "Aurvi Mind", qsTr("My device"), qsTr("Finish")]
    // Previews vectoriales basadas en el código original; sin capturas recortadas.
    // Aurora is a visual treatment of panels, not a separate interactive widget.
    property var tour: [
        {name:"Island", subtitle:qsTr("The living center of your desktop"), detail:qsTr("Island shows what matters as it happens: music, notifications and activities, without interrupting you."), note:qsTr("An idle-state vector preview based on Island's visual components. The widget and its original states remain unchanged."), preview:"IslandPreview.qml", hint:qsTr("States: idle · music · alerts · tasks")},
        {name:"Orbe Creciente", subtitle:qsTr("The gateway to AurviOS"), detail:qsTr("Orbe brings app access and desktop identity together in a button that is always within reach."), note:qsTr("A view of the Start button with the AurviOS signature. Welcome does not modify the launcher."), preview:"OrbePreview.qml", hint:qsTr("Access to apps and the desktop")},
        {name:"Aurvi Mind", subtitle:qsTr("Local help and optional AI"), detail:qsTr("In Local mode, Aurvi Mind checks your device, notifies you and guides you. You decide what to do."), note:qsTr("Original animation powered by PulseCore.qml. Choosing autonomy in Welcome saves a preference; it does not modify Guardian."), preview:"", hint:qsTr("Checks · notifies · guides")}
    ]
    Runtime { id: runtime }

    // Pequeño movimiento atmosférico original de Welcome, no reemplaza el shader de Aurora.

    Rectangle {
        anchors.fill: parent
        color: "#080D15"
        gradient: Gradient {
            GradientStop { position: 0; color: "#111A2A" }
            GradientStop { position: 0.55; color: "#0B1120" }
            GradientStop { position: 1; color: "#130D23" }
        }
    }
    // Delicada linea de color tomada de la paleta Aurora, sobre una superficie oscura.
    Rectangle {
        anchors.fill: parent; anchors.margins: 5; radius: 24; color: "transparent"
        border.width: 1; border.color: "#B7DBE9"
    }
    Rectangle {
        x: 18; y: 18; width: parent.width - 36; height: 3; radius: 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: root.green }
            GradientStop { position: 0.38; color: root.cyan }
            GradientStop { position: 0.7; color: root.violet }
            GradientStop { position: 1; color: root.pink }
        }
    }

    RowLayout {
        anchors.fill: parent; anchors.margins: 22; spacing: 0
        // Plasma can publish its struts after the first Live frame.
        // Keep controls inside the shipped 54/59 logical-pixel panel reserves.
        anchors.topMargin: 22
        anchors.bottomMargin: 22
        Rectangle {
            Layout.fillHeight: true; Layout.preferredWidth: root.width < 900 ? 180 : 218
            color: "#0E1826"; radius: 15; border.color: "#33495E"; border.width: 1
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 12
                RowLayout {
                    Layout.fillWidth: true; spacing: 10
                    Rectangle {
                        width: 36; height: 36; radius: 18; color: "#162D39"; border.color: root.cyan
                        Text { anchors.centerIn: parent; text: "✦"; color: root.cyan; font.pixelSize: 20 }
                    }
                    ColumnLayout { spacing: 2
                        Text { text: "AURVIOS"; color: root.ink; font.bold: true; font.letterSpacing: 2; font.pixelSize: 15 }
                        Text { text: "WELCOME  ·  V1"; color: root.muted; font.pixelSize: 10; font.letterSpacing: 1 }
                    }
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: "#354657" }
                Text { text: qsTr("YOUR FIRST ENCOUNTER"); color: root.muted; font.pixelSize: 10; font.letterSpacing: 1.3 }
                Repeater {
                    model: root.nav
                    delegate: Button {
                        id: navButton
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true; implicitHeight: root.height < 620 ? 36 : 49
                        hoverEnabled: true
                        onClicked: root.page = index
                        background: Rectangle {
                            radius: 14; color: root.page === navButton.index ? "#1B3850" : "transparent"
                            border.width: navButton.visualFocus ? 2 : root.page === navButton.index ? 1 : 0
                            border.color: navButton.visualFocus ? "#f0faff" : root.page === navButton.index ? root.cyan : "transparent"
                            Studio.InteractionRim { anchors.fill: parent; corner: parent.radius; spec: interaction.spec; active: navButton.enabled && (navButton.hovered || navButton.down); suppressed: navButton.visualFocus || root.page === navButton.index || !navButton.enabled; pressed: navButton.down; motionAllowed: root.appMotionAllowed }
                        }
                        contentItem: RowLayout {
                            spacing: 12
                            Rectangle { width: 23; height: 23; radius: 9; color: root.page === navButton.index ? "#2F6370" : "#202D3D"
                                Text { anchors.centerIn: parent; text: String(navButton.index + 1); font.pixelSize: 12; color: root.page === navButton.index ? "#D3FBFF" : root.muted }
                            }
                            Text {
                                text: navButton.modelData; color: root.ink; font.pixelSize: 13; Layout.fillWidth: true
                                wrapMode: root.width < 900 ? Text.WordWrap : Text.NoWrap
                                maximumLineCount: root.width < 900 ? 2 : 1
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
                Item { Layout.fillHeight: true }
                Rectangle { Layout.fillWidth: true; height: 1; color: "#354657" }
                Text { text: qsTr("Your desktop. Your decisions."); color: root.muted; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                Text { text: qsTr("Based on Arch Linux"); color: "#8296AE"; font.pixelSize: 11 }
            }
        }
        Item { Layout.preferredWidth: 14 }
        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 14
            RowLayout {
                Layout.fillWidth: true; spacing: 8
                ColumnLayout { Layout.fillWidth: true; spacing: 3
                    Text { text: root.nav[root.page]; font.pixelSize: 27; font.bold: true; color: root.ink }
                    Text { text: qsTr("An experience born from your desktop."); font.pixelSize: 12; color: root.muted }
                }
                Rectangle {
                    width: 104; height: 28; radius: 14; color: "#152D32"; border.color: "#427978"
                    Text { anchors.centerIn: parent; text: "AurviOS"; color: "#8AE5DB"; font.pixelSize: 10; font.bold: true; font.letterSpacing: 0.6 }
                }
            }
            Rectangle {
                Layout.fillWidth: true; height: 4; radius: 2; color: "#273144"
                Rectangle {
                    id:stepFill
                    width: stepMotion.value; height: parent.height; radius: 2
                    Studio.MotionValue {id:stepMotion;targetValue:stepFill.parent.width*(root.page+1)/root.nav.length;spec:({});role:"hover";motionAllowed:root.appMotionAllowed;baseMs:250}
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: root.green }
                        GradientStop { position: 0.5; color: root.cyan }
                        GradientStop { position: 1; color: root.pink }
                    }
                }
            }
            Flickable {
                id: pageViewport
                objectName: "welcomePageViewport"
                Layout.fillHeight: true; Layout.fillWidth: true
                Layout.minimumHeight: 0
                clip: true
                contentWidth: width
                contentHeight: {
                    let extent = height
                    for (const page of contentItem.children)
                        if (page.visible) extent = Math.max(extent, page.height)
                    return extent
                }
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                onWidthChanged: contentX = 0
                // INTRO
                ColumnLayout {
                    width: pageViewport.width; height: Math.max(pageViewport.height, implicitHeight); spacing: 14; visible: root.page === 0
                    Rectangle {
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 220
                        radius: 18; color: "#07111D"; border.color: "#507080"; border.width: 1; clip: true
                        Image {
                            readonly property bool narrow: parent.width < 570
                            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                            anchors.topMargin: narrow ? 24 : 0
                            height: narrow ? width * 218 / 1600 : parent.height
                            source: "capsule-banner.jpg"; fillMode: Image.PreserveAspectFit; opacity: 0.96; smooth: true
                        }
                        Rectangle { anchors.fill: parent; color: "#0A1223"; opacity: 0.24 }
                        Rectangle {
                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom; height: 138
                            gradient: Gradient { GradientStop { position: 0; color: "#00091620" }
                                GradientStop { position: 1; color: "#EF08121F" } }
                        }
                        Column {
                            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 25; spacing: 7
                            Text { text: qsTr("Welcome to AurviOS"); color: "#BCEAFF"; font.pixelSize: 11; font.letterSpacing: 2.1 }
                            Text { text: qsTr("A living desktop."); font.pixelSize: 32; font.bold: true; color: "white" }
                            Text { text: qsTr("Designed to be by your side, while staying yours."); color: "#DEE8F2"; font.pixelSize: 13 }
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true; columnSpacing: 12; rowSpacing: 12
                        columns: pageViewport.width >= 570 ? 3 : 1
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; Layout.fillWidth: true; title: qsTr("Discover"); detail: qsTr("Island, Orbe and the elements that bring AurviOS to life."); symbol: "◈"; accent: root.cyan; onActivated: root.page = 1 }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; Layout.fillWidth: true; title: qsTr("Your assistant"); detail: qsTr("Meet Aurvi Mind and check its configuration."); symbol: "✧"; accent: root.violet; onActivated: root.page = 2 }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; Layout.fillWidth: true; title: qsTr("Your device"); detail: qsTr("Review the system using real data, without making changes."); symbol: "⌁"; accent: root.green; onActivated: root.page = 3 }
                    }
                }
                // DESCUBRIR: tres identidades visuales reales, cada una con su propia escena.
                // La imagen y el PulseCore NO alteran los plasmoides originales.
                ColumnLayout {
                    width: pageViewport.width; height: Math.max(pageViewport.height, implicitHeight); spacing: 10; visible: root.page === 1
                    Text { text: qsTr("Three elements that define AurviOS"); font.pixelSize: 20; font.bold: true; color: root.ink }
                    Text { text: qsTr("Explore their original look and discover how they accompany you on the desktop."); color: root.muted; font.pixelSize: 12 }
                    Rectangle {
                        Layout.fillWidth: true; Layout.preferredHeight: 104
                        radius: 14; color: "#0D1423"; border.width: 1; border.color: "#436071"; clip: true
                        Image { anchors.fill: parent; anchors.margins: 2; source: "capsule-banner.jpg"; fillMode: Image.PreserveAspectFit; smooth: true }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 9
                        Repeater {
                            model: root.tour
                            delegate: Button {
                                id: selector
                                required property int index
                                required property var modelData
                                Layout.fillWidth: true; Layout.preferredHeight: 82
                                hoverEnabled: true
                                onClicked: root.tourIndex = index
                                background: Rectangle {
                                    radius: 13
                                    color: root.tourIndex === selector.index ? "#1C3448" : "#112033"
                                    border.color: selector.visualFocus ? "#f0faff" : root.tourIndex === selector.index ? root.cyan : "#43576C"
                                    border.width: selector.visualFocus || root.tourIndex === selector.index ? 2 : 1
                                    Studio.InteractionRim { anchors.fill: parent; corner: parent.radius; spec: interaction.spec; active: selector.enabled && (selector.hovered || selector.down); suppressed: selector.visualFocus || root.tourIndex === selector.index || !selector.enabled; pressed: selector.down; motionAllowed: root.appMotionAllowed }
                                }
                                contentItem: RowLayout {
                                    spacing: 9
                                    Item {
                                        Layout.preferredWidth: 118; Layout.fillHeight: true
                                        IslandPreview {
                                            visible: selector.index === 0
                                            anchors.centerIn: parent; width: 116; height: 72
                                        }
                                        OrbePreview {
                                            visible: selector.index === 1
                                            anchors.centerIn: parent; width: 116; height: 72
                                        }
                                        PulseCore {
                                            visible: selector.index === 2
                                            anchors.centerIn: parent
                                            width: 76; height: 76; lifeClock: root.appMotionAllowed ? root.aiClock : 0; motionAllowed: root.appMotionAllowed
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; spacing: 3
                                        Text { text: selector.modelData.name; color: root.ink; font.bold: true; font.pixelSize: 13; elide: Text.ElideRight; Layout.fillWidth: true }
                                        Text { text: selector.modelData.subtitle; color: root.muted; font.pixelSize: 10; wrapMode: Text.WordWrap; Layout.fillWidth: true; maximumLineCount: 2; elide: Text.ElideRight }
                                    }
                                }
                            }
                        }
                    }
                    Rectangle {
                        id: feature
                        Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 185
                        radius: 16; color: "#101E30"; border.color: "#4B6980"; border.width: 1
                        RowLayout {
                            anchors.fill: parent; anchors.margins: 14; spacing: 18
                            Rectangle {
                                Layout.preferredWidth: Math.max(275, feature.width * 0.49)
                                Layout.fillHeight: true
                                radius: 13; color: "#09131F"; border.color: "#314B60"
                                // Cada identidad ocupa la misma escena, sin estirar su geometría.
                                IslandPreview {
                                    visible: root.tourIndex === 0
                                    anchors.centerIn: parent
                                    width: Math.min(345, parent.width - 24)
                                    height: Math.min(156, parent.height - 16)
                                }
                                OrbePreview {
                                    visible: root.tourIndex === 1
                                    anchors.centerIn: parent
                                    width: Math.min(345, parent.width - 24)
                                    height: Math.min(156, parent.height - 16)
                                }
                                PulseCore {
                                    visible: root.tourIndex === 2
                                    anchors.centerIn: parent
                                    width: Math.min(151, parent.width - 24, parent.height - 12)
                                    height: width; lifeClock: root.appMotionAllowed ? root.aiClock : 0; motionAllowed: root.appMotionAllowed
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 10
                                Item { Layout.fillHeight: true }
                                Text { text: root.tour[root.tourIndex].name; color: root.ink; font.pixelSize: 24; font.bold: true }
                                Text { text: root.tour[root.tourIndex].subtitle; color: root.cyan; font.pixelSize: 13; font.bold: true }
                                Text {
                                    Layout.fillWidth: true; text: root.tour[root.tourIndex].detail
                                    color: "#DBE6F2"; font.pixelSize: 13; wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true; text: root.tour[root.tourIndex].hint
                                    color: "#97B9CD"; font.pixelSize: 11; wrapMode: Text.WordWrap
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        text: root.tour[root.tourIndex].note
                        color: root.muted; font.pixelSize: 11; wrapMode: Text.WordWrap
                    }
                }
                // AI — el PulseCore es el componente ORIGINAl, sin ejecutar el plasmoide
                ColumnLayout {
                    width: pageViewport.width; height: Math.max(pageViewport.height, implicitHeight); spacing: 9; visible: root.page === 2
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 146
                        radius: 17; color: "#131B2F"; border.color: "#665885"
                        RowLayout { anchors.fill: parent; anchors.margins: 12; spacing: 14
                            PulseCore { Layout.preferredWidth: 122; Layout.preferredHeight: 122
                                lifeClock: root.appMotionAllowed ? root.aiClock : 0; motionAllowed: root.appMotionAllowed; pointerInside: aiHover.containsMouse }
                            MouseArea { id: aiHover; Layout.preferredWidth: 0; Layout.preferredHeight: 0; hoverEnabled: true }
                            ColumnLayout { Layout.fillWidth: true; spacing: 5
                                Text { text: "Aurvi Mind"; font.pixelSize: 23; font.bold: true; color: root.ink }
                                Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 12; color: root.muted
                                    text: qsTr("Local mode checks your device, notifies you and guides you. AI mode is optional and requires a provider.") }
                                Text { font.pixelSize: 11; color: root.ai.config_exists ? root.green : "#FFD69A"
                                    text: root.ai.config_exists ? qsTr("Existing configuration found") : qsTr("No previous configuration found") }
                            }
                        }
                    }
                    CapsuleButton { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed;
                        text: qsTr("Set up Aurvi Mind")
                        onClicked: root.requestApi("/open-settings", {}, function(r) {
                            root.saveStatus = r.error || qsTr("Complete and confirm your choice in the HUD.")
                        })
                    }
                    CapsuleButton { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; text: qsTr("Check status"); onClicked: root.refreshEffective() }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                        text: qsTr("Codex uses native approval when required. Local Ollama supports text conversation. OpenCode and other remote providers are unavailable.") }
                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.ink; text: root.saveStatus }
                }
                // SYSTEM — acciones directas verificables, SOLO lectura
                ColumnLayout {
                    width: pageViewport.width; height: Math.max(pageViewport.height, implicitHeight); spacing: 11; visible: root.page === 3
                    Text { text: qsTr("Get AurviOS ready for your first day"); font.pixelSize: 20; font.bold: true; color: root.ink }
                    Text { text: qsTr("Direct checks. No packages are installed and no repositories are changed."); color: root.muted; font.pixelSize: 12 }
                    GridLayout { Layout.fillWidth: true; columns: 2; rowSpacing: 8; columnSpacing: 8
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; enabled: !root.actionBusy; Layout.fillWidth: true; title: qsTr("Check for updates");
                            property string description: qsTr("Check pending packages without installing them."); symbol: "↻"; accent: root.cyan;
                            detail: root.currentAction === "updates" ? root.actionStatus : description
                            onActivated: root.runCheck("updates") }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; enabled: !root.actionBusy; Layout.fillWidth: true; title: qsTr("Install updates");
                            property string description: qsTr("Open the full update with administrator authorization.")
                            detail: root.currentAction === "install-updates" ? root.actionStatus : description
                            onActivated: root.runCheck("install-updates") }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; enabled: !root.actionBusy; Layout.fillWidth: true; title: qsTr("Optimize mirrors");
                            property string description: qsTr("Checks HTTPS servers and preserves your previous configuration.")
                            detail: root.currentAction === "optimize-mirrors" ? root.actionStatus : description
                            onActivated: root.runCheck("optimize-mirrors") }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; enabled: !root.actionBusy; Layout.fillWidth: true; title: qsTr("Review mirrors");
                            property string description: qsTr("Shows active repositories; it does not measure download speed."); symbol: "≋"; accent: root.violet;
                            detail: root.currentAction === "mirrors" ? root.actionStatus : description
                            onActivated: root.runCheck("mirrors") }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; enabled: !root.actionBusy; Layout.fillWidth: true; title: qsTr("System health");
                            property string description: qsTr("CPU, memory and device health."); symbol: "✳"; accent: root.green;
                            detail: root.currentAction === "health" ? root.actionStatus : description
                            onActivated: root.runCheck("health") }
                        WelcomeCard { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; enabled: !root.actionBusy; Layout.fillWidth: true; title: qsTr("Storage");
                            property string description: qsTr("Available space and visible snapshots."); symbol: "◫"; accent: root.pink;
                            detail: root.currentAction === "storage" ? root.actionStatus : description
                            onActivated: root.runCheck("storage") }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 135; radius: 15
                        color: "#152438"; border.color: "#486278"
                        ColumnLayout { anchors.fill: parent; anchors.margins: 13; spacing: 8
                            Text { text: root.actionBusy ? qsTr("Checking...") : qsTr("Check result");
                                color: root.cyan; font.pixelSize: 14; font.bold: true }
                            ScrollView { id: resultsScroll; Layout.fillWidth: true; Layout.fillHeight: true; clip: true
                                contentWidth: availableWidth
                                TextArea { width: resultsScroll.availableWidth; text: root.actionStatus; readOnly: true; wrapMode: TextArea.Wrap;
                                    color: root.ink; font.pixelSize: 12; selectByMouse: true;
                                    background: Rectangle { color: "transparent" } }
                            }
                        }
                    }
                    Text { text: qsTr("System changes are made later with authorized tools.");
                        font.pixelSize: 11; color: root.muted; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                }
                // FINISH
                ColumnLayout {
                    width: pageViewport.width; height: Math.max(pageViewport.height, implicitHeight); spacing: 16; visible: root.page === 4
                    Item { Layout.fillHeight: true }
                    Rectangle {
                        Layout.alignment: Qt.AlignHCenter; width: 116; height: 116; radius: 58; color: "#162937"; border.color: root.cyan
                        Text { anchors.centerIn: parent; text: "✓"; color: root.green; font.pixelSize: 56; font.bold: true }
                    }
                    Text { Layout.alignment: Qt.AlignHCenter; text: runtime.completed ? qsTr("Setup complete") : qsTr("Your space is here."); font.pixelSize: 30; font.bold: true; color: root.ink }
                    Text { Layout.alignment: Qt.AlignHCenter; Layout.maximumWidth: 540; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap
                        text: qsTr("You've met the essential elements of AurviOS. Close this window and return anytime from the Start menu."); font.pixelSize: 15; color: root.muted }
                    Rectangle { Layout.alignment: Qt.AlignHCenter; Layout.preferredWidth: 440; Layout.preferredHeight: 85; radius: 15; color: "#172438"; border.color: "#465E72"
                        Text { anchors.fill: parent; anchors.margins: 16; verticalAlignment: Text.AlignVCenter; wrapMode: Text.WordWrap; color: root.ink; font.pixelSize: 13
                            text: root.saveStatus + "\n" + root.checkSummary }
                    }
                    Item { Layout.fillHeight: true }
                }
            }
            RowLayout {
                Layout.fillWidth: true; spacing: 12
                Text { text: (root.page + 1) + " / " + root.nav.length; color: root.muted; font.pixelSize: 12 }
                Item { Layout.fillWidth: true }
                CapsuleButton { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; text: qsTr("Back"); enabled: root.page > 0; onClicked: root.page = Math.max(0, root.page - 1) }
                CapsuleButton { appSpec: interaction.spec; appMotionAllowed: root.appMotionAllowed; objectName: "welcome-continue"; text: root.page === 4 ? (runtime.completed ? qsTr("Close") : qsTr("Finish")) : qsTr("Continue"); primary: true
                    onClicked: { if (root.page !== 4) root.page++; else if (runtime.completed) root.close(); else root.finishSetup() }
                }
            }
        }
    }
}
