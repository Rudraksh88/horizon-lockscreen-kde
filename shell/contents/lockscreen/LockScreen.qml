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
    implicitWidth: 1280
    implicitHeight: 800
    Kirigami.Theme.inherit: false
    Kirigami.Theme.colorSet: Kirigami.Theme.Complementary

    LayoutMirroring.enabled: Qt.locale().textDirection === Qt.RightToLeft
    LayoutMirroring.childrenInherit: true

    component FooterButton: ToolButton {
        id: control
        contentItem: Text {
            text: control.text
            font: control.font
            color: control.enabled ? "#97a6ba" : "#52627a"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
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
        // These two context properties are supplied by kscreenlocker_greet.
        // qmllint disable unqualified
        authentication: authenticator
        userName: kscreenlocker_userName
        // qmllint enable unqualified
        capsLocked: caps.locked
        onUnlockReady: Qt.quit()
    }

    RowLayout {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
        opacity: greeter.foregroundOpacity
        FooterButton {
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
        FooterButton { text: qsTr("Switch user"); visible: sessions.canSwitchUser; onClicked: { greeter.clearSecret(); sessions.switchUser(); } }
        FooterButton { text: qsTr("Sleep"); visible: root.suspendToRamSupported; onClicked: { greeter.clearSecret(); root.suspendToRam(); } }
        Breeze.Battery {}
    }
}
