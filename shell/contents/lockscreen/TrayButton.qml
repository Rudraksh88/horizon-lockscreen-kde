// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T

// A status item in the greeter's menu bar: an optional label and its glyphs,
// vibrant as macOS's menu bar draws them (Vibrancy: the wallpaper's colours
// lightened, or darkened over a light one), lit more on the bar's pill
// (TrayPill) while its menu is open. Clicking opens `menu` below it.
T.AbstractButton {
    id: button
    // The greeter's blurred backdrop: the vibrancy judges it, the menu shows it.
    required property Backdrop backdrop
    // The menu bar: every item judges the backdrop across all of it, so all
    // of them lighten or all darken.
    property Item probeItem: null
    readonly property rect probeRect: {
        if (!probeItem) return Qt.rect(0, 0, 0, 0);
        void Window.width;
        void Window.height;
        // Its place too: anchored to the window's right, the bar settles
        // there only after it is first laid out.
        void probeItem.x;
        void probeItem.y;
        void probeItem.width;
        void probeItem.height;
        const at = probeItem.mapToItem(null, 0, 0);
        return Qt.rect(at.x, at.y, probeItem.width, probeItem.height);
    }
    property GlassMenu menu: null
    // Coloured pixels drawn as they are instead of vibrant (Vibrancy): for
    // glyphs that carry colour, such as a low battery's red. Off for type,
    // whose antialiasing can carry colour fringes.
    property bool keepColour: false
    property string label: ""
    property string fontFamily: Qt.fontFamilies().includes("SF Pro Text") ? "SF Pro Text" : "Inter"
    default property alias glyphs: glyphRow.data
    // Open from the moment the menu starts to show until it starts to hide:
    // its exit fade already counts as closed, so the pill and the glyphs let
    // go with it.
    property bool menuOpen: false
    signal menuClosed()

    // Every glyph, the label and the layer they share rest on whole device
    // pixels, so none is resampled: at a fractional scale a glyph or layer half
    // a device pixel off blurs. The layer's place in the window comes from
    // the same ancestors the probe follows.
    // The window's own ratio: on Wayland at a fractional scale the screen
    // reports the output's whole-number scale instead.
    readonly property real dpr: Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio
    function snap(value: real): real {
        return Math.round(value * dpr) / dpr;
    }
    function snapUp(value: real): real {
        return Math.ceil(value * dpr - 0.001) / dpr;
    }
    readonly property point gridOffset: {
        void Window.width;
        void Window.height;
        void x;
        void y;
        if (probeItem) {
            void probeItem.x;
            void probeItem.y;
            void probeItem.width;
            void probeItem.height;
        }
        const at = mapToItem(null, leftPadding, topPadding);
        return Qt.point(snap(at.x) - at.x, snap(at.y) - at.y);
    }

    // On the pill, open or pressed, the glyphs are lit more. Hovering changes
    // nothing: the pill marks the open menu alone.
    property real open: menuOpen || down ? 1 : 0
    Behavior on open { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }

    implicitWidth: snapUp(leftPadding + rightPadding + implicitContentWidth)
    implicitHeight: snapUp(26)
    leftPadding: 11
    rightPadding: 11
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.ButtonMenu

    contentItem: Row {
        spacing: button.snap(6)
        transform: Translate { x: button.gridOffset.x; y: button.gridOffset.y }
        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.effect: Vibrancy {
            scene: button.backdrop
            lift: 0.7 + 0.2 * button.open
            darken: 0.49 + 0.11 * button.open
            windowProbe: button.probeItem !== null
            probe: button.probeItem ? button.probeRect : Qt.rect(0, 0, width, height)
            keepColour: button.keepColour
        }
        Text {
            id: labelText
            // The label's ink centred on the glyphs' centre line, not its line
            // box, whose descent would lift it.
            readonly property rect ink: {
                void labelMetrics.font;
                return labelMetrics.tightBoundingRect(text);
            }
            y: button.snap(button.availableHeight / 2 - (baselineOffset + ink.y + ink.height / 2))
            width: button.snapUp(implicitWidth)
            visible: button.label.length > 0
            text: button.label
            color: "white"
            font { family: button.fontFamily; pixelSize: 14; weight: Font.Medium }
            textFormat: Text.PlainText
            FontMetrics { id: labelMetrics; font: labelText.font }
        }
        Row {
            id: glyphRow
            y: button.snap((button.availableHeight - height) / 2)
            spacing: button.snap(5)
        }
    }
    // The pill is the bar's, one for all its items (TrayPill).
    background: Item { implicitHeight: 26 }

    onClicked: {
        if (!menu) return;
        if (menu.visible) menu.close();
        else menu.open();
    }
    function adopt(): void {
        if (!menu) return;
        menu.parent = button;
        menu.y = Qt.binding(() => button.height + 6);
        // The button toggles its own menu: a press on it must not close the
        // menu first and reopen it on release.
        menu.closePolicy = T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutsideParent;
    }
    onMenuChanged: adopt()
    Component.onCompleted: adopt()
    Connections {
        target: button.menu
        function onAboutToShow(): void { button.menuOpen = true; }
        function onAboutToHide(): void { button.menuOpen = false; }
        function onClosed(): void { button.menuClosed(); }
    }
}
