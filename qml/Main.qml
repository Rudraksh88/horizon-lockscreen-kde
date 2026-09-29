// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic
import QtQuick.Layouts

ApplicationWindow {
    id: root
    property url wallpaperUrl
    property real initialProgress: 0
    property bool captureMode: false
    property bool exerciseMode: false
    property bool backgroundOnly: false
    property bool arcEnabled: true
    property bool reducedMotion: false
    property bool lockedTarget: initialProgress >= 0.5
    property real progress: initialProgress
    property int lockDuration: 950
    property int unlockDuration: 750
    property real blurAmount: 0.8
    property real desktopScale: 0.94

    width: captureMode ? 1280 : 1400
    height: captureMode ? 800 : 860
    minimumWidth: captureMode ? 640 : 1024
    minimumHeight: 600
    visible: true
    title: "Horizon Lock — Motion Preview"
    color: "#0b111b"
    font.family: "Inter"
    palette { window: "#111a27"; windowText: "#dce3ee"; base: "#172335"; text: "#dce3ee"; button: "#203249"; buttonText: "#dce3ee"; highlight: "#91b3d5"; highlightedText: "#0d1724"; mid: "#3b4d63"; dark: "#0b111b" }

    function transition(locked: bool): void {
        motion.stop();
        lockedTarget = locked;
        if (reducedMotion) {
            progress = locked ? 1 : 0;
            return;
        }
        motion.from = progress;
        motion.to = locked ? 1 : 0;
        motion.duration = Math.max(1, (locked ? lockDuration : unlockDuration) * Math.abs(motion.to - progress));
        motion.start();
    }
    function verify(condition: bool, message: string): bool {
        if (!condition) {
            console.error(message);
            Qt.exit(1);
        }
        return condition;
    }
    NumberAnimation {
        id: motion
        target: root; property: "progress"
        easing.type: Easing.InOutCubic
    }
    Shortcut { sequence: "Space"; onActivated: root.transition(!root.lockedTarget) }
    Shortcut { sequence: "Escape"; onActivated: root.showNormal() }
    Shortcut { sequence: "F11"; onActivated: root.visibility === Window.FullScreen ? root.showNormal() : root.showFullScreen() }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 0
            RowLayout {
                visible: !root.captureMode
                Layout.fillWidth: true
                Layout.margins: 26
                ColumnLayout {
                    spacing: 5
                    Label { text: "HORIZON"; font { pixelSize: 12; letterSpacing: 4; weight: Font.Medium } color: "#d3deee" }
                    Label { text: "The desktop, falling quiet."; font.pixelSize: 12; color: "#71849c" }
                }
                Item { Layout.fillWidth: true }
                Label { text: "MOTION STUDY  /  01"; color: "#53677f"; font { pixelSize: 10; letterSpacing: 1.5 } }
            }
            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.leftMargin: root.captureMode ? 0 : 26
                Layout.rightMargin: root.captureMode ? 0 : 26
                LockScene {
                    id: scene
                    anchors.centerIn: parent
                    width: root.captureMode ? parent.width : Math.min(parent.width, parent.height * 1.6)
                    height: root.captureMode ? parent.height : width / 1.6
                    progress: root.progress
                    blurAmount: root.reducedMotion ? 0 : root.blurAmount
                    desktopScale: root.desktopScale
                    arcEnabled: root.arcEnabled
                    wallpaperUrl: root.wallpaperUrl
                    fixedTime: root.captureMode || root.exerciseMode
                    showForeground: !root.backgroundOnly
                }
                Rectangle {
                    anchors.fill: scene
                    color: "transparent"; border.color: "#273447"
                    visible: !root.captureMode
                }
            }
            RowLayout {
                visible: !root.captureMode
                Layout.fillWidth: true; Layout.margins: 26
                Label {
                    text: motion.running ? (root.lockedTarget ? "Settling into stillness…" : "Returning to your desktop…") : (root.progress === 1 ? "Lockscreen composition" : root.progress === 0 ? "Desktop composition" : "Paused transition")
                    font.pixelSize: 12; color: "#91a0b5"
                }
                Item { Layout.fillWidth: true }
                Label { text: "Space  replay     /     F11  fullscreen"; font.pixelSize: 11; color: "#566d88" }
            }
        }
        Rectangle { visible: !root.captureMode; Layout.fillHeight: true; implicitWidth: 1; color: "#202c3d" }
        ScrollView {
            visible: !root.captureMode
            Layout.preferredWidth: 282; Layout.fillHeight: true
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                width: parent.width
                spacing: 22
                Item { implicitHeight: 4 }
                Label { Layout.leftMargin: 24; text: "Transition studio"; font { pixelSize: 17; weight: Font.Medium } color: "#e1e7f0" }
                Label {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    text: "Visual preview only.\nYour session stays unlocked."
                    wrapMode: Text.WordWrap; font.pixelSize: 12; color: "#8192a9"; lineHeight: 1.4
                }
                RowLayout {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    Button { text: "Lock preview"; Layout.fillWidth: true; onClicked: root.transition(true) }
                    Button { text: "Unlock"; Layout.fillWidth: true; onClicked: root.transition(false) }
                }
                TuningSlider {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    label: "Position"; value: root.progress; from: 0; to: 1
                    displayValue: Math.round(root.progress * 100) + "%"
                    onMoved: value => { motion.stop(); root.progress = value; root.lockedTarget = value >= 0.5; }
                }
                Rectangle { Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true; implicitHeight: 1; color: "#253144" }
                TuningSlider {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    label: "Blur strength"; from: 0; to: 1; value: root.blurAmount
                    displayValue: Math.round(root.blurAmount * 48) + " px"
                    onMoved: value => root.blurAmount = value
                }
                TuningSlider {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    label: "Desktop scale"; from: 0.88; to: 1; value: root.desktopScale
                    displayValue: Math.round(root.desktopScale * 100) + "%"
                    onMoved: value => root.desktopScale = value
                }
                TuningSlider {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    label: "Lock duration"; from: 300; to: 1800; stepSize: 50; value: root.lockDuration
                    displayValue: root.lockDuration + " ms"
                    onMoved: value => root.lockDuration = value
                }
                TuningSlider {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true
                    label: "Unlock duration"; from: 250; to: 1500; stepSize: 50; value: root.unlockDuration
                    displayValue: root.unlockDuration + " ms"
                    onMoved: value => root.unlockDuration = value
                }
                ColumnLayout {
                    Layout.leftMargin: 18; Layout.rightMargin: 18
                    CheckBox { text: "Horizon wipe"; checked: root.arcEnabled; onToggled: root.arcEnabled = checked }
                    CheckBox { text: "Reduced motion"; checked: root.reducedMotion; onToggled: { motion.stop(); root.reducedMotion = checked; root.progress = root.lockedTarget ? 1 : 0; } }
                }
                Item { Layout.fillHeight: true; implicitHeight: 8 }
                Label {
                    Layout.leftMargin: 24; Layout.rightMargin: 24; Layout.fillWidth: true; Layout.bottomMargin: 24
                    text: "Blur → recede → horizon\nThe same motion, reversed on return."
                    color: "#536980"; font.pixelSize: 11; lineHeight: 1.5
                }
            }
        }
    }

    // Automated runtime exercise uses the same public transition function as the UI.
    Timer {
        property int phase: 0
        interval: 1100; repeat: true; running: root.exerciseMode
        onTriggered: {
            switch (phase++) {
            case 0: root.transition(true); break;
            case 1:
                if (!root.verify(root.progress === 1, "Lock endpoint not reached")) return;
                root.transition(false); break;
            case 2:
                if (!root.verify(root.progress === 0, "Unlock endpoint not reached")) return;
                root.transition(true); reversal.start(); break;
            case 3:
                if (!root.verify(root.progress === 0, "Mid-flight reversal failed")) return;
                root.reducedMotion = true;
                root.transition(true);
                if (!root.verify(root.progress === 1 && !motion.running, "Reduced motion failed")) return;
                console.info("PASS: lock, unlock, mid-flight reversal, reduced motion");
                Qt.quit(); break;
            }
        }
    }
    Timer { id: reversal; interval: 180; onTriggered: root.transition(false) }
}
