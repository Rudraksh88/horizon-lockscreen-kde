// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T

// A GlassMenu row, laid out as the desktop's Kvantum menus lay out theirs: a
// check column, the text, and room at the right for `trailing`, a small item
// such as a Wi-Fi network's lock and signal. A heading (or a bold row) reads
// as the desktop tooltip's title and an info row as its subtext, packed at the
// subtext's line height: they state, they are not chosen (libplasma's
// DefaultToolTip, as the desktop's style patch sets it). A separator row is
// the theme's line. Rows hide with `shown`, taking no room.
T.MenuItem {
    id: row
    property bool heading: false
    property bool info: false
    property bool bold: false
    property bool separator: false
    property bool shown: true
    // Takes clicks without a highlight: a heading row that holds a control,
    // such as Wi-Fi's switch.
    property bool plain: false
    readonly property bool effects: GraphicsInfo.api !== GraphicsInfo.Software
    // Disabled text is vibrant: light added to the glass (plus-lighter), as
    // the desktop's Kvantum menus draw it.
    readonly property bool vibrantText: !separator && !heading && !info && !enabled && effects
    // The tooltip's two kinds of text, each in its own vibrancy.
    readonly property bool title: (heading || bold) && !separator
    readonly property bool tooltipText: (title || info) && effects
    // Point sizes at KDE's 96 dpi, whatever font dpi the greeter runs at
    // (SDDM's may force 192).
    readonly property real points: 96 / Math.max(1, Screen.logicalPixelDensity * 25.4)
    // The title: the menu font's Bold instance at 11 pt, no tracking. The
    // subtext: Inter Medium at 10.2 pt with Inter's dynamic tracking.
    // Sizes go on a copy: Qt.font() keeps whole points only.
    readonly property font titleFont: {
        const font = Qt.font({ family: KvantumStyle.font.family, styleName: "Bold" });
        font.pointSize = 11 * points;
        return font;
    }
    readonly property real subtextPixels: 10.2 * 4 / 3
    readonly property font subtextFont: {
        const font = Qt.font({ family: Qt.fontFamilies().includes("Inter") ? "Inter" : KvantumStyle.font.family, styleName: "Medium" });
        font.pointSize = 10.2 * points;
        font.letterSpacing = subtextPixels * (-0.0223 + 0.185 * Math.exp(-0.1745 * subtextPixels));
        return font;
    }
    // A heading over info rows reads as the tooltip's title over its
    // subtext, baselines 18 px apart: its row is only as tall as that leaves.
    readonly property Item below: {
        void menu;
        const owner = menu as GlassMenu;
        if (!owner) return null;
        void owner.count;
        for (let i = 0; i < owner.count - 1; ++i)
            if (owner.itemAt(i) === row) return owner.itemAt(i + 1);
        return null;
    }
    readonly property bool overInfo: heading && below !== null && below.info === true && below.shown !== false
    // The text's baseline in a row this tall: centred, half the spare room
    // down, then where a line of it sets its baseline, measured on a line at
    // its own height.
    Text { id: natural; visible: false; font: row.font; text: "X"; textFormat: Text.PlainText }
    function baselineIn(height: real): real {
        return (height - natural.implicitHeight) / 2 + natural.baselineOffset;
    }
    // Shown at the right of the row, if set.
    property Component trailing: null
    // Shown just after the text, if set: a spinner beside a heading, say.
    property Component beside: null
    // A value at the right of the row, such as the battery's charge beside
    // its heading: the row's face and weight at the subtext's size, in the
    // subtext's vibrancy, centred on the row's capitals.
    property string detail: ""
    // Kvantum's row: the check column, then the text, at these insets. As in a
    // QMenu, the column is there only when some row can be checked, and a
    // heading never keeps it.
    readonly property real indent: menu !== null ? (menu as GlassMenu).indent : 0
    readonly property real checkColumn: 22 - indent
    readonly property bool keepsCheckColumn: !heading && !bold && menu !== null && (menu as GlassMenu).checkColumn
    readonly property real textInset: (keepsCheckColumn ? 41 : 20) - indent
    readonly property real trailingInset: 16
    // The highlight's inset from the menu's edge: the frame's margin and the
    // theme's own, the same each way for the first and last rows, so its
    // corners are concentric with the body's.
    readonly property real highlightInset: KvantumStyle.frameInset + KvantumStyle.highlightMargin

    visible: shown
    implicitWidth: separator ? 120 : textInset + label.implicitWidth + (beside ? besideLoader.width + 10 : 0) + rightPadding
    implicitHeight: !shown ? 0 : separator ? KvantumStyle.separatorHeight
        : info ? Math.round(label.implicitHeight)
        : overInfo ? Math.round(2 * (18 - (below as GlassMenuItem).baselineIn(below.implicitHeight) + natural.baselineOffset) - natural.implicitHeight)
        : Math.round(label.implicitHeight + 2 * KvantumStyle.itemPadding)
    leftPadding: textInset
    rightPadding: detail.length > 0 ? detailText.implicitWidth + 24 + detailInset
        : (trailing ? trailingLoader.width + 12 : 0) + 28
    // The detail's right edge as far in as the text's left: the row stays
    // symmetric.
    readonly property real detailInset: 20 - indent
    readonly property real detailWidth: detail.length > 0 ? detailText.implicitWidth : 0
    font: title ? titleFont : info ? subtextFont : KvantumStyle.font
    enabled: !heading && !info && !separator
    hoverEnabled: true

    contentItem: Text {
        id: label
        visible: !row.separator
        text: row.text
        font: row.font
        // The title: white 0.88 at opacity 0.48, pushed by brightness 0.88 /
        // contrast 0.1 (MacWhiteLabel's "main" vibrancy). The subtext: white
        // at alpha 8, pushed by brightness 8.8 / contrast 7.0, saturation 0,
        // so the glass tints it.
        color: row.tooltipText ? (row.title ? Qt.rgba(1, 1, 1, 0.88) : "#08ffffff")
            : row.vibrantText ? "white" : row.heading || row.info ? KvantumStyle.text
            : !row.enabled ? KvantumStyle.disabledText : row.highlighted ? KvantumStyle.focusText : KvantumStyle.text
        opacity: row.tooltipText ? (row.title ? 0.48 : 1)
            : row.vibrantText ? 1 : row.info ? 0.7 : row.enabled || row.heading ? 1 : KvantumStyle.disabledOpacity
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        layer.enabled: row.vibrantText || row.tooltipText
        layer.smooth: true
        layer.effect: row.tooltipText ? tooltipLook : disabledLook
    }
    Component {
        id: tooltipLook
        MultiEffect {
            brightness: row.title ? 0.88 : 8.8
            contrast: row.title ? 0.1 : 7.0
            saturation: row.title ? 1.0 : 0.0
        }
    }
    Component {
        id: disabledLook
        PlusLighter {
            // The theme's disabled text alpha over its disabled opacity.
            intensity: Math.min(1, KvantumStyle.disabledText.a / KvantumStyle.disabledOpacity * 0.75)
        }
    }

    indicator: SymbolIcon {
        x: row.checkColumn
        anchors.verticalCenter: parent.verticalCenter
        visible: row.checkable && row.checked
        name: "checkmark"
        glyphHeight: 11
        opacity: row.enabled ? 0.85 : 0.4
    }

    arrow: null

    background: Item {
        Rectangle {
            visible: row.separator
            x: 17
            width: parent.width - 33
            anchors.verticalCenter: parent.verticalCenter
            height: KvantumStyle.separatorThickness
            color: KvantumStyle.separatorColor
        }
        // The highlight, concentric with the body's corners: its radius is the
        // body's less the inset, on the body's squircle.
        ShaderEffect {
            readonly property real padding: 1
            readonly property vector2d boxSize: Qt.vector2d(parent.width - 2 * row.highlightInset,
                                                            parent.height - 2 * KvantumStyle.highlightVMargin)
            readonly property real radius: KvantumStyle.highlightConcentric
                ? Math.max(0, KvantumStyle.radius - row.highlightInset) : KvantumStyle.highlightRadius
            readonly property real cornerExponent: KvantumStyle.cornerExponent
            readonly property color color: KvantumStyle.highlight
            x: row.highlightInset - padding
            y: KvantumStyle.highlightVMargin - padding
            width: boxSize.x + 2 * padding
            height: boxSize.y + 2 * padding
            visible: row.highlighted && row.enabled && !row.plain
            fragmentShader: Qt.resolvedUrl("squircle-fill.frag.qsb")
        }
        Text {
            id: detailText
            visible: row.detail.length > 0
            x: parent.width - row.detailInset - width
            // Its ink's middle on the row text's capital height's middle.
            readonly property rect capitals: { void labelMetrics.font; return labelMetrics.tightBoundingRect("H"); }
            readonly property rect ink: { void detailMetrics.font; return detailMetrics.tightBoundingRect(text); }
            readonly property real dpr: Window.window ? Window.window.devicePixelRatio : Screen.devicePixelRatio
            y: Math.round((label.y + label.baselineOffset + capitals.y + capitals.height / 2
                           - (ink.y + ink.height / 2) - baselineOffset) * dpr) / dpr
            text: row.detail
            textFormat: Text.PlainText
            font: {
                const font = Qt.font({ family: row.font.family, styleName: row.font.styleName });
                font.pointSize = 10.2 * row.points;
                return font;
            }
            FontMetrics { id: labelMetrics; font: row.font }
            FontMetrics { id: detailMetrics; font: detailText.font }
            color: row.effects ? "#08ffffff" : KvantumStyle.text
            opacity: row.effects ? 1 : 0.7
            layer.enabled: row.effects && visible
            layer.smooth: true
            layer.effect: MultiEffect { brightness: 8.8; contrast: 7.0; saturation: 0.0 }
        }
        // After the text, its middle on the text's capitals' middle.
        Loader {
            id: besideLoader
            sourceComponent: row.beside
            x: label.x + Math.min(label.implicitWidth, label.width) + 10
            y: Math.round(label.y + label.baselineOffset + detailText.capitals.y + detailText.capitals.height / 2 - height / 2)
        }
        Loader {
            id: trailingLoader
            anchors { right: parent.right; rightMargin: row.trailingInset; verticalCenter: parent.verticalCenter }
            sourceComponent: row.trailing
            opacity: row.enabled ? 1 : KvantumStyle.disabledOpacity
        }
    }
}
