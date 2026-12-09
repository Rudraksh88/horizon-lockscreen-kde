// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import org.kde.plasma.networkmanagement as PlasmaNM

// Wi-Fi, from Plasma's network applet models: the signal in the bar, and a
// menu that turns Wi-Fi on or off and lists the networks in range. Saved and
// open networks connect from here; a new network that needs a password is
// listed, unavailable, since the lock screen cannot show the password dialog.
// Hidden without a Wi-Fi device. Greeters load it through a Loader, so a
// missing Plasma module costs only this item.
TrayButton {
    id: tray
    readonly property bool wirelessOn: enabledConnections.wirelessEnabled && enabledConnections.wirelessHwEnabled
    readonly property bool connected: wirelessStatus.wifiSSID.length > 0
    // The signal in steps of 20, as Plasma names its icon for it.
    readonly property int strength: {
        const match = /network-wireless-(\d+)/.exec(connectionIcon.connectionIcon);
        return match ? Number(match[1]) : 0;
    }
    property int networkCount: 0
    readonly property bool available: devices.wirelessDeviceAvailable
    // A narrow glyph: a little more room either side, for its pill.
    leftPadding: 13
    rightPadding: 13
    visible: available
    Accessible.name: connected ? qsTr("Wi-Fi: %1").arg(wirelessStatus.wifiSSID) : qsTr("Wi-Fi")

    PlasmaNM.AvailableDevices { id: devices }
    PlasmaNM.EnabledConnections { id: enabledConnections }
    PlasmaNM.WirelessStatus { id: wirelessStatus }
    PlasmaNM.ConnectionIcon { id: connectionIcon }
    PlasmaNM.Handler { id: handler }
    PlasmaNM.NetworkModel { id: networkModel }
    PlasmaNM.AppletProxyModel { id: networks; sourceModel: networkModel }
    // NetworkModel's ConnectionType, ConnectionStatus and SecurityType.
    readonly property int wireless: 14
    readonly property int activated: 2
    readonly property int unsecured: 1

    function connect(row: var): void {
        if (row.ConnectionState === activated) return;
        if (row.Uuid) handler.activateConnection(row.ConnectionPath, row.DevicePath, row.SpecificPath);
        else handler.addAndActivateConnection(row.DevicePath, row.SpecificPath);
    }
    // A network connects from here if it is saved, or open.
    function usable(row: var): bool {
        return Boolean(row.Uuid) || row.SecurityType <= unsecured;
    }

    WifiGlyph {
        active: tray.wirelessOn
        connected: tray.connected
        strength: tray.strength
    }

    menu: GlassMenu {
        id: menu
        backdrop: tray.backdrop
        minimumWidth: 240
        onAboutToShow: if (tray.wirelessOn) handler.requestScan()
        GlassMenuItem {
            bold: true
            plain: true
            text: qsTr("Wi-Fi")
            trailing: Component {
                GlassSwitch { checked: tray.wirelessOn }
            }
            onTriggered: handler.enableWireless(!tray.wirelessOn)
        }
        GlassMenuSeparator { shown: tray.wirelessOn }
        GlassMenuItem {
            info: true
            shown: tray.wirelessOn && tray.networkCount === 0
            text: qsTr("No networks found")
        }
        Instantiator {
            model: networks
            delegate: GlassMenuItem {
                id: network
                required property var model
                readonly property bool wifi: model.Type === tray.wireless
                shown: wifi && tray.wirelessOn
                text: model.Name || model.Ssid || ""
                checkable: true
                checked: model.ConnectionState === tray.activated
                enabled: tray.usable(model)
                trailing: Component {
                    Row {
                        spacing: 6
                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: network.model.SecurityType > tray.unsecured
                            name: "lock.fill"
                            glyphHeight: 10
                            opacity: 0.75
                        }
                        WifiGlyph {
                            anchors.verticalCenter: parent.verticalCenter
                            glyphHeight: 11
                            strength: network.model.Signal
                            opacity: 0.85
                        }
                    }
                }
                // A checkable row toggles itself; the connection decides.
                onTriggered: {
                    checked = Qt.binding(() => network.model.ConnectionState === tray.activated);
                    tray.connect(model);
                }
            }
            // After the toggle, its separator and the empty notice.
            onObjectAdded: (index, object) => {
                menu.insertItem(index + 3, object);
                if (object.wifi) ++tray.networkCount;
            }
            onObjectRemoved: (index, object) => {
                if (object.wifi) --tray.networkCount;
                menu.removeItem(object);
            }
        }
    }
}
