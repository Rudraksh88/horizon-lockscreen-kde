// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.plasma.private.sessions
import org.kde.plasma.workspace.components as Workspace
import org.kde.plasma.workspace.keyboardlayout as Keyboards
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.breeze.components as Breeze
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

    component FooterButton: ToolButton {
        id: control
        required property HorizonGreeter greeterItem
        font { family: control.greeterItem.textFont; pixelSize: 12; weight: Font.Medium }
        leftPadding: 14
        rightPadding: 14
        topPadding: 6
        bottomPadding: 6
        contentItem: Text {
            text: control.text
            font: control.font
            color: Qt.rgba(1, 1, 1, control.enabled ? 0.92 : 0.45)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: GlassPanel {
            implicitHeight: 30
            backdrop: control.greeterItem.backdrop
            refraction: 4
            bevel: 10
            frost: control.down ? 0.2 : control.hovered || control.visualFocus ? 0.14 : 0.07
            rim: control.visualFocus ? 0.8 : 0.45
            shadow: 0.14
        }
    }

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

    RowLayout {
        // Moves with the greeter's foreground.
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20; bottomMargin: 20 - greeter.foregroundShift }
        spacing: 10
        opacity: greeter.foregroundOpacity
        FooterButton {
            greeterItem: greeter
            text: qsTr("Keyboard")
            Accessible.name: qsTr("Show virtual keyboard")
            onClicked: {
                greeter.focusPassword();
                Keyboards.KWinVirtualKeyboard.enabled = true;
                InputMethod.show();
            }
        }
        FooterButton {
            id: keyboardButton
            greeterItem: greeter
            Workspace.KeyboardLayoutSwitcher {
                id: layoutSwitcher
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
            }
            visible: layoutSwitcher.hasMultipleKeyboardLayouts
            text: layoutSwitcher.layoutNames.longName
            Accessible.name: qsTr("Switch keyboard layout")
            onClicked: layoutSwitcher.keyboardLayout.switchToNextLayout()
        }
        Item { Layout.fillWidth: true }
        FooterButton { greeterItem: greeter; text: qsTr("Switch User"); visible: sessions.canSwitchUser; onClicked: { greeter.clearSecret(); sessions.switchUser(); } }
        FooterButton { greeterItem: greeter; text: qsTr("Sleep"); visible: root.suspendToRamSupported; onClicked: { greeter.clearSecret(); root.suspendToRam(); } }
        Breeze.Battery {}
    }
}
