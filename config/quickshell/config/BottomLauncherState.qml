// config/BottomLauncherState.qml
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

import "root:/config/EventNames.js" as Events

Singleton {
    id: root

    property bool isShown: false
    property string targetScreenName: ""
    property bool _pendingShow: false

    function toggle() {
        if (isShown) {
            hide();
        } else if (_pendingShow) {
            _pendingShow = false;
        } else {
            show();
        }
    }

    function show() {
        if (isShown || _pendingShow)
            return;
        _pendingShow = true;
        cursorPosProc.running = true;
    }

    function hide() {
        _pendingShow = false;
        if (isShown)
            isShown = false;
    }

    function showOnScreen(name) {
        if (!_pendingShow)
            return;
        _pendingShow = false;
        targetScreenName = name || fallbackScreenName();
        isShown = true;
    }

    function fallbackScreenName() {
        const screens = Quickshell.screens;
        if (!screens || screens.length === 0)
            return "";
        const focused = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
        for (let i = 0; i < screens.length; i++) {
            if (screens[i].name === focused)
                return focused;
        }
        return screens[0].name;
    }

    function screenNameAt(x, y) {
        const screens = Quickshell.screens || [];
        for (let i = 0; i < screens.length; i++) {
            const s = screens[i];
            if (x >= s.x && x < s.x + s.width && y >= s.y && y < s.y + s.height)
                return s.name;
        }
        return "";
    }

    function handleCursorOutput(output) {
        if (!_pendingShow)
            return;
        const parts = output.trim().split(",");
        let name = "";
        if (parts.length >= 2) {
            const x = parseFloat(parts[0]);
            const y = parseFloat(parts[1]);
            if (isFinite(x) && isFinite(y))
                name = screenNameAt(x, y);
        }
        showOnScreen(name || fallbackScreenName());
    }

    onIsShownChanged: {
        if (isShown)
            EventBus.emit(Events.BOTTOM_LAUNCHER_OPENED);
        else
            EventBus.emit(Events.BOTTOM_LAUNCHER_CLOSED);
    }

    Process {
        id: cursorPosProc
        command: ["hyprctl", "cursorpos"]

        stdout: StdioCollector {
            onStreamFinished: {
                root.handleCursorOutput(text.toString());
            }
        }

        onExited: exitCode => {
            if (root._pendingShow)
                root.showOnScreen(root.fallbackScreenName());
        }
    }
}
