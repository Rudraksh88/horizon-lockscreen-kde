// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtQuick.Controls

Item {
    id: root
    required property var authentication
    property string userName: ""
    property bool capsLocked: false
    property int failureDelay: 1800
    property string message: ""
    property bool submitting: false
    property bool confirmUnlock: false
    property bool secretPrompt: true
    property real foregroundOpacity: 0
    property date now: new Date()
    readonly property bool exiting: exitAnimation.running
    readonly property alias passwordField: password
    signal unlockReady()

    function clearSecret(): void { PasswordSync.password = ""; }
    function focusPassword(): void { password.forceActiveFocus(); }
    function beginExit(): void {
        // KDE's C++ greeter independently checks this before honoring Qt.quit().
        if (!authentication.unlocked || exitAnimation.running) return;
        clearSecret();
        submitting = true;
        exitAnimation.start();
    }
    function submit(): void {
        if (submitting || cooldown.running || exiting) return;
        if (confirmUnlock) { beginExit(); return; }
        submitting = true;
        message = "";
        const response = password.text;
        clearSecret();
        authentication.respond(response);
    }

    Rectangle { anchors.fill: parent; color: "#080d16" }
    ShaderEffect {
        anchors.fill: parent
        visible: GraphicsInfo.api !== GraphicsInfo.Software
        property vector2d viewportSize: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("horizon.frag.qsb")
    }

    Item {
        id: foreground
        anchors.fill: parent
        opacity: root.foregroundOpacity
        // Lift the prompt above the compositor's on-screen keyboard when shown.
        transform: Translate { y: InputMethod.visible ? -Math.max(0, root.height * 0.70 - InputMethod.keyboardRectangle.y) : 0 }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.235
            spacing: 6
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatTime(root.now, "hh:mm")
                color: "#eef2f7"; renderType: Text.NativeRendering
                font { family: "Inter Display"; styleName: "Light"; pixelSize: Math.min(root.height * 0.145, 112); weight: Font.Light; letterSpacing: -4 }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDate(root.now, "dddd, MMMM d")
                color: "#97a6ba"; font.pixelSize: Math.max(12, root.height * 0.021)
            }
        }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.58
            width: Math.min(360, root.width - 40)
            spacing: 14
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.userName || qsTr("Welcome back")
                color: "#c6d0df"; font.pixelSize: 14
                textFormat: Text.PlainText
            }
            Rectangle {
                width: 270; height: 44; radius: 22
                anchors.horizontalCenter: parent.horizontalCenter
                color: "#141e2d"; border.color: password.activeFocus ? "#6789b0" : "#33445a"
                TextField {
                    id: password
                    objectName: "passwordField"
                    anchors { left: parent.left; right: submitButton.left; top: parent.top; bottom: parent.bottom; leftMargin: 8 }
                    enabled: !root.submitting && !cooldown.running && !root.confirmUnlock
                    text: PasswordSync.password
                    placeholderText: root.confirmUnlock ? qsTr("Ready to unlock") : root.secretPrompt ? qsTr("Password") : root.authentication.prompt
                    echoMode: root.secretPrompt ? TextInput.Password : TextInput.Normal
                    inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | (root.secretPrompt ? Qt.ImhHiddenText : 0)
                    color: "#e5edf7"; placeholderTextColor: "#8493a8"
                    background: Item {}
                    font.pixelSize: 12
                    selectByMouse: true
                    Accessible.name: root.secretPrompt ? qsTr("Password") : qsTr("Authentication response")
                    onAccepted: root.submit()
                    onTextEdited: PasswordSync.password = text
                    Keys.onEscapePressed: root.clearSecret()
                }
                Button {
                    id: submitButton
                    objectName: "submitButton"
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    width: 32; height: 32
                    text: root.submitting ? "…" : "→"
                    enabled: !root.submitting && !cooldown.running
                    Accessible.name: qsTr("Unlock")
                    background: Rectangle { radius: 16; color: submitButton.activeFocus ? "#537297" : "#25354b" }
                    contentItem: Text { text: submitButton.text; color: "#c2d2e7"; font.pixelSize: 18; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    onClicked: root.submit()
                }
            }
            Text {
                width: parent.width
                text: [root.capsLocked ? qsTr("Caps Lock is on") : "", root.message].filter(value => value.length > 0).join("\n")
                color: "#b9c6d8"; font.pixelSize: 12
                wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; textFormat: Text.PlainText
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
        Text {
            anchors { bottom: parent.bottom; bottomMargin: 66; horizontalCenter: parent.horizontalCenter }
            text: qsTr("A MOMENT OF STILLNESS"); color: "#52627a"
            font { pixelSize: 9; letterSpacing: 3 }
        }
    }
    Connections {
        target: root.authentication
        function onPromptForSecretChanged(): void { root.secretPrompt = true; root.submitting = false; root.focusPassword(); }
        function onPromptChanged(): void { root.secretPrompt = false; root.submitting = false; root.focusPassword(); }
        function onInfoMessageChanged(): void { root.message = root.authentication.infoMessage; }
        function onErrorMessageChanged(): void { root.message = root.authentication.errorMessage; }
        function onFailed(kind): void {
            if (kind !== 0) return;
            root.submitting = false;
            root.clearSecret();
            root.message = qsTr("Unlocking failed. Try again.");
            cooldown.restart();
        }
        function onNoninteractiveError(kind, backend): void { root.message = backend.errorMessage; }
        function onSucceeded(): void {
            if (!root.authentication.unlocked) return;
            root.clearSecret();
            if (root.authentication.hadPrompt) root.beginExit();
            else { root.submitting = false; root.confirmUnlock = true; submitButton.forceActiveFocus(); }
        }
    }
    Timer { interval: 1000; repeat: true; running: true; onTriggered: root.now = new Date() }
    Timer {
        id: cooldown
        interval: root.failureDelay
        onTriggered: { root.authentication.startAuthenticating(); root.focusPassword(); }
    }
    NumberAnimation { id: enterAnimation; target: root; property: "foregroundOpacity"; from: 0; to: 1; duration: 700; easing.type: Easing.OutCubic }
    SequentialAnimation {
        id: exitAnimation
        NumberAnimation { target: root; property: "foregroundOpacity"; to: 0; duration: 180; easing.type: Easing.InCubic }
        ScriptAction { script: root.unlockReady() }
    }
    Component.onCompleted: {
        root.clearSecret();
        root.authentication.startAuthenticating();
        root.focusPassword();
        enterAnimation.start();
    }
    Component.onDestruction: root.clearSecret()
}
