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
    Component.onCompleted: if (lockWallpaper) lockWallpaper.transform = [wallpaperDrift]

    // The screen turning off under the lock screen, and waking: KWin's Horizon
    // effect says when and for how long (HorizonEffect::screenSleep). It is a
    // staggered fade to black, moving as the lock transition moves. Going off,
    // the wallpaper goes first: black rises over it behind the lock's horizon
    // wipe while it shrinks (sleep-veil.frag); a quarter of the way in, the
    // clock and the rest fade and shrink. Waking, they lead, and the wallpaper
    // rises back under the wipe, growing back into place. Every part runs
    // from where it is, so a wake that interrupts the fade turns it back
    // smoothly. Each value runs from 0 (as normal) to 1 (dark, or shrunk).
    readonly property int wakeDuration: 700
    // Whether the wipe reveals the wallpaper, rising, instead of covering it.
    // Chosen only from rest, dark or awake: from partway, the wipe turns back.
    property bool waking: false
    // How far the wipe has gone; the wallpaper shrinks with it.
    property real wallpaperDark: 0
    property real uiDark: 0
    property real uiMove: 0
    readonly property real wallpaperFade: 1 - wallpaperDark
    readonly property real wallpaperScale: 1 - 0.12 * wallpaperDark
    readonly property real uiFade: 1 - uiDark
    readonly property real uiScale: 1 - 0.05 * uiMove
    component Phase: SequentialAnimation {
        id: phase
        property string property
        property real delay
        property real span
        property real to
        property int easing: Easing.InOutSine
        PauseAnimation { duration: phase.delay }
        NumberAnimation { target: root; property: phase.property; to: phase.to; duration: phase.span; easing.type: phase.easing }
    }
    ParallelAnimation {
        id: sleepAnimation
        Phase { id: wallpaperWipe; property: "wallpaperDark"; span: 0 }
        Phase { id: uiFadePhase; property: "uiDark"; span: 0 }
        Phase { id: uiMovePhase; property: "uiMove"; span: 0 }
    }
    // A wake starts on the greeter's first frame after it, not at once: the
    // panel takes 0.4 s or more to light, 0.9 s when woken just after turning
    // off, and Qt draws nothing until KWin shows frames again, so an animation
    // started at the wake would be mostly or wholly over when it appears.
    // Woken while still fading out, the next frame comes at once. -1 when no
    // wake waits; else its duration.
    property int pendingWake: -1
    // KWin keeps the screen black after a wake from the panel off until told
    // the greeter has drawn since (HorizonEffect::wakeShown): the frame after
    // the wake's first, so that black one is surely on screen by then.
    property bool wakeToReport: false
    Timer {
        id: wakeFallback
        // In case no frame comes at all.
        interval: 1500
        onTriggered: root.startWake()
    }
    Connections {
        target: root.Window.window
        function onFrameSwapped(): void {
            if (root.pendingWake >= 0) {
                root.startWake();
            } else if (root.wakeToReport) {
                root.wakeToReport = false;
                DBus.SessionBus.asyncCall({
                    service: "org.kde.KWin",
                    path: "/HorizonLock",
                    iface: "org.kde.HorizonLock",
                    member: "wakeShown",
                    arguments: []
                });
            }
        }
    }
    function sleepSignal(level: real, duration: int): void {
        if (level > 0.5) {
            root.pendingWake = -1;
            root.wakeToReport = false;
            wakeFallback.stop();
            root.animateSleep(level, duration);
            return;
        }
        // Woken without having gone dark: the screen went off before the
        // lock, or for a suspend, and the greeter came up lit behind it.
        // Black at once, before anything is drawn, so the first frame since
        // the wake is black: the screen was.
        if (!sleepAnimation.running && root.wallpaperDark <= 0 && root.uiDark <= 0) {
            root.wallpaperDark = 1;
            root.uiDark = 1;
            root.uiMove = 1;
        }
        root.pendingWake = Math.max(0, duration);
        root.wakeToReport = true;
        wakeFallback.restart();
        if (root.Window.window) root.Window.window.update();
    }
    function startWake(): void {
        if (root.pendingWake < 0) return;
        const duration = root.pendingWake;
        root.pendingWake = -1;
        wakeFallback.stop();
        root.animateSleep(0, duration);
    }
    function animateSleep(level: real, duration: int): void {
        sleepAnimation.stop();
        const dark = level > 0.5;
        if (root.wallpaperDark <= 0 || root.wallpaperDark >= 1) root.waking = !dark;
        // Going dark it must finish in the time KWin gives before the screen
        // turns off; waking it takes at least wakeDuration.
        const d = dark ? Math.max(0, duration) : Math.max(root.wakeDuration, duration);
        // Each layer's part of the schedule shrinks with how far it has to
        // go, so one turned back partway returns at once, not over the whole
        // schedule.
        const set = (phase, from, until, easing) => {
            const distance = Math.abs(root[phase.property] - level);
            phase.to = level;
            phase.easing = easing;
            phase.delay = from * d * distance;
            phase.span = (until - from) * d * distance;
        };
        if (dark) {
            // All of it over the first 75%, the rest from 17.5%, so the
            // screen holds still and black for its last quarter. An eDP
            // panel keeps the last still frame it was sent (panel self
            // refresh) and can show it again as it wakes from a long sleep:
            // moving to the end, it kept the lock screen from before, which
            // flashed up ahead of the wake.
            set(wallpaperWipe, 0, 0.75, Easing.InOutSine);
            set(uiFadePhase, 0.175, 0.75, Easing.InOutSine);
            set(uiMovePhase, 0.175, 0.75, Easing.InOutSine);
        } else {
            // Waking answers at once, easing out: the rest fade in over the
            // first half and grow over the first 70%; the wipe from 10% to
            // 80%, all of it done by then.
            set(uiFadePhase, 0, 0.5, Easing.OutCubic);
            set(uiMovePhase, 0, 0.7, Easing.OutCubic);
            set(wallpaperWipe, 0.1, 0.8, Easing.OutSine);
        }
        sleepAnimation.start();
    }
    DBus.SignalWatcher {
        busType: DBus.BusType.Session
        service: "org.kde.KWin"
        path: "/HorizonLock"
        iface: "org.kde.HorizonLock"
        // The watcher calls "dbus" + the signal's name.
        function dbusscreenSleep(level: real, duration: int): void {
            root.sleepSignal(level, duration);
        }
    }
    // While the screen turns off or wakes, the wallpaper is drawn here, over
    // KDE's own (sleep-veil.frag): shrunk, its edges fading into a soft blur
    // of itself so they never show, and swept to black by the lock
    // transition's wipe, a soft curved horizon rising up the screen. KDE's
    // item is not faded by its own opacity: its image wallpaper draws its
    // image over a rectangle of its background colour (white by default), and
    // Qt fades each of its parts alone, so the white would show through.
    ShaderEffectSource {
        id: sleepWallpaper
        width: root.width
        height: root.height
        visible: false
        hideSource: false
        // The blur reads a small mipmap level.
        mipmap: true
        textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        // Only while needed; without its own transform, the drift.
        sourceItem: root.wallpaperDark > 0 ? (wallpaperCover.visible ? wallpaperCover : root.lockWallpaper) : null
    }
    ShaderEffect {
        anchors.fill: parent
        z: -999
        visible: root.wallpaperDark > 0
        readonly property vector2d itemSize: Qt.vector2d(width, height)
        readonly property real dark: root.wallpaperDark
        readonly property real waking: root.waking ? 1 : 0
        readonly property real wallpaperScale: root.wallpaperScale
        readonly property real wallpaperShift: greeter.wallpaperDrift
        readonly property real textured: sleepWallpaper.sourceItem ? 1 : 0
        readonly property var source: sleepWallpaper
        readonly property vector2d sourceSize: Qt.vector2d(sleepWallpaper.textureSize.width, sleepWallpaper.textureSize.height)
        fragmentShader: Qt.resolvedUrl("sleep-veil.frag.qsb")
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
        id: menuBar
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
                    // A row that asked for a password closes the menu after the
                    // dialog has opened: the keyboard stays in the dialog.
                    function onMenuClosed(): void {
                        if (wifiDialog.open) wifiDialog.focusDefault();
                        else greeter.focusPassword();
                    }
                    function onPasswordRequested(network: var): void {
                        wifiDialog.network = network;
                        wifiDialog.ask();
                    }
                    function onJoinFinished(joined: bool, message: string): void {
                        if (!wifiDialog.open) return;
                        if (joined) wifiDialog.close();
                        else wifiDialog.reject(message);
                    }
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

    // The password for a Wi-Fi network that needs one (WifiTray), in a mac
    // alert over everything else, fading with the rest as the screen turns off.
    component WifiBadge: Rectangle {
        // As macOS's Wi-Fi icon: the symbol in white on a blue tile.
        radius: 15
        gradient: Gradient {
            GradientStop { position: 0; color: "#4ba8ff" }
            GradientStop { position: 1; color: "#0a6ff0" }
        }
        WifiGlyph {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 2
            glyphHeight: 30
        }
    }
    // What the dialog's glass shows through: everything behind it, as a
    // compositor's blur behind a window would see it. The wallpaper, then the
    // greeter (the clock and the rest) and the menu bar, copied only while the
    // dialog is up.
    Item {
        id: dialogScene
        width: root.width
        height: root.height
        visible: false
        // The wallpaper's half-size copy, drawn as is.
        ShaderEffect {
            anchors.fill: parent
            readonly property var source: greeter.clearBackdrop
        }
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: wifiDialog.open ? greeter : null
            textureSize: dialogSceneCopy.textureSize
        }
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: wifiDialog.open ? menuBar : null
            textureSize: dialogSceneCopy.textureSize
        }
    }
    // At half size, as the greeter's own glass takes the wallpaper: cheaper,
    // and no softer for it, as MultiEffect measures its blur in its own
    // item's pixels, not the copy's.
    ShaderEffectSource {
        id: dialogSceneCopy
        width: root.width
        height: root.height
        visible: false
        sourceItem: dialogScene
        textureSize: Qt.size(Math.ceil(root.width / 2), Math.ceil(root.height / 2))
    }
    // That, frosted a step past the greeter's glass (0.7 against its 0.5): the
    // clock behind the card reads as soft shapes, not digits. Its layer stays
    // on: one switched on later, on an item never shown, is never drawn, and
    // the card showed black. With the dialog down it holds the wallpaper
    // alone, redrawn only when that changes.
    Backdrop {
        id: dialogBackdrop
        shift: greeter.wallpaperDrift
        width: root.width
        height: root.height
        visible: false
        layer.enabled: true
        source: dialogSceneCopy
        autoPaddingEnabled: false
        blurEnabled: true
        blurMax: 64
        blur: 0.7
        saturation: 0.25
    }
    GlassDialog {
        id: wifiDialog
        objectName: "wifiDialog"
        // { ssid, security, device, specific }, from WifiTray.
        property var network: null
        anchors.fill: parent
        z: 10
        opacity: root.uiFade
        backdrop: dialogBackdrop
        cardWidth: 320
        icon: Component { WifiBadge {} }
        headline: network ? qsTr("The Wi-Fi network “%1” requires a %2 password.").arg(network.ssid).arg(network.security) : ""
        hasInput: true
        placeholder: qsTr("Password")
        buttons: [{ text: qsTr("Join"), code: 0, role: "primary" }, { text: qsTr("Cancel"), code: 1, role: "cancel" }]
        onAnswered: (code, value) => {
            if (!wifiTray.item) return;
            if (code === 0) wifiTray.item.join(network, value);
            else wifiTray.item.abandonJoin();
        }
        onClosed: greeter.focusPassword()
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
