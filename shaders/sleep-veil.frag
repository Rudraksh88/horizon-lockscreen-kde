#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// The lock screen's wallpaper as the screen turns off (LockScreen.qml), drawn
// over KDE's own: shrunk about the screen's centre, and swept to black by the
// lock transition's own wipe (kwin/shaders/composite.frag), a soft horizon,
// curved and a third of the screen deep. Going off, black rises under it over
// the wallpaper; waking, the wallpaper rises back under it, as unlocking
// reveals the desktop, so every movement runs upward. Here the wipe runs from
// just below the screen to just past its top corners, so all of it shows.
//
// The rising wipe leaves the top corners showing until it has passed, so the
// shrunk wallpaper cannot sit on black there: its edge would show. It sits on
// a soft blur of itself instead, unshrunk, and fades into it toward its edges:
// where they meet, both show the same colours, so there is no edge to see.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    // How far the wipe has gone, 0 to 1.
    float dark;
    // 1 while waking: the wipe then reveals the wallpaper instead.
    float waking;
    // The wallpaper's scale about the screen's centre, 1 at rest.
    float wallpaperScale;
    // The greeter's parallax drift, in screen heights (LockScreen.qml,
    // WallpaperDrift).
    float wallpaperShift;
    // 0 without a wallpaper to draw: then only the black.
    float textured;
    // The wallpaper texture's size in texels.
    vec2 sourceSize;
};
// The wallpaper as it lies, without its drift, with mipmaps.
layout(binding = 1) uniform sampler2D source;

// A point on the screen as the wallpaper's drift draws it (WallpaperDrift).
vec2 drifted(vec2 at) {
    float zoom = 1.0 - 2.0 * abs(wallpaperShift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - wallpaperShift);
}

// A soft blur: a mipmap level about 24 texels tall, read through the bias
// (ESSL 100 has no explicit level), at four points half a texel of that level
// apart, which smooths the blocks its texels would show.
vec3 blurred(vec2 at) {
    float level = floor(max(0.0, log2(sourceSize.y / 24.0)));
    vec2 spread = 0.5 * exp2(level) / sourceSize;
    return 0.25 * (texture(source, at + vec2(-spread.x, -spread.y), level).rgb
                   + texture(source, at + vec2(spread.x, -spread.y), level).rgb
                   + texture(source, at + vec2(-spread.x, spread.y), level).rgb
                   + texture(source, at + vec2(spread.x, spread.y), level).rgb);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float aspect = itemSize.x / max(itemSize.y, 1.0);
    float x = (uv.x - 0.5) * aspect;
    // How far the wipe has risen.
    float sweep = waking > 0.5 ? 1.0 - dark : dark;
    // From its feather just touching the screen's bottom to just past its
    // top corners, where the curve is lowest.
    float boundary = mix(1.17, -0.17 - 0.0375 * aspect * aspect, sweep) + 0.15 * x * x;
    float above = 1.0 - smoothstep(boundary - 0.17, boundary + 0.17, uv.y);
    // Above the rising wipe going off, below it waking.
    float shown = waking > 0.5 ? 1.0 - above : above;
    if (textured < 0.5) {
        fragColor = vec4(0.0, 0.0, 0.0, 1.0 - shown) * qt_Opacity;
        return;
    }

    // The shrunk wallpaper: the screen as it was, before the drift.
    vec2 at = 0.5 + (uv - 0.5) / wallpaperScale;
    vec3 color = texture(source, clamp(drifted(at), 0.0, 1.0)).rgb;
    // How far inside its edges, in pixels; it fades into the blur over four
    // times as far as it has drawn in from the top and bottom.
    vec2 inside = min(at, 1.0 - at) * itemSize * wallpaperScale;
    float fade = max(1e-4, 2.0 * (1.0 - wallpaperScale) * itemSize.y);
    float keep = smoothstep(0.0, fade, inside.x) * smoothstep(0.0, fade, inside.y);
    if (keep < 1.0) color = mix(blurred(clamp(drifted(uv), 0.0, 1.0)), color, keep);
    // Opaque, over the black: KDE's own copy stays hidden beneath.
    fragColor = vec4(color * shown, 1.0) * qt_Opacity;
}
