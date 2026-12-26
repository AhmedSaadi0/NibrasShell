// themes/modules/DepthEffectController.qml

import QtQuick
import Quickshell
import Quickshell.Io
import "root:/config"
import "root:/utils" as Utils

QtObject {
    id: root

    property var activeThemeInstance: null
    property string currentThemeName: ""

    signal creatingOverlayImageStarted
    signal unusedCachedOverlayImagesDeleted
    signal creatingOverlayImageFinished(string newImagePath)

    function createOverlayImage({
        wallpaper,
        outputPath,
        model = "u2net",
        alphaMatting = false,
        foregroundThreshold = 240,
        backgroundThreshold = 10,
        erodeSize = 10
    }) {
        if (!App.pathsReady || App.pythonPath === "") {
            console.warn("[DepthEffectController] Skipping overlay creation: paths not ready or python missing");
            return;
        }
        const cacheFolderPath = App.depthMasksPath;
        const cachedImageName = Utils.Helper.generateRandomString(10);
        const newImagePath = `${cacheFolderPath}/${cachedImageName}.png`;

        const commandOptions = {
            wallpaperPath: wallpaper,
            outputPath: newImagePath,
            model: model || "u2net",
            alphaMatting: alphaMatting || false,
            foregroundThreshold: foregroundThreshold || 240,
            backgroundThreshold: backgroundThreshold || 10,
            erodeSize: erodeSize || 10
        };

        createOverlayImageProcess.command = Utils.Helper.createImageOverlayRembg(commandOptions);
        createOverlayImageProcess.start(newImagePath);
    }

    function cleardUnusedOverlayImages() {
        if (!App.pathsReady || App.pythonPath === "") {
            console.warn("[DepthEffectController] Skipping cleanup: paths not ready or python missing");
            return;
        }
        const jsonDir = App.userThemesFolderPath;
        const imagesDir = App.depthMasksPath;

        removeUnusedCachedOverlayImagesProcess.command = Utils.Helper.removeUnusedCachedOverlayImages({
            jsonDir: jsonDir,
            imagesDir: imagesDir
        });
        removeUnusedCachedOverlayImagesProcess.start();
    }

    property var createOverlayImageProcess: Process {
        // id: createOverlayImageProcess
        property string newImagePath
        stdout: StdioCollector {
            onStreamFinished: {
                root.creatingOverlayImageFinished(createOverlayImageProcess.newImagePath);
            }
        }
        stderr: SplitParser {
            onRead: data => console.error("[DepthEffectController] Error creating wallpaper overlay:", data)
        }

        function start(imagePath) {
            this.newImagePath = imagePath;
            this.running = true;
            root.creatingOverlayImageStarted();
        }
    }

    property var removeUnusedCachedOverlayImagesProcess: Process {
        // id: removeUnusedCachedOverlayImagesProcess
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.unusedCachedOverlayImagesDeleted();
                } catch (e) {
                    console.error("[DepthEffectController] Failed to parse wallpapers list:", e);
                }
            }
        }
        stderr: SplitParser {
            onRead: data => console.error("[DepthEffectController] Error getting wallpaper list:", data)
        }

        function start(imagePath) {
            this.running = true;
        }
    }
}
