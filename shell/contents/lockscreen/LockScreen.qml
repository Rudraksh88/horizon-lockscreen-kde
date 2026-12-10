// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import org.kde.plasma.private.sessions
import org.kde.plasma.workspace.dbus as DBus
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
    Component.onCompleted: if (lockWallpaper) lockWallpaper.transform = [wallpaperDrift, wallpaperSleep]

    // The screen turning off under the lock screen, and waking: KWin's Horizon
    // effect says when and for how long (HorizonEffect::screenSleep). It is a
    // staggered fade to black. Going off, the wallpaper fades and shrinks
    // first; once its fade is half done, the clock and the rest follow, and
    // they shrink less. Waking, they lead and the wallpaper follows. Each
    // layer is dark before it has finished shrinking. Every part runs from
    // where it is, so a wake that interrupts the fade turns it back smoothly.
    // Each value runs from 0 (as normal) to 1 (dark, or fully shrunk).
    readonly property int wakeDuration: 900
    property real wallpaperDark: 0
    property real wallpaperShrink: 0
    property real uiDark: 0
    property real uiShrink: 0
    readonly property real wallpaperFade: 1 - wallpaperDark
    readonly property real wallpaperScale: 1 - 0.12 * wallpaperShrink
    readonly property real uiFade: 1 - uiDark
    readonly property real uiScale: 1 - 0.05 * uiShrink
    component Phase: SequentialAnimation {
        id: phase
        property string property
        property real delay
        property real span
        property real to
        PauseAnimation { duration: phase.delay }
        NumberAnimation { target: root; property: phase.property; to: phase.to; duration: phase.span; easing.type: Easing.InOutSine }
    }
    ParallelAnimation {
        id: sleepAnimation
        // The leading layer fades over the first half and shrinks over the
        // first 60%; the other starts at a quarter, when that fade is half
        // done, fades until 85% and shrinks until the end.
        Phase { id: leadFade; span: 0 }
        Phase { id: leadShrink; span: 0 }
        Phase { id: followFade; span: 0 }
        Phase { id: followShrink; span: 0 }
    }
    function animateSleep(level: real, duration: int): void {
        sleepAnimation.stop();
        const dark = level > 0.5;
        const lead = dark ? "wallpaper" : "ui";
        const follow = dark ? "ui" : "wallpaper";
        // Going dark it must finish in the time KWin gives before the screen
        // turns off; waking it takes at least wakeDuration.
        const d = dark ? Math.max(0, duration) : Math.max(root.wakeDuration, duration);
        const set = (phase, layer, part, from, until) => {
            phase.property = layer + part;
            phase.to = level;
            phase.delay = from * d;
            phase.span = (until - from) * d;
        };
        set(leadFade, lead, "Dark", 0, 0.5);
        set(leadShrink, lead, "Shrink", 0, 0.6);
        set(followFade, follow, "Dark", 0.25, 0.85);
        set(followShrink, follow, "Shrink", 0.25, 1);
        sleepAnimation.start();
    }
    DBus.SignalWatcher {
        busType: DBus.BusType.Session
        service: "org.kde.KWin"
        path: "/HorizonLock"
        iface: "org.kde.HorizonLock"
        // The watcher calls "dbus" + the signal's name.
        function dbusscreenSleep(level: real, duration: int): void {
            root.animateSleep(level, duration);
        }
    }
    // The wallpaper fades under black laid over it, not by its own opacity:
    // KDE's image wallpaper draws its image over a rectangle of its
    // background colour (white by default), and Qt fades each of its parts
    // alone, so the white would show through as it faded.
    Rectangle {
        anchors.fill: parent
        z: -999
        color: "black"
        opacity: 1 - root.wallpaperFade
        visible: opacity > 0
    }
    // About the screen's centre, after the drift.
    Scale {
        id: wallpaperSleep
        origin.x: root.width / 2
        origin.y: root.height / 2
        xScale: root.wallpaperScale
        yScale: root.wallpaperScale
    }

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
        transform: [coverDrift, coverSleep]
        WallpaperDrift { id: coverDrift }
        Scale { id: coverSleep; origin.x: root.width / 2; origin.y: root.height / 2; xScale: root.wallpaperScale; yScale: root.wallpaperScale }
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
        backdropFade: root.wallpaperFade
        foregroundFade: root.uiFade
        foregroundScale: root.uiScale
        shown: root.viewVisible
        capsLocked: caps.locked
        onUnlockReady: Qt.quit()
    }

    // The menu bar's status items, top right, as macOS's login window has
    // them: input source, battery, Wi-Fi and power. They fade with the
    // greeter's foreground. Battery and Wi-Fi come from Plasma's applet
    // modules through loaders, so a missing module costs only its item.
    // The menu bar, fading and shrinking with the rest as the screen turns
    // off.
    Item {
        anchors.fill: parent
        opacity: root.uiFade
        scale: root.uiScale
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
