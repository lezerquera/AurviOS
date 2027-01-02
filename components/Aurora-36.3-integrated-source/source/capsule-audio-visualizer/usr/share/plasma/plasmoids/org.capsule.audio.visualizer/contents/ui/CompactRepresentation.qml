import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import "./components"
import "code/enum.js" as Enum
import "code/globals.js" as Globals
import "code/utils.js" as Utils

Item {
    id: root
    property var aurviStudioSurface: null

    Layout.preferredWidth: Plasmoid.configuration.expanding || main.onDesktop ? -1 : content.implicitWidth + 24
    Layout.preferredHeight: Plasmoid.configuration.expanding || main.onDesktop ? -1 : content.implicitHeight + 12
    Layout.minimumWidth: Plasmoid.configuration.expanding ? (main.horizontal ? Plasmoid.configuration.minimumLength : -1) : Layout.preferredWidth
    Layout.minimumHeight: Plasmoid.configuration.expanding ? (!main.horizontal ? Plasmoid.configuration.minimumLength : -1) : Layout.preferredHeight
    Layout.fillHeight: main.horizontal || Plasmoid.configuration.expanding || main.onDesktop
    Layout.fillWidth: !main.horizontal || Plasmoid.configuration.expanding || main.onDesktop

    readonly property real screenWidth: Plasmoid.containment.screenGeometry.width
    readonly property real compactRatio: screenWidth > 0 ? Math.max(0, Math.min(1, (screenWidth - 1280) / 360)) : 1
    readonly property int adaptiveLength: Math.max(1, Math.round(Plasmoid.configuration.length * (0.52 + 0.48 * compactRatio)))
    readonly property bool narrowBottom: Plasmoid.location === PlasmaCore.Types.BottomEdge && screenWidth > 0 && (screenWidth <= 1100 || main.aurviBottomCompact)
    readonly property int horizontalLength: narrowBottom ? Math.min(46, adaptiveLength) : adaptiveLength

    property int framerate: Plasmoid.configuration.framerate
    property int barGap: Plasmoid.configuration.barGap
    property int barWidth: Plasmoid.configuration.barWidth
    property int blockHeight: Plasmoid.configuration.blockHeight
    property int blockSpacing: Plasmoid.configuration.blockSpacing
    property int noiseReduction: Plasmoid.configuration.noiseReduction
    property int monstercat: Plasmoid.configuration.monstercat
    property int waves: Plasmoid.configuration.waves
    property bool centeredBars: Plasmoid.configuration.centeredBars
    property int waveMode: Plasmoid.configuration.waveMode
    property bool roundedBars: Plasmoid.configuration.roundedBars
    property int visualizerStyle: Plasmoid.configuration.visualizerStyle
    property bool circleMode: Plasmoid.configuration.circleMode
    property real circleModeSize: Plasmoid.configuration.circleModeSize
    property bool fillWave: Plasmoid.configuration.fillWave
    property int orientation: Plasmoid.configuration.orientation
    property bool disableLeftClick: Plasmoid.configuration.disableLeftClick
    property bool stereo: Plasmoid.configuration.outputChannels === "stereo"
    property bool waveSimulateWaveform: Plasmoid.configuration.waveSimulateWaveform
    property bool circleModeFill: Plasmoid.configuration.circleModeFill
    property bool pinnedDownSides: Plasmoid.configuration.pinnedDownSides
    property bool waveform: Plasmoid.configuration.waveform
    clip: !Plasmoid.configuration.debugMode

    property var logger: Logger.create(Plasmoid.configuration.debugMode ? LoggingCategory.Debug : LoggingCategory.Info)

    property var barColorsCfg: {
        let barColors;
        try {
            barColors = JSON.parse(Plasmoid.configuration.barColors);
        } catch (e) {
            logger.error(e, e.stack);
            globalSettings = Globals.baseBarColors;
        }
        const config = Utils.mergeConfigs(Globals.baseBarColors, barColors);
        // Upgrade only the exact 0.1.0 factory palette; preserve user customizations.
        if (config.sourceType === Enum.ColorSourceType.List
            && JSON.stringify(config.list) === JSON.stringify(["#D9E6FF", "#B9CDF5", "#7CA9D9", "#8CC9E8", "#FFFFFF"])) {
            config.list = Globals.baseBarColors.list.slice();
        }
        const configStr = JSON.stringify(config);
        if (Plasmoid.configuration.barColors !== configStr) {
            Plasmoid.configuration.barColors = configStr;
            Plasmoid.configuration.writeConfig();
        }
        return config;
    }

    property var waveFillColorsCfg: {
        let waveFillColors;
        try {
            waveFillColors = JSON.parse(Plasmoid.configuration.waveFillColors);
        } catch (e) {
            logger.error(e, e.stack);
            globalSettings = Globals.baseWaveFillColors;
        }
        const config = Utils.mergeConfigs(Globals.baseWaveFillColors, waveFillColors);
        const configStr = JSON.stringify(config);
        if (Plasmoid.configuration.waveFillColors !== configStr) {
            Plasmoid.configuration.waveFillColors = configStr;
            Plasmoid.configuration.writeConfig();
        }
        return config;
    }

    property var inactiveBlockColorsCfg: {
        let inactiveBlockColors;
        try {
            inactiveBlockColors = JSON.parse(Plasmoid.configuration.inactiveBlockColors);
        } catch (e) {
            logger.error(e, e.stack);
            globalSettings = Globals.baseInactiveBlockColors;
        }
        const config = Utils.mergeConfigs(Globals.baseInactiveBlockColors, inactiveBlockColors);
        const configStr = JSON.stringify(config);
        if (Plasmoid.configuration.inactiveBlockColors !== configStr) {
            Plasmoid.configuration.inactiveBlockColors = configStr;
            Plasmoid.configuration.writeConfig();
        }
        return config;
    }
    property bool drawInactiveBlocks: Plasmoid.configuration.drawInactiveBlocks

    // Capsule frame belongs to the plasmoid surface, not to Panel Colorizer.
    // Intentionally drawn behind the original CAVA visualization and mouse handler.
    Rectangle {
        id: capsuleOuterFrame
        objectName: "aurviStudioOwnedSurface"
        anchors.fill: parent
        radius: Math.min(12, Math.min(width, height) / 2)
            topLeftRadius: root.aurviStudioSurface ? root.aurviStudioSurface.tl : Math.min(12, Math.min(width,height)/2)
            topRightRadius: root.aurviStudioSurface ? root.aurviStudioSurface.tr : Math.min(12, Math.min(width,height)/2)
            bottomLeftRadius: root.aurviStudioSurface ? root.aurviStudioSurface.bl : Math.min(12, Math.min(width,height)/2)
            bottomRightRadius: root.aurviStudioSurface ? root.aurviStudioSurface.br : Math.min(12, Math.min(width,height)/2)
        color: "#162A4355"
        border.width: root.aurviStudioSurface ? 0 : 2
        property color capsuleBorderColor: "#FFFFFF"
        border.color: capsuleBorderColor
        clip: false
        SequentialAnimation on capsuleBorderColor {
            paused: !capsuleOuterFrame.visible
            loops: Animation.Infinite
            ColorAnimation { to: "#D9E6FF"; duration: 2400 }
            ColorAnimation { to: "#B9CDF5"; duration: 2400 }
            ColorAnimation { to: "#FFFFFF"; duration: 2400 }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: 3
            radius: Math.max(0, parent.radius - 3)
            topLeftRadius: root.aurviStudioSurface ? Math.max(0,root.aurviStudioSurface.tl-3) : Math.max(0,parent.radius-3)
            topRightRadius: root.aurviStudioSurface ? Math.max(0,root.aurviStudioSurface.tr-3) : Math.max(0,parent.radius-3)
            bottomLeftRadius: root.aurviStudioSurface ? Math.max(0,root.aurviStudioSurface.bl-3) : Math.max(0,parent.radius-3)
            bottomRightRadius: root.aurviStudioSurface ? Math.max(0,root.aurviStudioSurface.br-3) : Math.max(0,parent.radius-3)
            color: "transparent"
            border.width: root.aurviStudioSurface && (!root.aurviStudioSurface.border || root.aurviStudioSurface.precisionBorder) ? 0 : 2
            border.color: "#73D9E6FF"
        }
    }

    RowLayout {
        id: content
        height: [Enum.Orientation.Left, Enum.Orientation.Right].includes(root.orientation) ? Math.max(0, parent.width - 24) : Math.max(0, parent.height - 12)
        width: [Enum.Orientation.Left, Enum.Orientation.Right].includes(root.orientation) ? Math.max(0, parent.height - 12) : Math.max(0, parent.width - 24)
        anchors.centerIn: parent
        spacing: 0
        Visualizer {
            id: visualizer
            visualizerStyle: root.visualizerStyle
            circleMode: root.circleMode
            circleModeSize: root.circleModeSize
            circleModeFill: root.circleModeFill
            barWidth: root.barWidth
            blockHeight: root.blockHeight
            blockSpacing: root.blockSpacing
            barGap: root.barGap
            centeredBars: root.centeredBars
            waveMode: root.waveMode
            roundedBars: root.roundedBars
            fillWave: root.fillWave
            barColorsCfg: root.barColorsCfg
            waveFillColorsCfg: root.waveFillColorsCfg
            inactiveBlockColorsCfg: root.inactiveBlockColorsCfg
            drawInactiveBlocks: root.drawInactiveBlocks
            waveSimulateWaveform: root.waveSimulateWaveform
            waveform: root.waveform
            values: {
                let values = [...cava.values];
                if (circleMode && root.stereo) {
                    return Utils.swapChannels(values);
                }
                if (root.visualizerStyle === Enum.VisualizerStyles.Wave && root.pinnedDownSides && !root.circleMode && !root.waveform) {
                    values[0] = 0;
                    values[values.length - 1] = 0;
                }
                return values;
            }
            debugMode: Plasmoid.configuration.debugMode
            visible: !cava.hasError && !cava.idle
            fixVertical: !main.horizontal
            Layout.preferredWidth: {
                if (circleMode) {
                    return main.minimumDimension;
                }
                return (main.horizontal && !Plasmoid.configuration.expanding) ? (main.onDesktop ? Plasmoid.configuration.length : root.horizontalLength) : -1;
            }
            Layout.preferredHeight: {
                if (circleMode) {
                    return main.minimumDimension;
                }
                return !(main.horizontal && !Plasmoid.configuration.expanding) ? Plasmoid.configuration.length : -1;
            }
            Layout.fillHeight: main.horizontal || Plasmoid.configuration.expanding || [Enum.Orientation.Left, Enum.Orientation.Right].includes(root.orientation) || main.onDesktop
            Layout.fillWidth: !main.horizontal || Plasmoid.configuration.expanding || [Enum.Orientation.Left, Enum.Orientation.Right].includes(root.orientation) || main.onDesktop
            Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter

            property var orientationBottom: Rotation {
                origin.x: Math.floor(visualizer.width / 2)
                origin.y: Math.floor(visualizer.height / 2)
                axis {
                    x: 1
                    y: 0
                    z: 0
                }
                angle: 0
            }
            property var orientationTop: Rotation {
                origin.x: Math.floor(visualizer.width / 2)
                origin.y: Math.floor(visualizer.height / 2)
                axis {
                    x: 1
                    y: 0
                    z: 0
                }
                angle: 180
            }
            property var orientationLeft: Rotation {
                origin.x: Math.floor(visualizer.width / 2)
                origin.y: Math.floor(visualizer.height / 2)
                angle: 90
            }
            property var orientationRight: Rotation {
                origin.x: Math.floor(visualizer.width / 2)
                origin.y: Math.floor(visualizer.height / 2)
                angle: -90
            }
            transform: {
                let t = [];
                if (main.orientation === Enum.Orientation.Top) {
                    t.push(orientationTop);
                }
                if (main.orientation === Enum.Orientation.Left) {
                    t.push(orientationLeft);
                }
                if (main.orientation === Enum.Orientation.Right) {
                    t.push(orientationRight);
                    t.push(orientationTop);
                }
                return t;
            }
        }
        Kirigami.Icon {
            Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
            Layout.preferredWidth: Kirigami.Units.iconSizes.roundedIconSize(Math.min(main.height, main.width))
            Layout.fillHeight: Layout.preferredWidth
            source: Qt.resolvedUrl("./icons/error.svg").toString().replace("file://", "")
            active: mouseArea.containsMouse
            isMask: true
            color: Kirigami.Theme.negativeTextColor
            visible: cava.hasError
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: enabled
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            main.expanded = !main.expanded;
        }
        enabled: !root.disableLeftClick || cava.hasError || main.expanded
    }

    PlasmaCore.ToolTipArea {
        anchors.fill: parent
        mainItem: Tooltip {}
        active: !Plasmoid.configuration.hideToolTip
    }
}
