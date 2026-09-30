// SPDX-License-Identifier: GPL-2.0-or-later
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
    signal suspendToRam()
    signal suspendToDisk()
    // KDE's configured lock screen wallpaper, parented behind this item.
    // qmllint disable unqualified
    readonly property Item lockWallpaper: typeof wallpaper === "undefined" ? null : wallpaper
    // qmllint enable unqualified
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

    SessionManagement { id: sessions }
    KeyboardIndicator.KeyState { id: caps; key: Qt.Key_CapsLock }
    Connections {
        target: sessions
        function onAboutToSuspend() { greeter.clearSecret(); }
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
        capsLocked: caps.locked
        onUnlockReady: Qt.quit()
    }

    RowLayout {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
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
