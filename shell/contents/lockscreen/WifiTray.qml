// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.workspace.dbus as DBus

// Wi-Fi, from Plasma's network applet models: the signal in the bar, and a
// menu that turns Wi-Fi on or off and lists the networks in range. Saved and
// open networks connect from here. One that needs a password asks for it
// through the greeter's own dialog (passwordRequested), since Plasma's cannot
// show over a lock screen, and joins with it (join). Enterprise networks need
// more than a password and are listed, unavailable. Hidden without a Wi-Fi
// device. Greeters load it through a Loader, so a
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
    // NetworkModel's ConnectionType and ConnectionStatus, and NetworkManager's
    // device states.
    readonly property int wireless: 14
    readonly property int activating: 1
    readonly property int activated: 2
    readonly property int deactivated: 4
    readonly property int needAuth: 60
    readonly property int deviceFailed: 120

    // NetworkManager's WirelessSecurityType: open with none, OWE or unknown;
    // a password for WEP, WPA, WPA2 and WPA3 Personal; anything else is
    // enterprise.
    function isOpen(type: int): bool { return type <= 0 || type === 10; }
    function passwordKind(type: int): string {
        return ({ 1: "WEP", 4: "WPA", 6: "WPA2", 8: "WPA3" })[type] || "";
    }
    // A network connects from here if it is saved, open, or takes a password.
    function usable(row: var): bool {
        return Boolean(row.Uuid) || isOpen(row.SecurityType) || passwordKind(row.SecurityType).length > 0;
    }

    // Whether the networks in range are being scanned for, as the menu shows
    // it: from asking until NetworkManager reports a finished scan, the
    // device's LastScan changing. Handler.scanning is true only while the
    // request itself is in flight, a moment, and not at all when it puts the
    // request off for NetworkManager's rate limit.
    property bool scanning: false
    // The Wi-Fi device's object path, from its networks' rows.
    property string wifiDevice: ""
    function scan(): void {
        if (!wirelessOn) return;
        scanning = true;
        scanTimeout.restart();
        handler.requestScan();
    }
    Timer {
        id: scanTimeout
        // A put-off request runs within ten seconds, and a scan takes a few.
        interval: 15000
        onTriggered: tray.scanning = false
    }
    onWirelessOnChanged: if (!wirelessOn) scanning = false
    DBus.SignalWatcher {
        enabled: tray.wifiDevice.length > 0
        busType: DBus.BusType.System
        service: "org.freedesktop.NetworkManager"
        path: tray.wifiDevice
        iface: "org.freedesktop.DBus.Properties"
        // The watcher calls "dbus" + the signal's name.
        function dbusPropertiesChanged(iface: string, changed: var, invalidated: var): void {
            if (iface === "org.freedesktop.NetworkManager.Device.Wireless" && changed.LastScan !== undefined) {
                scanTimeout.stop();
                tray.scanning = false;
            }
        }
    }

    // A network that needs a password: { ssid, security, device, specific }.
    signal passwordRequested(var network)
    // The join that the dialog started ended, joined or not, and why not.
    signal joinFinished(bool joined, string message)
    // The network being joined with a password: { ssid, device, specific,
    // known, started, path, activating }. `known` holds the connections
    // NetworkManager had before the join, by object path; `path` is the one
    // the join made, once a row shows it.
    property var joining: null

    function connect(row: var): void {
        if (row.ConnectionState === activated) return;
        const kind = passwordKind(row.SecurityType);
        if (row.Uuid) handler.activateConnection(row.ConnectionPath, row.DevicePath, row.SpecificPath);
        else if (kind) passwordRequested({ ssid: row.Ssid || row.Name, security: kind, device: row.DevicePath, specific: row.SpecificPath });
        else handler.addAndActivateConnection(row.DevicePath, row.SpecificPath);
    }
    // NetworkManager's saved connections by object path, or null if it does
    // not answer.
    function listConnections(done: var): void {
        DBus.SystemBus.asyncCall({
            service: "org.freedesktop.NetworkManager",
            path: "/org/freedesktop/NetworkManager/Settings",
            iface: "org.freedesktop.NetworkManager.Settings",
            member: "ListConnections",
            arguments: []
        }, reply => {
            const paths = [];
            const list = reply.value;
            for (let i = 0; list && i < list.length; ++i) paths.push(String(list[i]));
            done(list ? paths : null);
        }, () => done(null));
    }
    function join(network: var, password: string): void {
        abandonJoin();
        const attempt = { ssid: network.ssid, device: network.device, specific: network.specific,
                          known: null, started: false, path: "", activating: false };
        joining = attempt;
        joinTimeout.restart();
        // What exists first, so that only the connection this join makes can
        // ever be taken for it, or removed.
        listConnections(paths => {
            if (joining !== attempt) return;
            attempt.known = paths;
            attempt.started = true;
            handler.addAndActivateConnection(network.device, network.specific, password);
        });
    }
    // Whether a connection was made since the join began. Without the list
    // from before, none is: nothing is then ever removed.
    function madeByJoin(attempt: var, path: string): bool {
        return path.length > 0 && attempt.known !== null && !attempt.known.includes(path);
    }
    // Stops a join that has not finished, and forgets the connection it made,
    // so a wrong password leaves no saved network behind. Removing it also
    // ends NetworkManager's request for new secrets, and so the password
    // dialog Plasma raised for it behind the lock screen. Only ever the
    // connection the join made: never one that existed before it.
    function abandonJoin(): void {
        joinTimeout.stop();
        needAuthTimeout.stop();
        const attempt = joining;
        joining = null;
        if (attempt && madeByJoin(attempt, attempt.path)) {
            handler.deactivateConnection(attempt.path, attempt.device);
            handler.removeConnection(attempt.path);
        }
    }
    function failJoin(message: string): void {
        abandonJoin();
        joinFinished(false, message);
    }
    // The joined network's row, as it changes. A row can show another
    // network's data for a moment while the list re-sorts, so only a row
    // showing the connection this join made counts; without the list from
    // before, only the state is read and nothing is kept for removal.
    function joinProgress(state: int, deviceState: int, path: string): void {
        if (!joining || !joining.started) return;
        if (joining.known !== null) {
            if (!madeByJoin(joining, path)) return;
            joining.path = path;
        }
        if (state === activated) {
            joinTimeout.stop();
            needAuthTimeout.stop();
            joining = null;
            joinFinished(true, "");
            return;
        }
        if (state === activating) joining.activating = true;
        if (!joining.activating) return;
        // Asking for the password again after the handshake is a wrong one.
        // A moment's ask is Plasma's wallet handing over the one just given.
        if (deviceState === needAuth) needAuthTimeout.start();
        else needAuthTimeout.stop();
        if (deviceState === deviceFailed || state === deactivated)
            failJoin(qsTr("Couldn’t join “%1”.").arg(joining.ssid));
    }
    // The screen stays on while a join is pending: powerdevil turns it off
    // after ten idle seconds when locked, and ignores inhibitions then, so
    // this tells KWin of activity (as org.freedesktop.ScreenSaver's
    // SimulateUserActivity does) well inside that.
    Timer {
        running: tray.joining !== null
        interval: 4000
        repeat: true
        triggeredOnStart: true
        onTriggered: DBus.SessionBus.asyncCall({
            service: "org.freedesktop.ScreenSaver",
            path: "/ScreenSaver",
            iface: "org.freedesktop.ScreenSaver",
            member: "SimulateUserActivity",
            arguments: []
        })
    }
    Timer {
        id: needAuthTimeout
        interval: 2500
        onTriggered: tray.failJoin(qsTr("The password is incorrect."))
    }
    Timer {
        id: joinTimeout
        interval: 30000
        onTriggered: if (tray.joining) tray.failJoin(qsTr("“%1” didn’t respond.").arg(tray.joining.ssid))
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
        onAboutToShow: tray.scan()
        GlassMenuItem {
            bold: true
            plain: true
            text: qsTr("Wi-Fi")
            // The dialog's spinner while the networks in range are scanned
            // for, at the heading's own strength.
            beside: Component {
                Spinner {
                    size: 14
                    running: visible
                    visible: tray.scanning
                    opacity: 0.6
                }
            }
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
                // The row of the network being joined, as it changes.
                readonly property bool joined: tray.joining !== null && model.Ssid === tray.joining.ssid
                                               && model.DevicePath === tray.joining.device
                readonly property var joinState: joined ? [model.ConnectionState, model.DeviceState, model.ConnectionPath] : null
                onJoinStateChanged: if (joinState) tray.joinProgress(joinState[0], joinState[1], joinState[2] || "")
                trailing: Component {
                    Row {
                        spacing: 6
                        SymbolIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !tray.isOpen(network.model.SecurityType)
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
                if (object.wifi && !tray.wifiDevice) tray.wifiDevice = object.model.DevicePath || "";
            }
            onObjectRemoved: (index, object) => {
                if (object.wifi) --tray.networkCount;
                menu.removeItem(object);
            }
        }
    }
}
