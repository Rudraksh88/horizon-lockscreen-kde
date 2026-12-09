// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import org.kde.plasma.private.sessions
import org.kde.plasma.workspace.keyboardlayout as Keyboards
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.kirigami as Kirigami

Item {
    id: root
    // KScreenLocker discovers these properties and signals by name.
    property bool viewVisible: false
    property bool suspendToRamSupported: false
    property bool suspendToDiskSupported: false
    // False for the grace period after an idle lock, and true once a password
    // is required. KScreenLocker ignores authentication until then.
    property bool locked: false
    signal suspendToRam()
    signal suspendToDisk()
    onLockedChanged: if (locked) greeter.startAuthentication()
    // KDE's configured lock screen wallpaper, parented behind this item.
    // qmllint disable unqualified
    readonly property Item lockWallpaper: typeof wallpaper === "undefined" ? null : wallpaper
    // qmllint enable unqualified
    // qmllint disable missing-property
    readonly property var lockWallpaperConfig: lockWallpaper ? lockWallpaper.configuration : null
    readonly property bool lockWallpaperLoaded: lockWallpaper !== null && lockWallpaper.loading === false
    // qmllint enable missing-property
    implicitWidth: 1280
    implicitHeight: 800
    Kirigami.Theme.inherit: false
    Kirigami.Theme.colorSet: Kirigami.Theme.Complementary

    LayoutMirroring.enabled: Qt.locale().textDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    // The wallpaper's parallax drift, which the greeter settles: moved down by
    // the drift and enlarged just enough to cover the screen, as KWin's Horizon
    // effect draws it.
    component WallpaperDrift: Matrix4x4 {
        readonly property real shift: greeter.wallpaperDrift
        readonly property real zoom: 1 - 2 * Math.abs(shift)
        matrix: Qt.matrix4x4(1 / zoom, 0, 0, root.width / 2 * (1 - 1 / zoom),
                             0, 1 / zoom, 0, shift * root.height / zoom + root.height / 2 * (1 - 1 / zoom),
                             0, 0, 1, 0,
                             0, 0, 0, 1)
    }
    WallpaperDrift { id: wallpaperDrift }
    Component.onCompleted: if (lockWallpaper) lockWallpaper.transform = [wallpaperDrift]

    // KDE's wallpaper item loads its image asynchronously, then fades it in
    // over about a second. Beneath it, the same image, loaded before the first
    // frame, keeps the greeter complete from the start, so the compositor's
    // lock transition hands over to it without a dark flash.
    Image {
        id: wallpaperCover
        property bool needed: true
        z: -1001
        anchors.fill: parent
        source: {
            const image = needed && root.lockWallpaperConfig ? String(root.lockWallpaperConfig.Image || "") : "";
            const path = image.startsWith("file://") ? image.slice(7) : image;
            return /^\/.*\.(jpe?g|png|webp|avif|jxl|bmp|gif|tiff?|heic|heif)$/i.test(path) ? "file://" + path : "";
        }
        asynchronous: false
        cache: false
        fillMode: root.lockWallpaperConfig && root.lockWallpaperConfig.FillMode === 0 ? Image.Stretch : Image.PreserveAspectCrop
        sourceSize: Qt.size(Screen.width * Screen.devicePixelRatio, Screen.height * Screen.devicePixelRatio)
        visible: status === Image.Ready
        transform: WallpaperDrift {}
        // Released once KDE's item has faded in its own copy.
        Timer {
            running: root.lockWallpaperLoaded
            interval: 2500
            onTriggered: wallpaperCover.needed = false
        }
    }

    SessionManagement { id: sessions }
    KeyboardIndicator.KeyState { id: caps; key: Qt.Key_CapsLock }
    Connections {
        target: sessions
        function onAboutToSuspend() { greeter.clearSecret(); }
        // The greeter cancels authentication for sleep.
        function onResumingFromSuspend() { greeter.startAuthentication(); }
    }

    HorizonGreeter {
        id: greeter
        anchors.fill: parent
        // These context properties are supplied by kscreenlocker_greet.
        // qmllint disable unqualified
        authentication: authenticator
        userName: kscreenlocker_userName
        userImage: kscreenlocker_userImage
        // qmllint enable unqualified
        wallpaper: root.lockWallpaper
        wallpaperCover: wallpaperCover.visible ? wallpaperCover : null
        shown: root.viewVisible
        capsLocked: caps.locked
        onUnlockReady: Qt.quit()
    }

    // The menu bar's status items, top right, as macOS's login window has
    // them: input source, battery, Wi-Fi and power. They fade with the
    // greeter's foreground. Battery and Wi-Fi come from Plasma's applet
    // modules through loaders, so a missing module costs only its item.
    // The status items' one pill, beneath them.
    TrayPill { bar: statusBar; backdrop: greeter.backdrop }
    Row {
        id: statusBar
        anchors { top: parent.top; right: parent.right; topMargin: 4; rightMargin: 10 }
        height: 32
        spacing: 0
        opacity: greeter.foregroundOpacity
        visible: opacity > 0
        LayoutMirroring.enabled: false

        Keyboards.KeyboardLayout { id: keyboardLayout }
        KeyboardTray {
            anchors.verticalCenter: parent.verticalCenter
            backdrop: greeter.backdrop
            probeItem: statusBar
            layouts: keyboardLayout.layoutsList.map(names => ({ shortName: names.shortName, longName: names.longName }))
            current: keyboardLayout.layout
            virtualKeyboardAvailable: Keyboards.KWinVirtualKeyboard.available
            onLayoutChosen: index => keyboardLayout.layout = index
            onVirtualKeyboardRequested: {
                greeter.focusPassword();
                Keyboards.KWinVirtualKeyboard.active = true;
                Keyboards.KWinVirtualKeyboard.forceActivate();
            }
            onMenuClosed: greeter.focusPassword()
        }
        Loader {
            id: batteryTray
            anchors.verticalCenter: parent.verticalCenter
            // The item's own condition: its effective visibility follows this.
            visible: item !== null && item.available
            Component.onCompleted: setSource(Qt.resolvedUrl("BatteryTray.qml"), { backdrop: greeter.backdrop, probeItem: statusBar })
            Connections {
                target: batteryTray.item
                ignoreUnknownSignals: true
                function onMenuClosed(): void { greeter.focusPassword(); }
            }
        }
        Loader {
            id: wifiTray
            anchors.verticalCenter: parent.verticalCenter
            // The item's own condition: its effective visibility follows this.
            visible: item !== null && item.available
            Component.onCompleted: setSource(Qt.resolvedUrl("WifiTray.qml"), { backdrop: greeter.backdrop, probeItem: statusBar })
            Connections {
                target: wifiTray.item
                ignoreUnknownSignals: true
                function onMenuClosed(): void { greeter.focusPassword(); }
            }
        }
        PowerTray {
            anchors.verticalCenter: parent.verticalCenter
            backdrop: greeter.backdrop
            probeItem: statusBar
            // What the session allows. Sleep and hibernation go through
            // KScreenLocker, which suspends without unlocking; the rest skip
            // Plasma's confirmation, which cannot show over a lock screen.
            actions: {
                const list = [];
                if (root.suspendToRamSupported) list.push({ id: "sleep", text: qsTr("Sleep") });
                if (root.suspendToDiskSupported) list.push({ id: "hibernate", text: qsTr("Hibernate") });
                if (sessions.canReboot) list.push({ id: "reboot", text: qsTr("Restart") });
                if (sessions.canShutdown) list.push({ id: "shutdown", text: qsTr("Shut Down") });
                if (sessions.canLogout) list.push({ separator: true }, { id: "logout", text: qsTr("Log Out") });
                if (sessions.canSwitchUser) {
                    if (!sessions.canLogout) list.push({ separator: true });
                    list.push({ id: "login", text: qsTr("Login Window…") });
                }
                return list;
            }
            onTriggered: id => {
                greeter.clearSecret();
                switch (id) {
                case "sleep": root.suspendToRam(); break;
                case "hibernate": root.suspendToDisk(); break;
                case "reboot": sessions.requestReboot(SessionManagement.Skip); break;
                case "shutdown": sessions.requestShutdown(SessionManagement.Skip); break;
                case "logout": sessions.requestLogout(SessionManagement.Skip); break;
                case "login": sessions.switchUser(); break;
                }
            }
            onMenuClosed: greeter.focusPassword()
        }
    }

    // Everyone who can sign in, for the greeter's user list, and their running
    // sessions to switch to.
    Loader {
        id: userDirectory
        Component.onCompleted: setSource(Qt.resolvedUrl("LockUsers.qml"), { lockedName: greeter.userName, lockedIcon: greeter.userImage })
    }
    Binding {
        target: greeter
        property: "users"
        value: userDirectory.item ? userDirectory.item.users : []
        when: userDirectory.status === Loader.Ready
    }
    Connections {
        target: greeter
        function onUserChosen(user: var): void {
            greeter.clearSecret();
            if (userDirectory.item) userDirectory.item.switchTo(user);
            else sessions.switchUser();
        }
    }
}
