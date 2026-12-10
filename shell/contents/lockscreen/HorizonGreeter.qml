// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import QtQuick.Controls
import QtQuick.Effects

Item {
    id: root
    required property var authentication
    property string userName: ""
    property string userImage: ""
    // KDE's lock screen wallpaper, which the greeter shows behind this item,
    // and a copy of its image while it loads.
    property Item wallpaper: null
    property Item wallpaperCover: null
    property bool capsLocked: false
    property int failureDelay: 1800
    // How long a submitted response may go unanswered before the field returns.
    property int responseTimeout: 5000
    property string message: ""
    property bool submitting: false
    // Whether PAM has asked a question that the next response answers.
    property bool promptOpen: false
    property bool confirmUnlock: false
    property bool secretPrompt: true
    property real foregroundOpacity: 0
    // The screen turning off (LockScreen.qml): how much of the shade and of
    // the foreground is left, and the foreground's scale about the centre.
    property real backdropFade: 1
    property real foregroundFade: 1
    property real foregroundScale: 1
    // How far below its place the foreground is. It rises in, and rises on out.
    property real foregroundShift: 16
    // Whether the greeter's first frame is on screen. The entrance starts then
    // at the earliest.
    property bool shown: true
    // The wallpaper's parallax drift, in screen heights: a cubic ease-out from
    // 0.04 over the first 1.4 s of the lock. KWin's Horizon effect draws the
    // same curve behind its wipe and records when the lock started, so the
    // greeter carries it on in step (s_driftStart, s_driftSettle). Without that
    // record, it settles from when the greeter appears.
    property real wallpaperDrift: 0.04
    property real driftOrigin: 0
    property date now: new Date()
    readonly property bool exiting: exitAnimation.running
    readonly property alias passwordField: password
    // What glass refracts: the wallpaper covering the whole window, blurred and not.
    readonly property alias backdrop: backdrop
    readonly property alias clearBackdrop: backdropSource
    readonly property bool glass: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property string displayFont: Qt.fontFamilies().includes("SF Pro Display") ? "SF Pro Display" : "Inter Display"
    readonly property string textFont: Qt.fontFamilies().includes("SF Pro Text") ? "SF Pro Text" : "Inter"
    // The Stacks grid's type, which its search field uses.
    readonly property string fieldFont: Qt.fontFamilies().includes("Inter Variable") ? "Inter Variable" : textFont
    // Everyone who could sign in here, as objects with `name`, `realName`,
    // `icon`, and `current` set for the locked user. With more than one, the
    // macOS login window's list of them is a step back from the field.
    property var users: []
    readonly property bool multiUser: users.length > 1
    property bool listing: false
    signal unlockReady()
    // Another user was picked from the list.
    signal userChosen(var user)

    function driftAt(time: real): real {
        const rest = 1 - Math.min(1, Math.max(0, (time - driftOrigin) / 1400));
        return 0.04 * rest * rest * rest;
    }
    // The foreground rises in 0.4 s into the lock, under the compositor's
    // overlay, which then fades over to it while the wallpaper still settles.
    function beginEntrance(): void {
        if (driftOrigin === 0) driftOrigin = Date.now();
        if (enterAnimation.running || entranceDelay.running || foregroundOpacity > 0) return;
        const wait = driftOrigin + 400 - Date.now();
        if (wait > 0) {
            entranceDelay.interval = wait;
            entranceDelay.start();
        } else {
            enterAnimation.start();
        }
    }
    function clearSecret(): void { PasswordSync.password = ""; }
    function focusPassword(): void { if (!listing) password.forceActiveFocus(); }
    function showUsers(): void {
        if (!multiUser || exiting) return;
        clearSecret();
        listing = true;
        userGrid.focusFirst();
    }
    function chooseUser(user: var): void {
        if (user.current) {
            listing = false;
            password.forceActiveFocus();
        } else {
            userChosen(user);
        }
    }
    function beginExit(): void {
        // KDE's C++ greeter independently checks this before honoring Qt.quit().
        if (!authentication.unlocked || exitAnimation.running) return;
        clearSecret();
        submitting = true;
        exitAnimation.start();
    }
    // KScreenLocker ignores this while a conversation is open and during the
    // grace period after an idle lock, which ends without restarting it. PAM
    // refuses a new conversation during its failure delay, which the cooldown
    // waits out.
    function startAuthentication(): void {
        if (cooldown.running || exiting || confirmUnlock || authentication.unlocked) return;
        authentication.startAuthenticating();
    }
    function sendResponse(response: string): void {
        promptOpen = false;
        held.clear();
        authentication.respond(response);
        watchdog.restart();
    }
    function submit(): void {
        if (submitting || cooldown.running || exiting) return;
        if (confirmUnlock) { beginExit(); return; }
        submitting = true;
        message = "";
        const response = password.text;
        clearSecret();
        if (promptOpen) { sendResponse(response); return; }
        // Nothing would receive it: hold it for the prompt of a new conversation.
        held.response = response;
        held.active = true;
        watchdog.restart();
        startAuthentication();
    }

    // Without a wallpaper, the greeter draws its own horizon.
    Rectangle { anchors.fill: parent; color: "#080d16"; visible: !root.wallpaper; opacity: root.backdropFade }
    ShaderEffect {
        id: horizon
        anchors.fill: parent
        visible: !root.wallpaper && root.glass
        property vector2d viewportSize: Qt.vector2d(width, height)
        opacity: root.backdropFade
        fragmentShader: Qt.resolvedUrl("horizon.frag.qsb")
    }
    ShaderEffectSource {
        id: backdropSource
        width: root.width
        height: root.height
        visible: false
        sourceItem: root.glass ? (root.wallpaperCover ?? root.wallpaper ?? horizon) : null
        hideSource: false
        // Glass blurs or bends it, so half resolution is plenty.
        textureSize: Qt.size(Math.ceil(root.width / 2), Math.ceil(root.height / 2))
    }
    Backdrop {
        id: backdrop
        shift: root.wallpaperDrift
        width: root.width
        height: root.height
        visible: false
        layer.enabled: root.glass
        source: backdropSource
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: 0.5
        saturation: 0.25
    }

    // Only enough shade to keep text legible on bright wallpapers. It fades
    // with the foreground but stays put while the foreground rises: sliding,
    // its top and bottom edges would show.
    Rectangle {
        anchors.fill: parent
        opacity: root.foregroundOpacity * root.backdropFade
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.20) }
            GradientStop { position: 0.34; color: Qt.rgba(0, 0, 0, 0) }
            GradientStop { position: 0.62; color: Qt.rgba(0, 0, 0, 0) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.30) }
        }
    }

    Item {
        id: foreground
        anchors.fill: parent
        opacity: root.foregroundOpacity * root.foregroundFade
        scale: root.foregroundScale
        // Rise into place, and clear the compositor's on-screen keyboard when shown.
        transform: Translate {
            y: root.foregroundShift
               - (InputMethod.visible ? Math.max(0, login.y + login.height + 16 - InputMethod.keyboardRectangle.y) : 0)
        }

        // Vibrant: the wallpaper's own colors, saturated and strongly lightened.
        GlassText {
            id: date
            backdrop: backdrop
            clearBackdrop: backdropSource
            anchors.horizontalCenter: parent.horizontalCenter
            y: Math.round(root.height * 0.1)
            text: Qt.formatDate(root.now, "ddd MMM d")
            font { family: root.displayFont; pixelSize: Math.round(Math.max(16, root.height * 0.027)); weight: Font.Medium }
            refraction: 0
            blur: 1
            lift: 0.4
            rim: 0.18
            outline: 0
            shadow: 0.2
        }
        GlassClock {
            id: clock
            backdrop: backdrop
            clearBackdrop: backdropSource
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: date.bottom
            anchors.topMargin: -Math.round(root.height * 0.005)
            // text: Qt.formatTime(root.now, "hh:mm")
            text: Qt.formatTime(root.now, "hh:mm ap").replace(/[a-zA-Z]/g, "").trim()
            font { family: root.displayFont; pixelSize: Math.round(root.height * 0.123); weight: Font.Light; letterSpacing: -root.height * 0.002 }
        }

        Column {
            id: login
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Math.round(Math.max(72, root.height * 0.11)) }
            width: Math.min(320, root.width - 40)
            spacing: 12
            opacity: root.listing ? 0 : 1
            visible: opacity > 0
            enabled: !root.listing
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            // The name and the field: where the vibrant set judges the backdrop,
            // so that all of it is light or all of it dark.
            readonly property rect vibrantArea: {
                const left = Math.min(nameLabel.x, field.x);
                const right = Math.max(nameLabel.x + nameLabel.width, field.x + field.width);
                return Qt.rect(left, nameLabel.y, right - left, field.y + field.height - nameLabel.y);
            }

            Avatar {
                id: avatar
                anchors.horizontalCenter: parent.horizontalCenter
                backdrop: backdrop
                source: root.userImage
                name: root.userName
                fontFamily: root.displayFont
                settle: Qt.vector2d(0, -root.foregroundShift)
            }
            Text {
                id: nameLabel
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.userName || qsTr("Welcome back")
                color: "white"
                font { family: root.textFont; pixelSize: 15; weight: Font.DemiBold }
                textFormat: Text.PlainText
                // Vibrant, light or dark with the field's contents.
                layer.enabled: root.glass
                layer.smooth: true
                layer.effect: Vibrancy {
                    // Light or dark as where it comes to rest.
                    settle: Qt.vector2d(0, -root.foregroundShift)
                    scene: backdrop
                    lift: 0.7
                    darken: 0.46
                    probe: Qt.rect(login.vibrantArea.x - nameLabel.x, login.vibrantArea.y - nameLabel.y,
                                   login.vibrantArea.width, login.vibrantArea.height)
                }
            }
            // The password field: the Stacks grid's search field (svelte-dock
            // stacks/ui/HeaderActions.qml), its glass capsule, type and
            // trailing action.
            GlassCapsule {
                id: field
                anchors.horizontalCenter: parent.horizontalCenter
                width: 232
                height: 38
                backdrop: backdrop
                itemScale: root.foregroundScale
                // The field's contents, vibrant together, each at its own opacity,
                // and light or dark with the name.
                Item {
                    anchors.fill: parent
                    layer.enabled: root.glass
                    layer.smooth: true
                    layer.effect: Vibrancy {
                        // Light or dark as where it comes to rest.
                        settle: Qt.vector2d(0, -root.foregroundShift)
                        scene: backdrop
                        lift: 0.7
                        darken: 0.49
                        probe: Qt.rect(login.vibrantArea.x - field.x, login.vibrantArea.y - field.y,
                                       login.vibrantArea.width, login.vibrantArea.height)
                    }
                    TextField {
                        id: password
                        objectName: "passwordField"
                        anchors { left: parent.left; right: submitButton.left; top: parent.top; bottom: parent.bottom; leftMargin: 16; rightMargin: 2 }
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0
                        verticalAlignment: TextInput.AlignVCenter
                        enabled: !root.submitting && !cooldown.running && !root.confirmUnlock
                        text: PasswordSync.password
                        // Drawn beside the field, as the search field draws its own.
                        readonly property string placeholder: root.confirmUnlock ? qsTr("Ready to unlock") : root.secretPrompt ? qsTr("Enter Password") : root.authentication.prompt
                        Accessible.description: placeholder
                        echoMode: root.secretPrompt ? TextInput.Password : TextInput.Normal
                        passwordCharacter: "●"
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | (root.secretPrompt ? Qt.ImhHiddenText : 0)
                        color: Qt.rgba(1, 1, 1, 0.92)
                        // A faint band under full-strength text: vibrancy takes the
                        // selection's colour, but keeps it apart from the text.
                        selectionColor: Qt.rgba(1, 1, 1, 0.25)
                        selectedTextColor: "white"
                        background: Item {}
                        font {
                            family: root.fieldFont
                            pixelSize: root.secretPrompt && text.length > 0 ? 12 : 14
                            weight: 550
                            variableAxes: ({ "wght": 550 })
                            features: ({ "cv03": 1, "cv04": 1, "ss04": 1 })
                            letterSpacing: root.secretPrompt && text.length > 0 ? 2 : -0.1
                        }
                        renderType: Text.NativeRendering
                        selectByMouse: true
                        Accessible.name: root.secretPrompt ? qsTr("Password") : qsTr("Authentication response")
                        onAccepted: root.submit()
                        onTextEdited: PasswordSync.password = text
                        onActiveFocusChanged: if (activeFocus) root.startAuthentication()
                        Keys.onPressed: event => { root.startAuthentication(); event.accepted = false; }
                        Keys.onEscapePressed: {
                            if (text.length === 0 && root.multiUser) root.showUsers();
                            else root.clearSecret();
                        }
                    }
                    // The placeholder, as the search field draws its own.
                    Text {
                        anchors.fill: password
                        verticalAlignment: Text.AlignVCenter
                        visible: !password.length && !password.preeditText
                        text: password.placeholder
                        elide: Text.ElideRight
                        // Enough to read on the field's lighter glass, still
                        // a step under the typed text.
                        color: Qt.rgba(1, 1, 1, 0.6)
                        font { family: root.fieldFont; pixelSize: 14; weight: 550; variableAxes: ({ "wght": 550 }); features: ({ "cv03": 1, "cv04": 1, "ss04": 1 }); letterSpacing: -0.1 }
                        renderType: Text.NativeRendering
                        textFormat: Text.PlainText
                    }
                    // Unlock: appears with something to send, as the search field's
                    // clear button does with text, and turns while it is checked.
                    AbstractButton {
                        id: submitButton
                        objectName: "submitButton"
                        readonly property bool wanted: password.length > 0 || root.confirmUnlock || root.submitting || activeFocus
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: 30
                        height: parent.height
                        enabled: !root.submitting && !cooldown.running
                        focusPolicy: Qt.TabFocus
                        opacity: wanted ? 1 : 0
                        visible: wanted || opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                        Accessible.name: qsTr("Unlock")
                        background: null
                        contentItem: Item {
                            FieldGlyph {
                                anchors.centerIn: parent
                                width: 22
                                height: 22
                                visible: !root.submitting
                                scale: submitButton.pressed ? 0.88 : 1
                                color: submitButton.hovered || submitButton.activeFocus ? Qt.rgba(1, 1, 1, 0.9) : Qt.rgba(1, 1, 1, 0.7)
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            }
                            Spinner {
                                anchors.centerIn: parent
                                size: 16
                                visible: root.submitting
                                color: Qt.rgba(1, 1, 1, 0.75)
                            }
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        onClicked: root.submit()
                    }
                }
            }
            // One line under the field: what the last attempt said, for a
            // while, else Caps Lock while it is on (lineText). A new line
            // replaces the old as the animate-text skill's mask-reveal-up
            // does: the old rises out of the line's box and blurs away, and
            // the new rises in from below it as that goes, sharpening. Its
            // height is a line's whatever it says, so the field never moves.
            Item {
                id: messageLine
                width: parent.width
                height: Math.ceil(messageMetrics.height)
                // Not clipped: each line is masked to the box with its edges
                // feathered (band), so it fades through them, not cut.
                clip: !root.glass
                // The line in front, of the two taking turns.
                property int front: 0
                FontMetrics { id: messageMetrics; font.family: root.textFont; font.pixelSize: 12 }
                Accessible.role: Accessible.StaticText
                Accessible.name: root.lineText
                Repeater {
                    id: messageTexts
                    model: 2
                    Item {
                        id: line
                        required property int index
                        property string text: ""
                        // Below its place in the box, and its blur, while it
                        // comes and goes.
                        property real offsetY: 0
                        property real blurPx: 0
                        width: messageLine.width
                        height: messageLine.height
                        opacity: 0
                        visible: opacity > 0 && text.length > 0
                        transform: Translate { y: line.offsetY }
                        Text {
                            id: lineLabel
                            anchors.fill: parent
                            visible: !root.glass
                            layer.enabled: root.glass
                            text: line.text
                            color: "white"
                            opacity: root.glass ? 1 : 0.86
                            font { family: root.textFont; pixelSize: 12 }
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            textFormat: Text.PlainText
                        }
                        // The line masked to the box, held still as the line
                        // moves, its top and bottom edges feathered over 4 px
                        // past it (line-mask.frag): the line fades out through
                        // the top as it rises and in through the bottom, never
                        // cut; at rest it is untouched.
                        ShaderEffect {
                            id: maskedLabel
                            anchors.fill: parent
                            visible: false
                            readonly property Item source: lineLabel
                            readonly property vector2d itemSize: Qt.vector2d(width, height)
                            readonly property real offsetY: line.offsetY
                            readonly property real feather: 4
                            fragmentShader: Qt.resolvedUrl("line-mask.frag.qsb")
                        }
                        // Then blurred, then made vibrant: vibrancy finds the
                        // backdrop by where it draws on screen, so it goes
                        // last, not inside these effects' layers.
                        MultiEffect {
                            anchors.fill: parent
                            visible: root.glass
                            source: maskedLabel
                            autoPaddingEnabled: false
                            blurEnabled: line.blurPx > 0.05
                            blurMax: 8
                            blur: line.blurPx / 8
                            opacity: 0.86
                            // Vibrant, light or dark with the name and the
                            // field: they share its probe, judged where the
                            // line rests.
                            layer.enabled: root.glass
                            layer.smooth: true
                            layer.effect: Vibrancy {
                                settle: Qt.vector2d(0, -root.foregroundShift - line.offsetY)
                                scene: backdrop
                                lift: 0.7
                                darken: 0.46
                                probe: Qt.rect(login.vibrantArea.x - messageLine.x, login.vibrantArea.y - messageLine.y,
                                               login.vibrantArea.width, login.vibrantArea.height)
                            }
                        }
                    }
                }
            }
        }
        // Back to the list of users, beside the field.
        AbstractButton {
            id: backButton
            x: login.x + field.x - width - 10
            y: login.y + field.y + (field.height - height) / 2
            width: 30
            height: 30
            visible: root.multiUser && login.visible
            opacity: login.opacity
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Other users")
            background: GlassDisc {
                backdrop: backdrop
                light: backButton.hovered || backButton.visualFocus ? 1.1 : 0.8
            }
            contentItem: Item {
                SymbolIcon {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: -1
                    name: "chevron.left"
                    glyphHeight: 11
                    opacity: backButton.hovered || backButton.visualFocus ? 1 : 0.8
                    layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                    layer.smooth: true
                    layer.effect: Vibrancy {
                        // Light or dark as where it comes to rest.
                        settle: Qt.vector2d(0, -root.foregroundShift)
                        scene: backdrop
                        lift: 0.7
                        darken: 0.42
                    }
                }
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            onClicked: root.showUsers()
        }
        UserGrid {
            id: userGrid
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Math.round(Math.max(72, root.height * 0.11)) }
            backdrop: backdrop
            textFont: root.textFont
            users: root.users
            opacity: root.listing ? 1 : 0
            visible: opacity > 0
            enabled: root.listing
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            onChosen: user => root.chooseUser(user)
            Keys.onEscapePressed: root.chooseUser({ current: true })
        }
    }
    Connections {
        target: root.authentication
        function onPromptForSecretChanged(): void {
            root.secretPrompt = true;
            root.promptOpen = true;
            if (held.active) { root.sendResponse(held.response); return; }
            root.submitting = false;
            root.focusPassword();
        }
        function onPromptChanged(): void {
            // A held password was typed for a password prompt, not this one.
            held.clear();
            watchdog.stop();
            root.secretPrompt = false;
            root.promptOpen = true;
            root.submitting = false;
            root.focusPassword();
        }
        function onInfoMessageChanged(): void { root.message = root.authentication.infoMessage; }
        function onErrorMessageChanged(): void { root.message = root.authentication.errorMessage; }
        function onLoginFailedDelayStarted(kind, backend, microseconds): void {
            if (kind === 0) cooldown.pamDelay = Math.ceil(microseconds / 1000);
        }
        function onFailed(kind): void {
            if (kind !== 0) return;
            // Also a conversation cancelled for sleep, which is no failed attempt.
            const attempted = root.submitting;
            watchdog.stop();
            held.clear();
            root.promptOpen = false;
            // Before the field re-enables: its focus would start authentication.
            cooldown.interval = Math.max(root.failureDelay, cooldown.pamDelay + 100);
            cooldown.pamDelay = 0;
            cooldown.restart();
            root.submitting = false;
            if (!attempted) return;
            root.clearSecret();
            root.message = qsTr("Unlocking failed. Try again.");
        }
        function onNoninteractiveError(kind, backend): void { root.message = backend.errorMessage; }
        function onSucceeded(): void {
            if (!root.authentication.unlocked) return;
            watchdog.stop();
            held.clear();
            root.promptOpen = false;
            root.clearSecret();
            if (root.authentication.hadPrompt) root.beginExit();
            else { root.submitting = false; root.confirmUnlock = true; submitButton.forceActiveFocus(); }
        }
    }
    // A response typed while no conversation was open, until PAM asks for it.
    QtObject {
        id: held
        property bool active: false
        property string response: ""
        function clear(): void { active = false; response = ""; }
    }
    Timer { interval: 1000; repeat: true; running: true; onTriggered: root.now = new Date() }
    Timer {
        id: cooldown
        // PAM's own failure delay, in milliseconds; an earlier attempt fails at once.
        property int pamDelay: 0
        interval: root.failureDelay
        onTriggered: { root.authentication.startAuthenticating(); root.focusPassword(); }
    }
    // Returns the field if a submitted response gets no answer: a conversation
    // that never opens, or a response that reaches none.
    Timer {
        id: watchdog
        interval: root.responseTimeout
        onTriggered: {
            if (!held.active && root.authentication.busy) { restart(); return; }
            held.clear();
            root.submitting = false;
            root.message = qsTr("Unlocking did not respond. Try again.");
            root.startAuthentication();
            root.focusPassword();
        }
    }
    HoverHandler { onPointChanged: root.startAuthentication() }
    ParallelAnimation {
        id: enterAnimation
        NumberAnimation { target: root; property: "foregroundOpacity"; from: 0; to: 1; duration: 700; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "foregroundShift"; from: 16; to: 0; duration: 700; easing.type: Easing.OutCubic }
    }
    Timer { id: entranceDelay; onTriggered: enterAnimation.start() }
    // The line under the field: what the last attempt said, for five
    // seconds, then Caps Lock again if it is on.
    property string transientMessage: ""
    readonly property string lineText: transientMessage || (capsLocked ? qsTr("Caps Lock is on") : "")
    onMessageChanged: {
        transientMessage = message;
        if (message.length > 0) messageTimeout.restart();
        else messageTimeout.stop();
    }
    Timer {
        id: messageTimeout
        interval: 5000
        onTriggered: root.message = ""
    }
    onLineTextChanged: showLine(lineText)
    // mask-reveal-up (animate-text skill), at its site's pace: duration and
    // stagger x 0.72, travel x 0.58. Out: 374 ms to opacity 0, 13 px up,
    // 6 px blur, easing in. In: 547 ms from opacity 0, 17 px down (a line,
    // so it starts under the box's edge), 6 px blur, easing out, starting
    // 150 ms before the old has gone (its crossfade overlap).
    property Item lineOut: null
    property Item lineIn: null
    property int lineInDelay: 0
    function showLine(text: string): void {
        lineSwap.stop();
        const out = messageTexts.itemAt(messageLine.front);
        const into = messageTexts.itemAt(1 - messageLine.front);
        if (!out || !into) return;
        into.text = text;
        into.opacity = 0;
        into.offsetY = 17;
        into.blurPx = 6;
        lineOut = out;
        lineIn = into;
        // Nothing to wait for when nothing is leaving.
        lineInDelay = out.text.length > 0 && out.opacity > 0 ? 374 - 150 : 0;
        messageLine.front = 1 - messageLine.front;
        lineSwap.start();
    }
    ParallelAnimation {
        id: lineSwap
        NumberAnimation { target: root.lineOut; property: "opacity"; to: 0; duration: 374; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.64, 0, 0.78, 0, 1, 1] }
        NumberAnimation { target: root.lineOut; property: "offsetY"; to: -13; duration: 374; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.64, 0, 0.78, 0, 1, 1] }
        NumberAnimation { target: root.lineOut; property: "blurPx"; to: 6; duration: 374; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.64, 0, 0.78, 0, 1, 1] }
        SequentialAnimation {
            PauseAnimation { duration: root.lineInDelay }
            ParallelAnimation {
                NumberAnimation { target: root.lineIn; property: "opacity"; to: 1; duration: 547; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
                NumberAnimation { target: root.lineIn; property: "offsetY"; to: 0; duration: 547; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
                NumberAnimation { target: root.lineIn; property: "blurPx"; to: 0; duration: 547; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
            }
        }
    }
    FrameAnimation {
        running: root.driftOrigin > 0 && root.wallpaperDrift > 0
        onTriggered: root.wallpaperDrift = root.driftAt(Date.now())
    }
    // Read only: Settings writes back only declared properties, and this has none.
    Settings {
        id: transition
        location: StandardPaths.writableLocation(StandardPaths.RuntimeLocation) + "/horizon-lock.conf"
        category: "Transition"
    }
    SequentialAnimation {
        id: exitAnimation
        ParallelAnimation {
            NumberAnimation { target: root; property: "foregroundOpacity"; to: 0; duration: 180; easing.type: Easing.InCubic }
            // Upward, like the unlock wipe that follows.
            NumberAnimation { target: root; property: "foregroundShift"; to: -16; duration: 180; easing.type: Easing.InCubic }
        }
        ScriptAction { script: root.unlockReady() }
    }
    onShownChanged: if (shown) beginEntrance()
    Component.onCompleted: {
        // A lock that the effect started within the last few seconds.
        const started = Number(transition.value("started", 0));
        if (started > 0 && Math.abs(Date.now() - started) < 5000) {
            root.driftOrigin = started;
            root.wallpaperDrift = root.driftAt(Date.now());
        }
        root.clearSecret();
        root.startAuthentication();
        root.focusPassword();
        if (shown) beginEntrance();
    }
    Component.onDestruction: { root.clearSecret(); held.clear(); }
}
