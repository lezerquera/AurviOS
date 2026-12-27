import QtQuick
import QtWebSockets
import "../code/utils.js" as Utils
import org.kde.plasma.plasmoid
import "../"

Item {
    id: root
    property string command: ""
    property string stdout: ""
    readonly property string stderr: commandError || captureError
    property string commandError: ""
    // A process receipt can arrive even when its audio thread cannot start.
    property string captureError: ""
    property bool running: stdout !== ""
    property string pid: ""
    property bool isReady: false
    property bool pendingRestart: false

    readonly property string toolsDir: Qt.resolvedUrl("../tools").toString().substring(7) + "/"
    readonly property string commandMonitorTool: "'" + toolsDir + "commandMonitor'"
    readonly property string monitorCommand: `${commandMonitorTool} ${server.url} "${command}"`

    property var logger: Logger.create(Plasmoid.configuration.debugMode ? LoggingCategory.Debug : LoggingCategory.Info)

    // run command
    RunCommand {
        id: runCommand
        onExited: (cmd, exitCode, exitStatus, stdout, stderr) => {
            if (exitCode !== 0) {
                root.logger.error(`ProcessMonitorFallback cmd: ${cmd}, exitCode: ${exitCode}, exitStatus: ${exitStatus}, stdout: ${stdout}, stderr: ${stderr}`);
                root.commandError = stderr;
            } else {
                root.logger.debug(`cmd: ${cmd}, exitCode: ${exitCode}, exitStatus: ${exitStatus}, stdout: ${stdout}, stderr: ${stderr}`);
            }
            root.stdout = "";
            root.pid = "";
        }
    }

    // get live output lines
    WebSocketServer {
        id: server
        listen: true
        onUrlChanged: url => {
            root.logger.debug("started websocket server:", url);
        }
        onClientConnected: webSocket => {
            webSocket.onTextMessageReceived.connect(function (message) {
                if (message) {
                    if (message.includes("ERROR:")) {
                        logger.error(message);
                        root.commandError = message;
                        if (message.includes("Audio thread exited unexpectedly"))
                            root.captureError = message;
                        root.stdout = "";
                        root.pid = "";
                        return;
                    }
                    if (message.includes("PID:")) {
                        root.pid = message.trim().split(" ")[1];
                        logger.debug(`started ${root.monitorCommand} with pid:`, root.pid);
                        root.commandError = "";
                        root.pendingRestart = false;
                        return;
                    }
                    const sample = message.trim().replace(/"/g, "");
                    if (root.captureError && /^\d+(;\d+)*;?$/.test(sample) &&
                            sample.split(";").some(value => Number(value) > 0))
                        root.captureError = "";
                    root.stdout = sample;
                }
            });
        }
    }

    function start() {
        logger.debug("ProcessMonitorFallback.start()");
        pendingRestart = true;
        Utils.delay(100, () => {
            isReady = true;
            runCommand.run(root.monitorCommand);
        }, root);
    }

    function stop() {
        logger.debug("ProcessMonitorFallback.stop()");
        if (pid) {
            runCommand.run(`kill -TERM ${pid}`);
        }
    }

    function restart() {
        if (pendingRestart)
            return;
        logger.debug("ProcessMonitorFallback.restart()");
        stop();
        start();
    }

    onCommandChanged: {
        if (command == "")
            return;
        logger.debug("ProcessMonitorFallback.onCommandChanged:", command);
        restart();
    }
}
