// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// A macOS-style modal alert inside the greeter's own scene, as macdialog
// (qml/Plate.qml) draws it as a window: a translucent squircle card over a
// dimmed screen, with an icon, a headline, an optional entry field and pill
// buttons. A lock screen shows no other windows, so where macdialog's card is
// frosted by the compositor, this one is GlassCapsule over a blurred backdrop
// given to it, with the dim folded into its fill, and lit at its edge by
// MusiK's vibrant glass light (GlassEdge) where macdialog has bellrim.frag.
//
// Fill it over the whole screen and call ask(). A button or key answers with
// answered(code, value); value is what was typed, and only for the accepting
// button. With a field, the card then waits, spinning, for reject(message) or
// close(). Without one, it closes on its own.
Item {
    id: root

    // The greeter's blurred backdrop, which the card's glass shows through.
    required property Backdrop backdrop
    property string headline
    property string body
    // A 64 px icon above the headline, or null.
    property Component icon: null
    // A single-line entry field between the body and the buttons.
    property bool hasInput: false
    property bool password: true
    property string placeholder: ""
    // The buttons, primary first: { text, code, role: "primary" | "cancel" }.
    property var buttons: []
    property color accent: "#0876d6"
    readonly property color errorColor: "#ff453a"
    property real cardWidth: 340

    // Whether the dialog is up, from ask() until it has finished leaving.
    readonly property bool open: visible
    signal answered(int code, string value)
    signal closed()

    readonly property int pad: 20
    readonly property real radius: 32
    // The cubic corner handle macdialog shares with the compositor's squircle.
    readonly property real cornerRatio: 0.757
    // The screen behind, darkened: macdialog's backdrop surface, fading in
    // and out over 90 ms.
    readonly property real dim: 0.6
    property real dimLevel: root.shown ? root.dim : 0
    Behavior on dimLevel { NumberAnimation { duration: 90 } }
    // macdialog's fill, Qt.rgba(0.16, 0.16, 0.16, 0.3), as it reads over the
    // dimmed screen the compositor blurs: one fill over the undimmed backdrop.
    // It follows the dim as it fades, as a compositor's blur sees it, or the
    // card would stay dark while the screen behind it brightened.
    readonly property color fill: {
        const a = 1 - (1 - root.dimLevel) * (1 - 0.3);
        return Qt.rgba(0.16 * 0.3 / a, 0.16 * 0.3 / a, 0.16 * 0.3 / a, a);
    }
    readonly property string fontFamily: Qt.fontFamilies().includes("Inter Variable") ? "Inter Variable" : "Inter"
    readonly property real buttonFontSize: 15
    readonly property real buttonLetterSpacing: -0.2
    readonly property int buttonHeight: 34
    readonly property int buttonSpacing: 8
    readonly property int inputHeight: 36

    property bool shown: false
    property bool leaving: false
    property bool awaitingVerdict: false
    // Held back a beat, so a verdict that comes straight back does not flash it.
    property bool busy: false
    property string bodyOverride: ""
    property bool errorState: false
    // The ring follows the keyboard: shown once Tab or the arrows are used.
    property bool kbNav: false

    readonly property int cancelCode: {
        for (const button of root.buttons) if (button.role === "cancel") return button.code;
        return 1;
    }
    readonly property int primaryCode: root.buttons.length > 0 ? root.buttons[0].code : 0

    visible: false

    function ask(): void {
        exitTimer.stop();
        leaving = false;
        awaitingVerdict = false;
        bodyOverride = "";
        errorState = false;
        kbNav = false;
        inputField.clear();
        inputBox.revealed = false;
        visible = true;
        settleTimer.restart();
    }
    // A wrong answer: shake, redden, clear, and take it again, with message in
    // place of the body if given.
    function reject(message: string): void {
        awaitingVerdict = false;
        if (message.length) bodyOverride = message;
        errorState = true;
        errorTimer.restart();
        shakeAnimation.restart();
        inputField.clear();
        inputField.forceActiveFocus();
    }
    function close(): void {
        if (leaving || !visible) return;
        awaitingVerdict = false;
        leaving = true;
        shown = false;
        exitTimer.start();
    }
    function focusDefault(): void {
        if (hasInput) { inputField.forceActiveFocus(); return; }
        for (let i = 0; i < buttonRepeater.count; ++i) {
            const item = buttonRepeater.itemAt(i);
            if (item && item.primary) { item.forceActiveFocus(); return; }
        }
    }

    // A button or a key chose this code.
    function finish(code: int): void {
        if (leaving) return;
        const accepting = hasInput && code === primaryCode;
        if (accepting && awaitingVerdict) return;
        if (accepting) {
            awaitingVerdict = true;
            root.answered(code, inputField.text);
            return;
        }
        root.answered(code, "");
        close();
    }

    // Tab and the arrows walk the field and the buttons, wrapping round.
    function navItems(): var {
        const items = [];
        if (hasInput) items.push(inputField);
        for (let i = 0; i < buttonRepeater.count; ++i) {
            const item = buttonRepeater.itemAt(i);
            if (item) items.push(item);
        }
        return items;
    }
    function navigate(delta: int): void {
        kbNav = true;
        const items = navItems();
        if (items.length === 0) return;
        let current = items.findIndex(item => item.activeFocus);
        const next = current < 0 ? (delta > 0 ? 0 : items.length - 1) : (current + delta + items.length) % items.length;
        items[next].forceActiveFocus();
    }
    // With the ring hidden, Return and Space fire the default button.
    function activationCode(): int {
        if (!kbNav) return primaryCode;
        for (let i = 0; i < buttonRepeater.count; ++i) {
            const item = buttonRepeater.itemAt(i);
            if (item && item.activeFocus) return item.modelData.code;
        }
        return primaryCode;
    }

    onAwaitingVerdictChanged: {
        if (awaitingVerdict) busyTimer.restart();
        else { busyTimer.stop(); busy = false; }
    }
    Timer { id: busyTimer; interval: 140; onTriggered: root.busy = root.awaitingVerdict }
    Timer { id: errorTimer; interval: 1600; onTriggered: root.errorState = false }
    // The card waits for its layout before its entrance.
    Timer {
        id: settleTimer
        interval: 32
        onTriggered: { root.shown = true; root.focusDefault(); }
    }
    Timer {
        id: exitTimer
        interval: 170
        onTriggered: {
            root.visible = false;
            root.leaving = false;
            inputField.clear();
            root.closed();
        }
    }

    // The screen behind, dimmed, and taking every press and hover: the dialog
    // is modal.
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: root.dimLevel
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }
    }

    // Off-screen copies of the button labels, to decide row or stack.
    Item {
        visible: false
        Repeater {
            id: measure
            model: root.buttons
            Text {
                required property var modelData
                text: modelData.text
                font.family: root.fontFamily
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": Font.DemiBold })
                font.pixelSize: root.buttonFontSize
                font.letterSpacing: root.buttonLetterSpacing
            }
        }
    }
    // Two buttons go side by side when both labels keep 16 px clear either
    // side at half width; else they stack. A row puts the default on the right.
    readonly property real rowButtonWidth: (cardWidth - pad * 2 - buttonSpacing) / 2
    readonly property bool sideBySide: {
        if (buttons.length !== 2) return false;
        let widest = 0;
        for (let i = 0; i < measure.count; ++i) {
            const label = measure.itemAt(i);
            if (label) widest = Math.max(widest, label.implicitWidth);
        }
        return widest > 0 && widest + 32 <= rowButtonWidth;
    }
    readonly property var buttonModel: {
        const list = buttons.map((b, i) => ({ text: b.text, code: b.code, primary: b.role === "primary" || i === 0 }));
        return sideBySide ? list.reverse() : list;
    }

    FocusScope {
        id: card
        width: Math.ceil(root.cardWidth)
        height: Math.ceil(content.implicitHeight + root.pad * 2)
        // Above the centre, as a mac alert sits: the eye puts a screen's
        // middle above its geometric middle.
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2 - root.height * 0.16)
        focus: true
        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1 : (root.leaving ? 0.94 : 0.9)
        Behavior on opacity {
            NumberAnimation { duration: root.leaving ? 150 : 180; easing.type: root.leaving ? Easing.InCubic : Easing.OutCubic }
        }
        // A slight overshoot past 1 on the way in, a nudge rather than a bounce.
        Behavior on scale {
            NumberAnimation {
                duration: root.leaving ? 150 : 300
                easing.type: root.leaving ? Easing.InCubic : Easing.OutBack
                easing.overshoot: 2.2
            }
        }

        Keys.onEscapePressed: root.finish(root.cancelCode)
        Keys.onReturnPressed: root.finish(root.activationCode())
        Keys.onEnterPressed: root.finish(root.activationCode())
        // A click on the card puts the ring away: the pointer has taken over.
        TapHandler { onTapped: root.kbNav = false }

        // Big, soft and dark: the card sits a long way above what it
        // interrupts. macdialog's squircle silhouette, scaled 1.1 and blurred
        // 84 px, at its fill's 30%.
        RectangularShadow {
            anchors.fill: parent
            radius: root.radius
            blur: 84
            spread: Math.round(parent.width * 0.05)
            offset: Qt.vector2d(0, 16)
            color: Qt.rgba(0, 0, 0, 0.3)
        }
        // The body: the backdrop through the card's fill. Its own light and
        // ring are off: GlassEdge draws them.
        GlassCapsule {
            anchors.fill: parent
            backdrop: root.backdrop
            radius: root.radius
            cornerRatio: root.cornerRatio
            fillColor: root.fill
            itemScale: card.scale
            rimLight: 0
            deepLight: 0
            outerOpacity: 0
        }
        // What the edge light sits on, for its hue and its frost: the body
        // again in the card's own coordinates (GlassCapsule samples by screen
        // position, so a copy of it would sample the wrong place), the
        // backdrop under the card with the fill over it.
        Item {
            id: tintBody
            width: card.width
            height: card.height
            visible: false
            ShaderEffectSource {
                anchors.fill: parent
                sourceItem: root.visible ? root.backdrop : null
                sourceRect: Qt.rect(card.x, card.y, card.width, card.height)
            }
            Rectangle { anchors.fill: parent; color: root.fill }
        }
        ShaderEffectSource {
            id: bodyTint
            sourceItem: root.visible ? tintBody : null
            textureSize: Qt.size(Math.max(1, Math.ceil(card.width / 4)), Math.max(1, Math.ceil(card.height / 4)))
            mipmap: true
            smooth: true
            visible: false
        }
        // MusiK's vibrant glass edge: the outline, the bell light and its
        // glow, tinted by the body, over a frosted strip.
        GlassEdge {
            anchors.fill: parent
            radius: root.radius
            handle: root.cornerRatio
            tintSource: bodyTint
        }

        ColumnLayout {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.pad }
            spacing: 0

            Loader {
                active: root.icon !== null
                visible: active
                sourceComponent: root.icon
                Layout.preferredWidth: 64
                Layout.preferredHeight: 64
                Layout.topMargin: 6
                Layout.leftMargin: 6
                Layout.bottomMargin: 24
            }
            MacWhiteLabel {
                Layout.fillWidth: true
                Layout.leftMargin: 5
                Layout.rightMargin: 5
                visible: root.headline.length > 0
                text: root.headline
                variant: "main"
                font.pixelSize: 15
                wrapMode: Text.WordWrap
                lineHeight: 1.1
                Layout.topMargin: root.icon ? 0 : 5
                Layout.bottomMargin: root.bodyOverride || root.body ? 5 : 20
            }
            // A rejection's message stands in for the body: the card would
            // otherwise grow a line on every failed attempt.
            MacWhiteLabel {
                Layout.fillWidth: true
                Layout.leftMargin: 5
                Layout.rightMargin: 5
                visible: (root.bodyOverride || root.body).length > 0
                text: root.bodyOverride || root.body
                variant: "sub"
                font.pixelSize: 15
                wrapMode: Text.WordWrap
                Layout.bottomMargin: 22
            }

            // The entry field: recessed, darker than the card, so it reads as
            // somewhere to put something rather than a third button.
            Rectangle {
                id: inputBox
                readonly property bool ringVisible: inputField.activeFocus && !root.busy
                readonly property bool canReveal: root.password
                property bool revealed: false
                readonly property bool showingMask: root.password && !revealed && inputField.text.length > 0
                visible: root.hasInput
                Layout.fillWidth: true
                Layout.preferredHeight: root.inputHeight
                Layout.bottomMargin: 20
                // Shaken through a transform: the layout owns x.
                transform: Translate { id: shakeShift }
                SequentialAnimation {
                    id: shakeAnimation
                    NumberAnimation { target: shakeShift; property: "x"; to:  9; duration: 50; easing.type: Easing.OutQuad }
                    NumberAnimation { target: shakeShift; property: "x"; to: -8; duration: 60; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: shakeShift; property: "x"; to:  5; duration: 55; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: shakeShift; property: "x"; to: -3; duration: 50; easing.type: Easing.InOutQuad }
                    NumberAnimation { target: shakeShift; property: "x"; to:  0; duration: 45; easing.type: Easing.OutQuad }
                }
                radius: 9
                color: Qt.rgba(0, 0, 0, 0.28)
                // Dimmed, not emptied, while it is checked.
                opacity: root.busy ? 0.45 : 1
                Behavior on opacity { NumberAnimation { duration: 140 } }
                border.width: ringVisible ? 0 : 1
                border.color: Qt.rgba(1, 1, 1, 0.09)
                antialiasing: true

                // Red on a rejected attempt, and up while the error stands.
                FocusRing {
                    ringWidth: 4
                    ringColor: root.errorState ? Qt.rgba(root.errorColor.r, root.errorColor.g, root.errorColor.b, 0.8)
                                               : Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
                    active: inputBox.ringVisible || root.errorState
                }

                TextInput {
                    id: inputField
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: inputBox.canReveal ? 38 : 12
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    activeFocusOnTab: true
                    selectByMouse: true
                    // Not disabled, which would drop focus.
                    readOnly: root.busy
                    color: "#f2ffffff"
                    selectionColor: root.accent
                    selectedTextColor: "white"
                    font.family: root.fontFamily
                    font.weight: Font.Medium
                    font.variableAxes: ({ "wght": Font.Medium })
                    // A masked run is circles, set smaller and tracked out.
                    font.pixelSize: inputBox.showingMask ? 13 : root.buttonFontSize
                    font.letterSpacing: inputBox.showingMask ? 1 : root.buttonLetterSpacing
                    echoMode: !root.password || inputBox.revealed ? TextInput.Normal : TextInput.Password
                    passwordCharacter: "●"
                    passwordMaskDelay: 0
                    // Return means "that's my answer".
                    onAccepted: root.finish(root.primaryCode)
                    onTextChanged: if (root.errorState && text.length > 0) root.errorState = false
                    HoverHandler { cursorShape: root.busy ? Qt.ArrowCursor : Qt.IBeamCursor }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Tab) { root.navigate(1); event.accepted = true; }
                        else if (event.key === Qt.Key_Backtab) { root.navigate(-1); event.accepted = true; }
                    }
                    Text {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: !inputField.text && !inputField.preeditText
                        text: root.placeholder
                        color: Qt.rgba(1, 1, 1, 0.32)
                        font.family: root.fontFamily
                        font.pixelSize: root.buttonFontSize
                        font.weight: Font.Medium
                        font.variableAxes: ({ "wght": Font.Medium })
                        font.letterSpacing: root.buttonLetterSpacing
                    }
                }

                // Holds the mask off. Pointer only, outside the tab round.
                Item {
                    visible: inputBox.canReveal
                    width: 30
                    height: 30
                    anchors { right: parent.right; rightMargin: 5; verticalCenter: parent.verticalCenter }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 19
                        height: 19
                        roundToIconSize: false
                        source: Qt.resolvedUrl(inputBox.revealed ? "glyphs/eye-closed.svg" : "glyphs/eye.svg")
                        isMask: true
                        color: "white"
                        opacity: revealHover.hovered ? 0.92 : 0.5
                        Behavior on opacity { NumberAnimation { duration: 90 } }
                    }
                    HoverHandler { id: revealHover }
                    TapHandler {
                        onTapped: {
                            inputBox.revealed = !inputBox.revealed;
                            inputField.forceActiveFocus();
                        }
                    }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: root.sideBySide ? 2 : 1
                columnSpacing: root.buttonSpacing
                rowSpacing: root.buttonSpacing

                Repeater {
                    id: buttonRepeater
                    model: root.buttonModel
                    Rectangle {
                        id: pill
                        required property var modelData
                        readonly property bool primary: modelData.primary
                        // The primary does the waiting: it spins, its label steps
                        // aside. Cancel stays live throughout.
                        readonly property bool waiting: root.busy && primary
                        activeFocusOnTab: true
                        Keys.onSpacePressed: root.finish(root.activationCode())
                        Keys.onPressed: event => {
                            switch (event.key) {
                            case Qt.Key_Tab: case Qt.Key_Down: case Qt.Key_Right:
                                root.navigate(1); event.accepted = true; break;
                            case Qt.Key_Backtab: case Qt.Key_Up: case Qt.Key_Left:
                                root.navigate(-1); event.accepted = true; break;
                            }
                        }
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: root.buttonHeight
                        z: activeFocus ? 1 : 0
                        radius: height / 2
                        color: "transparent"

                        Rectangle {
                            anchors.fill: parent
                            radius: parent.radius
                            readonly property bool hovered: buttonHover.hovered && !pill.waiting
                            color: pill.primary ? (hovered ? Qt.lighter(root.accent, 1.25) : root.accent) : "#08FFFFFF"
                            opacity: pill.primary ? 1 : (hovered ? 0.25 : 0.15)
                            Behavior on color { ColorAnimation { duration: 90 } }
                            Behavior on opacity { NumberAnimation { duration: 90 } }
                            // The secondary's faint white, lifted as macOS's.
                            layer.enabled: visible && !pill.primary
                            layer.effect: MultiEffect { brightness: 10; contrast: 6; saturation: 1.0 }
                        }
                        Text {
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 12)
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignHCenter
                            text: pill.modelData.text
                            font.family: root.fontFamily
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": Font.DemiBold })
                            font.features: ({ "cpsp": 1, "ss04": 1, "cv03": 1, "cv04": 1 })
                            font.pixelSize: root.buttonFontSize
                            font.letterSpacing: root.buttonLetterSpacing
                            opacity: pill.waiting ? 0 : 1
                            color: pill.primary ? "white" : Qt.rgba(1, 1, 1, 0.92)
                        }
                        FocusRing {
                            ringWidth: 4
                            ringColor: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
                            active: root.kbNav && pill.activeFocus
                        }
                        Spinner {
                            anchors.centerIn: parent
                            size: 17
                            running: pill.waiting
                            opacity: pill.waiting ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 140 } }
                        }
                        HoverHandler { id: buttonHover; enabled: !pill.waiting }
                        TapHandler {
                            enabled: !pill.waiting
                            onTapped: root.finish(pill.modelData.code)
                        }
                    }
                }
            }
        }
    }
}
