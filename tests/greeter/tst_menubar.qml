// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtTest
import "../../build/shell/contents/lockscreen" as Theme

// The menu bar's buttons and menus, as the pointer meets them.
Item {
    id: root
    width: 600; height: 400
    Rectangle { id: wallpaper; anchors.fill: parent; color: "#225577" }
    Theme.Backdrop {
        id: backdrop
        width: root.width; height: root.height
        visible: false
        layer.enabled: true
        source: wallpaper
        autoPaddingEnabled: false
        blurEnabled: true; blurMax: 64; blur: 0.5; saturation: 0.25
    }
    Theme.TrayPill { id: pill; bar: bar; backdrop: backdrop }
    Row {
        id: bar
        x: 40; y: 4
        Theme.TrayButton {
            id: battery
            backdrop: backdrop; probeItem: bar
            Theme.BatteryGlyph { percent: 100 }
            menu: Theme.GlassMenu {
                backdrop: backdrop
                Theme.GlassMenuItem { heading: true; text: "Battery"; detail: "100%" }
            }
        }
        Theme.TrayButton {
            id: wifi
            backdrop: backdrop; probeItem: bar
            Theme.WifiGlyph { strength: 100 }
            menu: Theme.GlassMenu {
                backdrop: backdrop
                Theme.GlassMenuItem { bold: true; plain: true; text: "Wi-Fi" }
                Theme.GlassMenuSeparator { id: separator }
                Theme.GlassMenuItem { id: home; text: "Home"; checkable: true }
                Theme.GlassMenuItem { id: locked; text: "Neighbour"; enabled: false }
                Theme.GlassMenuItem { id: note; info: true; text: "No networks found" }
            }
        }
    }

    TestCase {
        name: "MenuBar"
        when: windowShown

        function hover(item) {
            const at = item.mapToItem(root, Math.min(60, item.width / 2), item.height / 2);
            mouseMove(root, at.x, at.y);
        }

        function test_highlight_leaves_rows_that_cannot_be_chosen() {
            wifi.menu.open();
            tryCompare(wifi.menu, "opened", true);
            for (const row of [locked, separator, note]) {
                hover(home);
                tryCompare(wifi.menu, "currentIndex", 2);
                hover(row);
                tryCompare(wifi.menu, "currentIndex", -1);
            }
            wifi.menu.close();
            tryCompare(wifi.menu, "visible", false);
        }

        function test_hover_changes_nothing() {
            mouseMove(root, 5, 300);
            tryCompare(wifi, "open", 0);
            hover(wifi);
            tryCompare(wifi, "hovered", true);
            wait(200);
            compare(pill.target, null);
            compare(wifi.open, 0);
            mouseMove(root, 5, 300);
        }

        function test_one_pill_moves_to_the_open_menu() {
            wifi.menu.open();
            tryCompare(pill, "target", wifi);
            tryCompare(pill, "x", bar.x + wifi.x);
            compare(pill.width, wifi.width);
            wifi.menu.close();
            battery.menu.open();
            tryCompare(pill, "target", battery);
            tryCompare(pill, "x", bar.x + battery.x);
            compare(pill.width, battery.width);
            battery.menu.close();
            tryCompare(pill, "lit", false);
        }
    }
}
