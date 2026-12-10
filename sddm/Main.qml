// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

// Horizon's login window for SDDM, from the lock screen's parts: the glass
// clock over the wallpaper, the macOS login window's list of users, the
// password field, and the menu bar's status items with a desktop session
// picker. SDDM supplies `sddm`, `userModel`, `sessionModel`, `keyboard` and
// `config` (theme.conf), and gives each screen its own copy of this item.
Item {
    id: root
    width: 1600
    height: 900

    // qmllint disable unqualified
    readonly property var greeter: sddm
    readonly property var users: userModel
    readonly property var sessions: sessionModel
    readonly property var keys: keyboard
    readonly property var settings: config
    // qmllint enable unqualified

    readonly property bool glass: GraphicsInfo.api !== GraphicsInfo.Software
    readonly property string displayFont: Qt.fontFamilies().includes("SF Pro Display") ? "SF Pro Display" : "Inter Display"
    readonly property string textFont: Qt.fontFamilies().includes("SF Pro Text") ? "SF Pro Text" : "Inter"
    // The Stacks grid's type, which its search field uses.
    readonly property string fieldFont: Qt.fontFamilies().includes("Inter Variable") ? "Inter Variable" : textFont
    // Where this theme is installed: its wallpaper and Kvantum configuration
    // are copies kept beside it, since SDDM cannot read the user's own.
    readonly property string themeDirectory: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")
    property date now: new Date()
    property real foregroundOpacity: 0
    property real foregroundShift: 16

    // Everyone SDDM lists, as the lock screen's user list takes them.
    property var people: []
    property int userIndex: users && users.lastIndex >= 0 ? users.lastIndex : 0
    readonly property var person: people.length > userIndex ? people[userIndex] : null
    property int sessionIndex: sessions && sessions.lastIndex >= 0 ? sessions.lastIndex : 0
    // The macOS login window starts on its list when there is a choice.
    property bool listing: false
    property bool submitting: false
    property string message: ""

    function chooseUser(user: var): void {
        userIndex = user.index;
        listing = false;
        message = "";
        password.text = "";
        password.forceActiveFocus();
    }
    function showUsers(): void {
        if (people.length < 2 || submitting) return;
        password.text = "";
        message = "";
        listing = true;
        userGrid.focusFirst();
    }
    function submit(): void {
        if (submitting || !person) return;
        submitting = true;
        message = "";
        greeter.login(person.name, password.text, sessionIndex);
    }

    Instantiator {
        id: userRows
        model: root.users
        delegate: QtObject {
            required property int index
            required property string name
            required property string realName
            required property string icon
            required property bool needsPassword
        }
        onObjectAdded: Qt.callLater(root.collectUsers)
        onObjectRemoved: Qt.callLater(root.collectUsers)
    }
    function collectUsers(): void {
        const list = [];
        for (let i = 0; i < userRows.count; ++i) {
            const row = userRows.objectAt(i);
            if (row) list.push({ index: i, name: row.name, realName: row.realName, icon: row.icon, needsPassword: row.needsPassword, current: false });
        }
        people = list;
        // The first users decide where the window starts.
        if (!ready && list.length > 0) {
            ready = true;
            listing = list.length > 1;
            if (!listing) password.forceActiveFocus();
            else userGrid.focusFirst();
        }
    }
    property bool ready: false

    Connections {
        target: root.greeter
        function onLoginFailed(): void {
            root.submitting = false;
            password.text = "";
            root.message = qsTr("Incorrect password. Try again.");
            shake.restart();
            password.forceActiveFocus();
        }
        function onLoginSucceeded(): void {
            exit.start();
        }
        function onInformationMessage(text: string): void {
            root.message = text;
        }
    }

    // The wallpaper, or the greeter's own horizon without one.
    Rectangle { anchors.fill: parent; color: "#080d16" }
    Image {
        id: wallpaper
        anchors.fill: parent
        source: {
            const image = String(root.settings ? root.settings.background || "" : "");
            return image.length === 0 ? "" : image.startsWith("/") ? "file://" + image : Qt.resolvedUrl(image);
        }
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(Screen.width * Screen.devicePixelRatio, Screen.height * Screen.devicePixelRatio)
        asynchronous: false
        visible: status === Image.Ready
    }
    ShaderEffect {
        id: horizon
        anchors.fill: parent
        visible: !wallpaper.visible && root.glass
        property vector2d viewportSize: Qt.vector2d(width, height)
        fragmentShader: Qt.resolvedUrl("horizon.frag.qsb")
    }
    ShaderEffectSource {
        id: backdropSource
        width: root.width
        height: root.height
        visible: false
        sourceItem: root.glass ? (wallpaper.visible ? wallpaper : horizon) : null
        hideSource: false
        textureSize: Qt.size(Math.ceil(root.width / 2), Math.ceil(root.height / 2))
    }
    Backdrop {
        id: backdrop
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
        opacity: root.foregroundOpacity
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
        opacity: root.foregroundOpacity
        transform: Translate { y: root.foregroundShift }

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
            transform: Translate { id: shakeOffset }
            readonly property rect vibrantArea: {
                const left = Math.min(nameLabel.x, field.x);
                const right = Math.max(nameLabel.x + nameLabel.width, field.x + field.width);
                return Qt.rect(left, nameLabel.y, right - left, field.y + field.height - nameLabel.y);
            }

            Avatar {
                anchors.horizontalCenter: parent.horizontalCenter
                backdrop: backdrop
                source: root.person ? root.person.icon : ""
                name: root.person ? root.person.realName || root.person.name : ""
                fontFamily: root.displayFont
                settle: Qt.vector2d(0, -root.foregroundShift)
            }
            Text {
                id: nameLabel
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.person ? root.person.realName || root.person.name : ""
                color: "white"
                font { family: root.textFont; pixelSize: 15; weight: Font.DemiBold }
                textFormat: Text.PlainText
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
            GlassCapsule {
                id: field
                anchors.horizontalCenter: parent.horizontalCenter
                width: 232
                height: 38
                backdrop: backdrop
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
                        anchors { left: parent.left; right: submitButton.left; top: parent.top; bottom: parent.bottom; leftMargin: 16; rightMargin: 2 }
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0
                        verticalAlignment: TextInput.AlignVCenter
                        enabled: !root.submitting
                        echoMode: TextInput.Password
                        passwordCharacter: "●"
                        inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | Qt.ImhHiddenText
                        color: Qt.rgba(1, 1, 1, 0.92)
                        selectionColor: Qt.rgba(1, 1, 1, 0.25)
                        selectedTextColor: "white"
                        background: Item {}
                        font {
                            family: root.fieldFont
                            pixelSize: text.length > 0 ? 12 : 14
                            weight: 550
                            variableAxes: ({ "wght": 550 })
                            features: ({ "cv03": 1, "cv04": 1, "ss04": 1 })
                            letterSpacing: text.length > 0 ? 2 : -0.1
                        }
                        renderType: Text.NativeRendering
                        Accessible.name: qsTr("Password")
                        onAccepted: root.submit()
                        Keys.onEscapePressed: {
                            if (text.length === 0) root.showUsers();
                            else text = "";
                        }
                    }
                    Text {
                        anchors.fill: password
                        verticalAlignment: Text.AlignVCenter
                        visible: !password.length && !password.preeditText
                        text: root.person && !root.person.needsPassword ? qsTr("Press Return to log in") : qsTr("Enter Password")
                        elide: Text.ElideRight
                        // Enough to read on the field's lighter glass, still
                        // a step under the typed text.
                        color: Qt.rgba(1, 1, 1, 0.6)
                        font { family: root.fieldFont; pixelSize: 14; weight: 550; variableAxes: ({ "wght": 550 }); features: ({ "cv03": 1, "cv04": 1, "ss04": 1 }); letterSpacing: -0.1 }
                        renderType: Text.NativeRendering
                        textFormat: Text.PlainText
                    }
                    AbstractButton {
                        id: submitButton
                        readonly property bool wanted: password.length > 0 || root.submitting || activeFocus
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        width: 30
                        height: parent.height
                        enabled: !root.submitting
                        focusPolicy: Qt.TabFocus
                        opacity: wanted ? 1 : 0
                        visible: wanted || opacity > 0
                        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
                        Accessible.name: qsTr("Log In")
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
            Text {
                width: parent.width
                // qmllint disable unqualified
                text: [root.keys && root.keys.capsLock ? qsTr("Caps Lock is on") : "", root.message].filter(value => value.length > 0).join("\n")
                // qmllint enable unqualified
                color: Qt.rgba(1, 1, 1, 0.86)
                font { family: root.textFont; pixelSize: 12 }
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                Accessible.role: Accessible.StaticText
                Accessible.name: text
            }
        }
        SequentialAnimation {
            id: shake
            NumberAnimation { target: shakeOffset; property: "x"; to: -10; duration: 50; easing.type: Easing.OutQuad }
            NumberAnimation { target: shakeOffset; property: "x"; to: 9; duration: 80; easing.type: Easing.InOutQuad }
            NumberAnimation { target: shakeOffset; property: "x"; to: -6; duration: 70; easing.type: Easing.InOutQuad }
            NumberAnimation { target: shakeOffset; property: "x"; to: 3; duration: 60; easing.type: Easing.InOutQuad }
            NumberAnimation { target: shakeOffset; property: "x"; to: 0; duration: 50; easing.type: Easing.OutQuad }
        }
        AbstractButton {
            id: backButton
            x: login.x + field.x - width - 10
            y: login.y + field.y + (field.height - height) / 2
            width: 30
            height: 30
            visible: root.people.length > 1 && login.visible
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
            users: root.people
            opacity: root.listing ? 1 : 0
            visible: opacity > 0
            enabled: root.listing
            Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            onChosen: user => root.chooseUser(user)
        }
    }

    // The menu bar's status items, top right.
    // The status items' one pill, beneath them.
    TrayPill { bar: statusBar; backdrop: backdrop }
    Row {
        id: statusBar
        anchors { top: parent.top; right: parent.right; topMargin: 4; rightMargin: 10 }
        height: 32
        spacing: 0
        opacity: root.foregroundOpacity

        SessionTray {
            anchors.verticalCenter: parent.verticalCenter
            backdrop: backdrop
            probeItem: statusBar
            sessions: root.sessions
            current: root.sessionIndex
            onSessionChosen: index => root.sessionIndex = index
            onMenuClosed: password.forceActiveFocus()
        }
        KeyboardTray {
            anchors.verticalCenter: parent.verticalCenter
            backdrop: backdrop
            probeItem: statusBar
            layouts: root.keys ? Array.from(root.keys.layouts).map(layout => ({ shortName: layout.shortName, longName: layout.longName })) : []
            current: root.keys ? root.keys.currentLayout : 0
            visible: layouts.length > 0
            onLayoutChosen: index => root.keys.currentLayout = index
            onMenuClosed: password.forceActiveFocus()
        }
        Loader {
            id: batteryTray
            anchors.verticalCenter: parent.verticalCenter
            visible: item !== null && item.available
            Component.onCompleted: setSource(Qt.resolvedUrl("BatteryTray.qml"), { backdrop: backdrop, probeItem: statusBar })
        }
        // No Wi-Fi here, unlike the lock screen. Plasma's network models crash
        // the greeter as SDDM's own user: after a logout, with a user's
        // connection already up, building them reads its wireless setting,
        // which SDDM's user is not allowed to see, and dereferences the empty
        // setting (NetworkManager::WirelessSetting::mode, libplasmanm_internal).
        // The login window then never appears.
        PowerTray {
            anchors.verticalCenter: parent.verticalCenter
            backdrop: backdrop
            probeItem: statusBar
            actions: {
                const list = [];
                if (root.greeter.canSuspend) list.push({ id: "sleep", text: qsTr("Sleep") });
                if (root.greeter.canHibernate) list.push({ id: "hibernate", text: qsTr("Hibernate") });
                if (root.greeter.canReboot) list.push({ id: "reboot", text: qsTr("Restart") });
                if (root.greeter.canPowerOff) list.push({ id: "shutdown", text: qsTr("Shut Down") });
                return list;
            }
            onTriggered: id => {
                switch (id) {
                case "sleep": root.greeter.suspend(); break;
                case "hibernate": root.greeter.hibernate(); break;
                case "reboot": root.greeter.reboot(); break;
                case "shutdown": root.greeter.powerOff(); break;
                }
            }
            onMenuClosed: password.forceActiveFocus()
        }
    }

    Timer { interval: 1000; repeat: true; running: true; onTriggered: root.now = new Date() }
    ParallelAnimation {
        id: enter
        NumberAnimation { target: root; property: "foregroundOpacity"; from: 0; to: 1; duration: 700; easing.type: Easing.OutCubic }
        NumberAnimation { target: root; property: "foregroundShift"; from: 16; to: 0; duration: 700; easing.type: Easing.OutCubic }
    }
    ParallelAnimation {
        id: exit
        NumberAnimation { target: root; property: "foregroundOpacity"; to: 0; duration: 220; easing.type: Easing.InCubic }
        NumberAnimation { target: root; property: "foregroundShift"; to: -16; duration: 220; easing.type: Easing.InCubic }
    }
    Component.onCompleted: {
        KvantumStyle.configRoot = themeDirectory + "/config";
        collectUsers();
        enter.start();
    }
}
