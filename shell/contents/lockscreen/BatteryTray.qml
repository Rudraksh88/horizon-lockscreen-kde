// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import org.kde.plasma.private.battery

// The battery, from Plasma's battery applet model, and a menu stating its
// charge and power source. Hidden without an internal battery. Greeters load
// it through a Loader, so a missing Plasma module costs only this item.
TrayButton {
    id: tray
    // BatteryControlModel's ChargeStateEnum.
    readonly property bool charging: battery.state === 1
    readonly property bool full: battery.state === 3 || (battery.pluggedIn && battery.percent >= 100)
    readonly property bool available: battery.hasInternalBatteries
    visible: available
    // A low battery's red and amber.
    keepColour: true
    Accessible.name: qsTr("Battery at %1%").arg(battery.percent)

    BatteryControlModel { id: battery }

    function duration(msec: real): string {
        const minutes = Math.round(msec / 60000);
        const hours = Math.floor(minutes / 60);
        return hours > 0 ? qsTr("%1:%2").arg(hours).arg(String(minutes % 60).padStart(2, "0")) : qsTr("%1 min").arg(minutes);
    }

    BatteryGlyph {
        percent: battery.percent
        charging: tray.charging
    }

    menu: GlassMenu {
        backdrop: tray.backdrop
        GlassMenuItem { heading: true; text: qsTr("Battery") }
        GlassMenuItem { info: true; text: qsTr("%1%").arg(battery.percent) }
        GlassMenuItem {
            info: true
            text: battery.pluggedIn ? qsTr("Power Source: Power Adapter") : qsTr("Power Source: Battery")
        }
        GlassMenuItem {
            info: true
            readonly property real remaining: battery.smoothedRemainingMsec > 0 ? battery.smoothedRemainingMsec : battery.remainingMsec
            shown: text.length > 0
            text: tray.full ? qsTr("Fully Charged")
                : tray.charging && remaining > 0 ? qsTr("%1 until full").arg(tray.duration(remaining))
                : !battery.pluggedIn && remaining > 0 ? qsTr("%1 remaining").arg(tray.duration(remaining))
                : battery.pluggedIn && !tray.charging ? qsTr("Not Charging") : ""
        }
    }
}
