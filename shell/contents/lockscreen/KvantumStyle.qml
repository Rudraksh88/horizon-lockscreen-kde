// SPDX-License-Identifier: GPL-2.0-or-later
pragma Singleton
import QtQuick
import QtCore

// The active Kvantum theme's menu style, as the desktop's QMenus draw it,
// for GlassMenu: read from the theme's .kvconfig (Rancho's glass menu keys
// included, as svelte-dock's pointedmenu.h reads them) and KDE's menu font.
// The greeter is a QGuiApplication and cannot host QStyle, so its menus are
// drawn in Qt Quick from these values. Kvantum's defaults stand in for keys a
// theme lacks. A host without the user's configuration (SDDM) points
// `configRoot` at copies.
QtObject {
    id: style
    // A directory holding Kvantum/kvantum.kvconfig, the theme under Kvantum/,
    // and kdeglobals.
    property string configRoot: String(StandardPaths.writableLocation(StandardPaths.GenericConfigLocation)).replace(/^file:\/\//, "")
    readonly property list<string> themeRoots: [configRoot + "/Kvantum", "/usr/share/Kvantum"]

    // The menu body.
    property color fill: "#61222222"
    property color outline: "#40000000"
    property real outlineWidth: 0.8
    property real radius: 15
    property real squircle: 0.757
    // The corners' p-norm exponent for that cubic handle, as GlassCapsule maps it.
    readonly property real cornerExponent: -1 / Math.log2(0.5 + 0.375 * squircle)
    property int inset: 8
    property bool glass: true
    property real glowDepth: 32
    property real glowLight: 0.04
    property real rimDepth: 2
    property real rimLight: 0.16
    property real sideRim: 0.7
    property real glassAlpha: 0.8
    property int shadowDepth: 56
    property real shadowX: 0
    property real shadowY: 10
    property color shadowColor: "#56000000"
    // The rows.
    property real itemPadding: 3.8
    property color highlight: "#1affffff"
    property real highlightRadius: 4
    property bool highlightConcentric: true
    property real highlightMargin: 2.2
    property real highlightVMargin: 0.2
    // The menu frame's side margin ([Menu] frame.left), inside which rows and
    // their highlight sit.
    property real frameInset: 6
    property int separatorHeight: 14
    property real separatorThickness: 1
    property color separatorColor: "#30ffffff"
    property real disabledOpacity: 0.6
    property color text: "#ccffffff"
    property color focusText: "#ccffffff"
    property color disabledText: "#4dffffff"
    // In pixels at KDE's 96 dpi, as the desktop renders the menu font: SDDM's
    // greeter may force another font dpi.
    property font font: Qt.font({ family: "GitLab Sans", pixelSize: 15, weight: 580 })

    // Kvantum's "#RRGGBBAA" as Qt's "#AARRGGBB".
    function colour(value, fallback) {
        if (value === undefined || value === null) return fallback;
        let text = String(Array.isArray(value) ? value.join(",") : value).trim();
        if (/^#[0-9a-f]{8}$/i.test(text)) text = "#" + text.slice(7, 9) + text.slice(1, 7);
        return /^#([0-9a-f]{6}|[0-9a-f]{8})$/i.test(text) ? text : fallback;
    }
    function number(value, fallback, low, high) {
        const n = Number(value);
        return value === undefined || value === "" || !isFinite(n) ? fallback : Math.min(high, Math.max(low, n));
    }
    function truth(value) {
        return value === true || String(value).toLowerCase() === "true";
    }

    property Component reader: Component { Settings {} }
    function open(path: string, category: string): Settings {
        return reader.createObject(style, { location: "file://" + path, category: category }) as Settings;
    }

    function load(): void {
        const selector = open(configRoot + "/Kvantum/kvantum.kvconfig", "General");
        const name = String(selector.value("theme", "") || "");
        selector.destroy();
        const globals = open(configRoot + "/kdeglobals", "General");
        const menuFont = globals.value("menuFont");
        globals.destroy();
        const kde = open(configRoot + "/kdeglobals", "KDE");
        const dark = String(kde.value("widgetStyle", "")).toLowerCase() === "kvantum-dark";
        kde.destroy();
        if (menuFont !== undefined) {
            const parts = Array.isArray(menuFont) ? menuFont : String(menuFont).split(",");
            if (parts.length > 1)
                font = Qt.font({ family: parts[0], pixelSize: Math.round((Number(parts[1]) || 11) * 96 / 72), weight: Number(parts[4]) || 400 });
        }
        if (name.length === 0 || name.indexOf("/") >= 0 || name.endsWith("#")) return;
        // kvantum-dark prefers the theme's dark variant, as Kvantum does.
        const names = dark ? [name + "Dark", name] : [name];
        for (const candidate of names) {
            for (const root of themeRoots) {
                const general = open(root + "/" + candidate + "/" + candidate + ".kvconfig", "General");
                if (general.value("composite") === undefined && general.value("menu_radius") === undefined
                        && general.value("author") === undefined) {
                    general.destroy();
                    continue;
                }
                const frame = open(root + "/" + candidate + "/" + candidate + ".kvconfig", "Menu");
                frameInset = number(frame.value("frame.left"), frameInset, 0, 32);
                frame.destroy();
                apply(general, open(root + "/" + candidate + "/" + candidate + ".kvconfig", "MenuItem"));
                return;
            }
        }
    }

    function apply(general: Settings, item: Settings): void {
        const v = key => general.value(key);
        fill = colour(v("menu_background_color"), fill);
        outline = colour(v("menu_outline_color"), outline);
        outlineWidth = number(v("menu_outline_width"), outlineWidth, 0, 4);
        radius = number(v("menu_radius"), radius, 0, 64);
        squircle = number(v("menu_squircle_k"), 0.5523, 0.5523, 0.95);
        inset = Math.max(4, Math.round(number(v("menu_top_inset"), inset, 0, 32)));
        glass = String(v("menu_outline_style") ?? "").trim().toLowerCase() === "glass";
        glowDepth = number(v("menu_glass_glow_depth"), 30.7, 0, 64);
        glowLight = number(v("menu_glass_glow_light"), 0.04, 0, 1);
        rimDepth = number(v("menu_glass_rim_depth"), 1, 0, 12);
        rimLight = number(v("menu_glass_rim_light"), 0.328, 0, 1);
        sideRim = number(v("menu_glass_side_rim"), 0.35, 0, 1);
        const light = colour(v("menu_glass_color"), "#ffffffff");
        glassAlpha = Qt.color(light).a;
        const composite = truth(v("composite")) && !truth(v("shadowless_popup"));
        shadowDepth = composite ? Math.round(number(v("menu_shadow_depth"), 0, 0, 128)) : 0;
        shadowX = number(v("menu_shadow_x_offset"), 0, -shadowDepth, shadowDepth);
        shadowY = number(v("menu_shadow_y_offset"), 0, -shadowDepth, shadowDepth);
        shadowColor = colour(v("menu_shadow_color"), shadowColor);
        itemPadding = number(v("menu_item_vpadding"), 2, 0, 16);
        highlight = colour(v("menu_highlight_color"), highlight);
        highlightRadius = number(v("menu_highlight_radius"), highlightRadius, 0, 32);
        highlightConcentric = truth(v("menu_highlight_concentric"));
        highlightMargin = number(v("menu_highlight_hmargin"), highlightMargin, 0, 16);
        highlightVMargin = number(v("menu_highlight_vmargin"), highlightVMargin, 0, 16);
        separatorHeight = Math.round(number(v("menu_separator_height"), 10, 2, 32));
        separatorThickness = number(v("menu_separator_thickness"), 1, 0.5, 4);
        separatorColor = colour(v("menu_separator_color"), separatorColor);
        disabledOpacity = number(v("menu_disabled_opacity"), disabledOpacity, 0, 1);
        text = colour(item.value("text.normal.color"), text);
        focusText = colour(item.value("text.focus.color"), text);
        general.destroy();
        item.destroy();
    }

    onConfigRootChanged: load()
    Component.onCompleted: load()
}
