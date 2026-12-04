import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Common
import qs.Modules.Plugins
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets

PluginComponent {
    id: root
    layerNamespacePlugin: "screen-recorder"
    // Resolve from the plugin's real install directory so renamed/duplicated
    // installs keep working; fall back to the default location.
    readonly property string scriptPath: {
        const dir = root.pluginService ? root.pluginService.getPluginPath(root.pluginId) : "";
        return (dir ? dir : Quickshell.env("HOME") + "/.config/DankMaterialShell/plugins/screenRecorderX") + "/record.sh";
    }
    readonly property string homeDir: Quickshell.env("HOME")
    property bool recordingActive: false
    property bool showSettings: false
    // Indices are coerced with Number() so values written by the settings page
    // (DMS SelectionSetting persists them as strings) and the popout (ints) match.
    property int langIndex: pluginData.langIndex !== undefined ? Number(pluginData.langIndex) : 1
    property bool recordAudio: pluginData.recordAudio || false
    property int codecIndex: pluginData.codecIndex !== undefined ? Number(pluginData.codecIndex) : 0
    property int framerateIndex: pluginData.framerateIndex !== undefined ? Number(pluginData.framerateIndex) : 0
    property string customFps: pluginData.customFps || "60"
    property int qualityIndex: pluginData.qualityIndex !== undefined ? Number(pluginData.qualityIndex) : 1
    property int resolutionIndex: pluginData.resolutionIndex !== undefined ? Number(pluginData.resolutionIndex) : 0
    property string customRes: pluginData.customRes || "1920x1080"
    property int formatIndex: pluginData.formatIndex !== undefined ? Number(pluginData.formatIndex) : 0
    property int savePathIndex: pluginData.savePathIndex !== undefined ? Number(pluginData.savePathIndex) : 0
    property string customPath: pluginData.customPath || ""
    property bool zenityRunning: false
    property string pendingZenityType: ""
    Timer { id: zenityTimer; interval: 300; onTriggered: root.execZenity() }

    readonly property var codecs: ["libx264", "h264_vaapi", "libx265"]
    readonly property var codecDesc_zh: ["CPU\u7f16\u7801\u00b7\u901a\u7528", "Intel\u786c\u7f16\u00b7\u4f4eCPU", "H.265\u00b7\u9ad8\u538b\u7f29"]
    readonly property var codecDesc_en: ["CPU\u00b7Universal", "Intel HW\u00b7Low CPU", "H.265\u00b7High Compress"]
    readonly property var framerates: ["24", "30", "48", "60", "90", "120", "144", "240"]
    readonly property var qualities: ["low", "medium", "high"]
    readonly property var qualityDesc_zh: ["CRF 28\u00b7\u6587\u4ef6\u5c0f", "CRF 23\u00b7\u5747\u8861", "CRF 18\u00b7\u9ad8\u753b\u8d28"]
    readonly property var qualityDesc_en: ["CRF 28\u00b7Small", "CRF 23\u00b7Balanced", "CRF 18\u00b7High Quality"]
    readonly property var resolutions: ["native", "3840x2160", "2560x1440", "1920x1080", "1280x720"]
    readonly property var resolutionLabels_zh: ["\u539f\u59cb", "4K", "2K", "1080p", "720p"]
    readonly property var resolutionLabels_en: ["Native", "4K", "2K", "1080p", "720p"]
    readonly property var formats: ["mp4", "mkv", "webm", "gif"]
    readonly property var savePathDirs: ["Videos", "Desktop", "Documents", "Downloads"]
    readonly property var savePathLabels: ["~/Videos", "~/Desktop", "~/Documents", "~/Downloads"]
    readonly property bool isZh: root.langIndex === 0
    readonly property var t: ({
        "zh": { "title": "\u5f55\u5c4f", "settings": "\u8bbe\u7f6e", "back": "\u8fd4\u56de", "language": "\u8bed\u8a00", "recordAudio": "\u5f55\u5236\u97f3\u9891", "codec": "\u7f16\u7801\u5668", "framerate": "\u5e27\u7387", "quality": "\u8d28\u91cf", "resolution": "\u5206\u8fa8\u7387", "format": "\u683c\u5f0f", "savePath": "\u4fdd\u5b58\u8def\u5f84", "area": "\u533a\u57df\u5f55\u5236", "screen": "\u5168\u5c4f\u5f55\u5236", "stop": "\u505c\u6b62\u5f55\u5236", "toastArea": "\u9009\u62e9\u5f55\u5236\u533a\u57df...", "toastScreen": "\u5f00\u59cb\u5f55\u5236", "toastStop": "\u5f55\u5236\u5df2\u505c\u6b62", "zh": "\u4e2d\u6587", "en": "English", "fpsTitle": "\u81ea\u5b9a\u4e49\u5e27\u7387", "fpsHint": "\u8f93\u5165\u5e27\u7387 (1-360)", "resTitle": "\u81ea\u5b9a\u4e49\u5206\u8fa8\u7387", "resHint": "\u5982 1920x1080", "pathTitle": "\u9009\u62e9\u4fdd\u5b58\u76ee\u5f55" },
        "en": { "title": "Recorder", "settings": "Settings", "back": "Back", "language": "Language", "recordAudio": "Record Audio", "codec": "Codec", "framerate": "Framerate", "quality": "Quality", "resolution": "Resolution", "format": "Format", "savePath": "Save Path", "area": "Record Area", "screen": "Record Screen", "stop": "Stop Recording", "toastArea": "Select area...", "toastScreen": "Recording started", "toastStop": "Recording stopped", "zh": "\u4e2d\u6587", "en": "English", "fpsTitle": "Custom Framerate", "fpsHint": "Enter FPS (1-360)", "resTitle": "Custom Resolution", "resHint": "e.g. 1920x1080", "pathTitle": "Select Save Directory" }
    })[root.isZh ? "zh" : "en"]

    // Poll only while a recording is pending or running. Idle sessions spawn no
    // processes; a recording started outside the plugin (keybind, earlier shell
    // session) is picked up when the popout opens.
    Timer {
        interval: root.pendingStart && !root.recordingActive ? 700 : 1500
        repeat: true
        triggeredOnStart: true
        running: root.recordingActive || root.pendingStart
        onTriggered: root.refreshRecordingState()
    }
    property bool pendingStart: false
    // Consecutive "not running yet" answers tolerated while the script starts;
    // the first poll can beat it to writing its pending marker.
    property int pendingMisses: 0
    Component.onCompleted: root.refreshRecordingState()
    onInteractionActiveChanged: {
        if (root.interactionActive)
            root.refreshRecordingState();
    }
    function refreshRecordingState() {
        Proc.runCommand("recCheck", ["bash", root.scriptPath, "status"], (output, exitCode) => {
            if (exitCode === 0) {
                if (root.pendingStart) {
                    root.pendingStart = false;
                    root.pendingMisses = 0;
                    ToastService.showInfo(root.t.toastScreen);
                }
                root.recordingActive = true;
                return;
            }
            // Status 2 means the script is still up but not recording yet (area
            // selection); only a repeated plain "not running" is a failed start.
            if (root.pendingStart) {
                if (exitCode === 2 || ++root.pendingMisses < 3) {
                    root.recordingActive = false;
                    return;
                }
                root.pendingStart = false;
                root.pendingMisses = 0;
            }
            root.recordingActive = false;
        });
    }
    function save(key, value) { if (root.pluginService) root.pluginService.savePluginData(root.pluginId, key, value); }
    function stopRecording() { Quickshell.execDetached(["bash", root.scriptPath, "stop"]); ToastService.showInfo(root.t.toastStop); }
    pillClickAction: root.recordingActive ? function() { root.stopRecording(); } : null
    function getEffectiveFps() { return (framerateIndex === -1) ? customFps : framerates[framerateIndex]; }
    function getEffectiveRes() { return (resolutionIndex === -1) ? customRes : resolutions[resolutionIndex]; }
    function getEffectivePath() { return (savePathIndex === -1) ? customPath : (homeDir + "/" + savePathDirs[savePathIndex]); }
    function openZenityFps() { if (root.zenityRunning) return; root.zenityRunning = true; root.pendingZenityType = "fps"; zenityTimer.start(); }
    function openZenityRes() { if (root.zenityRunning) return; root.zenityRunning = true; root.pendingZenityType = "res"; zenityTimer.start(); }
    function openZenityPath() { if (root.zenityRunning) return; root.zenityRunning = true; root.pendingZenityType = "path"; zenityTimer.start(); }
    function execZenity() {
        var type = root.pendingZenityType;
        if (type === "fps") { Proc.runCommand("zenFps", ["zenity", "--entry", "--title", root.t.fpsTitle, "--text", root.t.fpsHint, "--entry-text", root.customFps], function(out, ec) { root.zenityRunning = false; if (ec === 0 && out.trim()) { root.customFps = out.trim(); root.framerateIndex = -1; root.save("customFps", root.customFps); root.save("framerateIndex", -1); } }); }
        else if (type === "res") { Proc.runCommand("zenRes", ["zenity", "--entry", "--title", root.t.resTitle, "--text", root.t.resHint, "--entry-text", root.customRes], function(out, ec) { root.zenityRunning = false; if (ec === 0 && out.trim()) { root.customRes = out.trim(); root.resolutionIndex = -1; root.save("customRes", root.customRes); root.save("resolutionIndex", -1); } }); }
        else if (type === "path") { var sd = root.customPath || (root.homeDir + "/Videos"); Proc.runCommand("zenPath", ["zenity", "--file-selection", "--directory", "--title", root.t.pathTitle, "--filename=" + sd], function(out, ec) { root.zenityRunning = false; if (ec === 0 && out.trim()) { var newPath = out.trim().replace(/\/$/, ""); root.customPath = newPath; root.savePathIndex = -1; root.save("customPath", newPath); root.save("savePathIndex", -1); } }); }
    }
    function startRecording(mode) { root.pendingStart = true; root.pendingMisses = 0; Quickshell.execDetached(["bash", root.scriptPath, mode, root.codecs[root.codecIndex], root.getEffectiveFps(), root.qualities[root.qualityIndex], root.recordAudio ? "1" : "0", root.formats[root.formatIndex], root.getEffectiveRes(), root.getEffectivePath()]); if (mode === "record-area") ToastService.showInfo(root.t.toastArea); }
    function fpsLabel() { return (framerateIndex === -1) ? (customFps + " fps") : (framerates[framerateIndex] + " fps"); }
    function resLabel() { if (resolutionIndex === -1) return customRes; return isZh ? resolutionLabels_zh[resolutionIndex] : resolutionLabels_en[resolutionIndex]; }
    function pathLabel() { if (savePathIndex === -1) { var p = customPath; if (p.startsWith(homeDir)) p = "~" + p.slice(homeDir.length); return p; } return savePathLabels[savePathIndex]; }
    function fullStatusLabel() { if (savePathIndex === -1) { var p = customPath; if (p.startsWith(homeDir)) p = "~" + p.slice(homeDir.length); return p; } return homeDir + "/" + savePathDirs[savePathIndex]; }

    horizontalBarPill: Component { Item { implicitWidth: root.iconSize; implicitHeight: root.iconSize
        DIcon { anchors.centerIn: parent; name: "screen_record"; size: root.iconSize; color: root.recordingActive ? Theme.error : Theme.widgetIconColor }
        Rectangle { width: 6; height: 6; radius: 3; color: Theme.error; anchors.right: parent.right; anchors.top: parent.top; anchors.rightMargin: -1; anchors.topMargin: -1; visible: root.recordingActive }
    }}
    verticalBarPill: Component { DIcon { name: "screen_record"; size: root.iconSize; color: root.recordingActive ? Theme.error : Theme.widgetIconColor; anchors.horizontalCenter: parent.horizontalCenter } }

    popoutContent: Component { Item { id: popoutRoot; implicitHeight: popoutColumn.implicitHeight; property var closePopout: null; property var parentPopout: null
        PopoutComponent { id: popoutColumn; width: parent.width; headerText: root.showSettings ? root.t.settings : root.t.title

        Item { width: parent.width; implicitHeight: (root.showSettings ? settingsCol : mainCol).implicitHeight + Theme.spacingXS

        Column { id: mainCol; width: parent.width; spacing: 1; visible: !root.showSettings
            StyledRect { width: parent.width; height: Theme.buttonHeightXS; radius: Theme.cornerRadius; color: mSet.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Row { anchors.fill: parent; anchors.leftMargin: Theme.spacingXS; spacing: Theme.spacingXS
                    DIcon { anchors.verticalCenter: parent.verticalCenter; name: "settings"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.settings; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText } }
                MouseArea { id: mSet; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.showSettings = true }
            }
            StyledRect { width: parent.width; height: Theme.buttonHeightXS; radius: Theme.cornerRadius; color: mArea.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Row { anchors.fill: parent; anchors.leftMargin: Theme.spacingXS; spacing: Theme.spacingXS
                    DIcon { anchors.verticalCenter: parent.verticalCenter; name: "crop_free"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.area; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText } }
                MouseArea { id: mArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { popoutRoot.closePopout(); root.startRecording("record-area"); } }
            }
            StyledRect { width: parent.width; height: Theme.buttonHeightXS; radius: Theme.cornerRadius; color: mScr.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Row { anchors.fill: parent; anchors.leftMargin: Theme.spacingXS; spacing: Theme.spacingXS
                    DIcon { anchors.verticalCenter: parent.verticalCenter; name: "desktop_windows"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.screen; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText } }
                MouseArea { id: mScr; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { popoutRoot.closePopout(); root.startRecording("record-screen"); } }
            }
            StyledRect { width: parent.width; height: root.recordingActive ? Theme.buttonHeightXS : 0; visible: root.recordingActive; radius: Theme.cornerRadius; color: mStop.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Row { anchors.fill: parent; anchors.leftMargin: Theme.spacingXS; spacing: Theme.spacingXS
                    DIcon { anchors.verticalCenter: parent.verticalCenter; name: "stop"; size: Theme.iconSizeSmall; color: Theme.error }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.stop; font.pixelSize: Theme.fontSizeSmall; color: Theme.error; font.weight: Font.Bold } }
                MouseArea { id: mStop; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { popoutRoot.closePopout(); root.stopRecording(); } }
            }
        }

        Column { id: settingsCol; width: parent.width; spacing: 4; visible: root.showSettings
            // ── Back ──
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sBack.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "arrow_back"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.back; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText }
                    }
                }
                MouseArea { id: sBack; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.showSettings = false }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Language ──
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sLang.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "language"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.language; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText }
                    }
                    StyledText { text: root.isZh ? root.t.zh : root.t.en; font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight }
                }
                MouseArea { id: sLang; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.langIndex = (root.langIndex + 1) % 2; root.save("langIndex", root.langIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Codec ── (no edit button, click anywhere to cycle)
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sCodec.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "movie"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.codec + " (" + root.codecs[root.codecIndex] + ")"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText; maximumLineCount: 1; elide: Text.ElideRight }
                    }
                    StyledText { text: root.isZh ? root.codecDesc_zh[root.codecIndex] : root.codecDesc_en[root.codecIndex]; font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight }
                }
                MouseArea { id: sCodec; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.codecIndex = (root.codecIndex + 1) % root.codecs.length; root.save("codecIndex", root.codecIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Quality ── (no edit button, click anywhere to cycle)
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sQual.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "auto_awesome"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.quality + " (" + root.qualities[root.qualityIndex].charAt(0).toUpperCase() + root.qualities[root.qualityIndex].slice(1) + ")"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText; maximumLineCount: 1; elide: Text.ElideRight }
                    }
                    StyledText { text: root.isZh ? root.qualityDesc_zh[root.qualityIndex] : root.qualityDesc_en[root.qualityIndex]; font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight }
                }
                MouseArea { id: sQual; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.qualityIndex = (root.qualityIndex + 1) % root.qualities.length; root.save("qualityIndex", root.qualityIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Format ── (click anywhere to cycle)
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sFmt.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "video_file"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.format; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText }
                    }
                    StyledText { text: "." + root.formats[root.formatIndex]; font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight }
                }
                MouseArea { id: sFmt; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.formatIndex = (root.formatIndex + 1) % root.formats.length; root.save("formatIndex", root.formatIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Framerate ── (click anywhere to cycle, edit button on Row 2)
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sFps.containsMouse ? Theme.surfaceContainerHighest : "transparent"; clip: true
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: editFps.left; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "videocam"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.framerate; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText }
                    }
                    StyledText { text: root.fpsLabel(); font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight }
                }
                Item { id: editFps; width: 24; height: 24; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; z: 2
                    Rectangle { anchors.fill: parent; radius: Theme.cornerRadiusXS; color: editFpsMa.pressed ? Theme.surfacePressed : (editFpsMa.containsMouse ? Theme.surfaceContainerHighest : "transparent") }
                    DIcon { anchors.centerIn: parent; name: "edit"; size: Theme.iconSizeSmall - 2; color: (root.framerateIndex === -1) ? Theme.primary : Theme.surfaceVariantText }
                    MouseArea { id: editFpsMa; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openZenityFps() }
                }
                MouseArea { id: sFps; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: 1; onClicked: { root.framerateIndex = (root.framerateIndex + 1) % root.framerates.length; root.save("framerateIndex", root.framerateIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Resolution ── (click anywhere to cycle, edit button on Row 2)
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sRes.containsMouse ? Theme.surfaceContainerHighest : "transparent"; clip: true
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: editRes.left; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "aspect_ratio"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.resolution; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText }
                    }
                    StyledText { text: root.resLabel(); font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight }
                }
                Item { id: editRes; width: 24; height: 24; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; z: 2
                    Rectangle { anchors.fill: parent; radius: Theme.cornerRadiusXS; color: editResMa.pressed ? Theme.surfacePressed : (editResMa.containsMouse ? Theme.surfaceContainerHighest : "transparent") }
                    DIcon { anchors.centerIn: parent; name: "edit"; size: Theme.iconSizeSmall - 2; color: (root.resolutionIndex === -1) ? Theme.primary : Theme.surfaceVariantText }
                    MouseArea { id: editResMa; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openZenityRes() }
                }
                MouseArea { id: sRes; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: 1; onClicked: { root.resolutionIndex = (root.resolutionIndex + 1) % root.resolutions.length; root.save("resolutionIndex", root.resolutionIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Save Path ── (click anywhere to cycle, edit button on Row 2, tooltip on hover)
            StyledRect { width: parent.width; implicitHeight: Theme.buttonHeightS; radius: Theme.cornerRadiusS; color: sPath.containsMouse ? Theme.surfaceContainerHighest : "transparent"; clip: true
                Column { anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: editPath.left; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Row { spacing: Theme.spacingXS
                        DIcon { anchors.verticalCenter: parent.verticalCenter; name: "folder"; size: Theme.iconSizeSmall; color: Theme.surfaceText }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.savePath; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText }
                    }
                    StyledText { id: pathValueText; text: root.pathLabel(); font.pixelSize: Theme.fontSizeSmall; color: Theme.primary; font.weight: Font.Bold; maximumLineCount: 1; elide: Text.ElideRight
                        MouseArea { id: pathHoverMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                    }
                }
                Item { id: editPath; width: 24; height: 24; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter; z: 2
                    Rectangle { anchors.fill: parent; radius: Theme.cornerRadiusXS; color: editPathMa.pressed ? Theme.surfacePressed : (editPathMa.containsMouse ? Theme.surfaceContainerHighest : "transparent") }
                    DIcon { anchors.centerIn: parent; name: "edit"; size: Theme.iconSizeSmall - 2; color: (root.savePathIndex === -1) ? Theme.primary : Theme.surfaceVariantText }
                    MouseArea { id: editPathMa; anchors.fill: parent; anchors.margins: -2; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openZenityPath() }
                }
                MouseArea { id: sPath; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; z: 1; onClicked: { root.savePathIndex = (root.savePathIndex + 1) % root.savePathDirs.length; root.save("savePathIndex", root.savePathIndex); } }
            }
            Rectangle { width: parent.width; height: 1; anchors.left: parent.left; anchors.leftMargin: Theme.spacingXS; anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; color: Theme.outlineVariant; opacity: 0.25 }
            // ── Record Audio ── (single row: icon + label + switch)
            StyledRect { width: parent.width; height: Theme.buttonHeightXS; radius: Theme.cornerRadiusS; color: sAudio.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                Row { anchors.fill: parent; anchors.leftMargin: Theme.spacingXS; anchors.rightMargin: Theme.iconSizeSmall * 2 + Theme.spacingM; spacing: Theme.spacingXS
                    DIcon { anchors.verticalCenter: parent.verticalCenter; name: root.recordAudio ? "mic" : "mic_off"; size: Theme.iconSizeSmall; color: root.recordAudio ? Theme.primary : Theme.surfaceText }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; text: root.t.recordAudio; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceText } }
                MouseArea { id: sAudio; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.recordAudio = !root.recordAudio; root.save("recordAudio", root.recordAudio); } }
                DToggle { anchors.right: parent.right; anchors.rightMargin: Theme.spacingXS; anchors.verticalCenter: parent.verticalCenter
                    checked: root.recordAudio
                    onToggled: function(checked) { root.recordAudio = checked; root.save("recordAudio", checked); }
                }
            }
        }
        }
        }

        // Full custom path on hover; DTooltipHost positions itself against the window.
        DTooltipHost {
            target: pathValueText
            hoverArea: pathHoverMa
            side: "top"
            text: pathHoverMa.containsMouse && root.savePathIndex === -1 ? root.fullStatusLabel() : ""
        }
    }}
    popoutWidth: 260
    popoutHeight: 400
}
