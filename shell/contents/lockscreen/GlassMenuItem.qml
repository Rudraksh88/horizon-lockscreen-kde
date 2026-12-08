// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Templates as T

// A GlassMenu row, laid out as the desktop's Kvantum menus lay out theirs: a
// check column, the text, and room at the right for `trailing`, a small item
// such as a Wi-Fi network's lock and signal. A heading is a bold, inactive
// row, an info row an inactive one in the ordinary text colour, and a
// separator row the theme's line. Rows hide with `shown`, taking no room.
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
    // Inactive text, the disabled rows' and the info rows', is vibrant: light
    // added to the glass (plus-lighter), as the desktop's Kvantum menus draw it.
    readonly property bool vibrantText: !separator && !heading && (info || !enabled)
        && GraphicsInfo.api !== GraphicsInfo.Software
    // Shown at the right of the row, if set.
    property Component trailing: null
    // Kvantum's row: the check column, then the text, at these insets. As in a
    // QMenu, the column is there only when some row can be checked, and a
    // heading never keeps it.
    readonly property real checkColumn: 22
    readonly property bool keepsCheckColumn: !heading && !bold && menu !== null && (menu as GlassMenu).checkColumn
    readonly property real textInset: keepsCheckColumn ? 41 : 20
    readonly property real trailingInset: 16
    // The highlight's inset from the menu's edge: the frame's margin and the
    // theme's own, the same each way for the first and last rows, so its
    // corners are concentric with the body's.
    readonly property real highlightInset: KvantumStyle.frameInset + KvantumStyle.highlightMargin

    visible: shown
    implicitWidth: separator ? 120 : textInset + label.implicitWidth + rightPadding
    implicitHeight: !shown ? 0 : separator ? KvantumStyle.separatorHeight : Math.round(label.implicitHeight + 2 * KvantumStyle.itemPadding)
    leftPadding: textInset
    rightPadding: (trailing ? trailingLoader.width + 12 : 0) + 28
    font: heading || bold ? Qt.font({ family: KvantumStyle.font.family, pixelSize: KvantumStyle.font.pixelSize, weight: Font.Bold }) : KvantumStyle.font
    enabled: !heading && !info && !separator
    hoverEnabled: true

    contentItem: Text {
        id: label
        visible: !row.separator
        text: row.text
        font: row.font
        color: row.vibrantText ? "white" : row.heading || row.info ? KvantumStyle.text : !row.enabled ? KvantumStyle.disabledText : row.highlighted ? KvantumStyle.focusText : KvantumStyle.text
        opacity: row.vibrantText ? 1 : row.info ? 0.7 : row.enabled || row.heading ? 1 : KvantumStyle.disabledOpacity
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        layer.enabled: row.vibrantText
        layer.smooth: true
        layer.effect: PlusLighter {
            // Info at the strength of secondary text; disabled at the theme's
            // disabled text alpha over its disabled opacity.
            intensity: row.info ? 0.62 : Math.min(1, KvantumStyle.disabledText.a / KvantumStyle.disabledOpacity * 0.75)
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
        Loader {
            id: trailingLoader
            anchors { right: parent.right; rightMargin: row.trailingInset; verticalCenter: parent.verticalCenter }
            sourceComponent: row.trailing
            opacity: row.enabled ? 1 : KvantumStyle.disabledOpacity
        }
    }
}
