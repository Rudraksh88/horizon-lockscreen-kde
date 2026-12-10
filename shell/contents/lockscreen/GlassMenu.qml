// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T

// A Qt Quick Controls menu drawn as the desktop's Kvantum theme draws its
// QMenus (KvantumStyle): a glass body over the greeter's blurred backdrop, its
// shadow, and rows of the theme's font, highlight and separators. It stays in
// the greeter's own scene: a lock screen shows no other windows.
T.Menu {
    id: menu
    // The greeter's blurred backdrop, which the glass shows through.
    required property Backdrop backdrop
    // Width at least this, as a QMenu fits its widest row.
    property real minimumWidth: 180
    // How much closer to the left edge the rows' check marks and text sit
    // than the theme sets them.
    property real indent: 0
    // Whether rows keep a column for check marks: as a QMenu, only when one
    // of them can be checked.
    readonly property bool checkColumn: {
        for (let i = 0; i < count; ++i) {
            const row = itemAt(i);
            if (row && row.checkable && row.shown !== false) return true;
        }
        return false;
    }

    popupType: T.Popup.Item
    margins: 8
    padding: 0
    topPadding: KvantumStyle.inset
    bottomPadding: KvantumStyle.inset
    implicitWidth: Math.max(minimumWidth, contentWidth + leftPadding + rightPadding)
    implicitHeight: contentHeight + topPadding + bottomPadding
    font: KvantumStyle.font
    transformOrigin: Item.Top

    delegate: GlassMenuItem {}

    contentItem: ListView {
        id: rows
        // As wide as the widest row asks.
        implicitWidth: {
            let widest = 0;
            for (let i = 0; i < count; ++i) {
                const row = menu.itemAt(i);
                if (row) widest = Math.max(widest, row.implicitWidth);
            }
            return widest;
        }
        implicitHeight: contentHeight
        model: menu.contentModel
        interactive: false
        clip: false
        currentIndex: menu.currentIndex
        boundsBehavior: Flickable.StopAtBounds
        // The pointer leaving the rows takes the highlight with it, as a
        // QMenu's does, and so does a row it cannot choose: a separator, a
        // heading, an info or disabled row, which take no hover themselves.
        // The keys still move it.
        HoverHandler {
            onHoveredChanged: if (!hovered) menu.currentIndex = -1
            onPointChanged: {
                if (!hovered) return;
                const row = rows.itemAt(point.position.x + rows.contentX, point.position.y + rows.contentY);
                if (!row || !row.enabled || row.highlighted === undefined) menu.currentIndex = -1;
            }
        }
    }

    background: Item {
        implicitWidth: menu.minimumWidth
        RectangularShadow {
            anchors.fill: parent
            visible: KvantumStyle.shadowDepth > 0
            offset: Qt.vector2d(KvantumStyle.shadowX, KvantumStyle.shadowY)
            radius: KvantumStyle.radius
            blur: KvantumStyle.shadowDepth * 0.7
            color: KvantumStyle.shadowColor
        }
        GlassCapsule {
            anchors.fill: parent
            backdrop: menu.backdrop
            itemScale: menu.scale
            radius: KvantumStyle.radius
            cornerRatio: KvantumStyle.squircle
            fillColor: KvantumStyle.fill
            deepDepth: KvantumStyle.glass ? KvantumStyle.glowDepth : 0
            deepLight: KvantumStyle.glass ? KvantumStyle.glowLight * KvantumStyle.glassAlpha : 0
            rimDepth: KvantumStyle.glass ? KvantumStyle.rimDepth : 0
            rimLight: KvantumStyle.glass ? KvantumStyle.rimLight * KvantumStyle.glassAlpha : 0
            sideRim: KvantumStyle.glass ? KvantumStyle.sideRim : 0
            outerWidth: KvantumStyle.outlineWidth
            outerOpacity: KvantumStyle.outline.a
        }
    }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.97; to: 1; duration: 180; easing.type: Easing.OutCubic }
        }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 160; easing.type: Easing.InCubic }
    }
}
