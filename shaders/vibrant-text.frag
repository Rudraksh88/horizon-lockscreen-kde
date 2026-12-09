#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// Vibrancy for small type and glyphs on the greeter, as a layer effect: the
// layer's coverage becomes light added to what lies behind it, as SwiftUI's
// plusLighter adds it (scene + lift), so the wallpaper's colours tint it. Over
// a light backdrop it darkens instead: black at `darken` of its coverage, even
// across the backdrop, where plusDarker's greys would turn near black over its
// darker spots and light grey over its lighter ones. Which of the two is one
// choice for a whole set of items, from the backdrop's average brightness
// across `probe`, a rectangle they share, in the item's coordinates or, with
// `probeInWindow`, the window's. With `keepsColour`, coloured pixels are drawn
// as they are, over either: a low battery's red stays red.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    vec2 windowSize;
    float flipY;
    float shift;
    float lift;
    float darken;
    vec4 probe;
    float probeInWindow;
    float keepsColour;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D scene;

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it.
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

void main() {
    // Device pixels per logical pixel, from how fast the texture coordinate changes.
    float dpr = 1.0 / max(abs(dFdx(qt_TexCoord0.x)) * itemSize.x, 1e-4);
    vec2 window = gl_FragCoord.xy / dpr;
    if (flipY > 0.5) window.y = windowSize.y - window.y;

    vec4 texel = texture(source, qt_TexCoord0);
    float coverage = texel.a;
    // The probe on screen, the same from every fragment, and the backdrop's
    // average across it: 8 x 3 points of an image blurred far wider than their
    // spacing.
    const vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    vec2 origin = probeInWindow > 0.5 ? probe.xy : window - qt_TexCoord0 * itemSize + probe.xy;
    float average = 0.0;
    for (int j = 0; j < 3; ++j) {
        for (int i = 0; i < 8; ++i) {
            vec2 at = origin + probe.zw * vec2((float(i) + 0.5) / 8.0, (float(j) + 0.5) / 3.0);
            average += dot(texture(scene, backdropAt(at)).rgb, luma);
        }
    }
    average /= 24.0;
    // Premultiplied over the scene: colour without coverage adds light, and
    // black at an opacity takes it away.
    vec4 lighter = vec4(vec3(lift * coverage), 0.0);
    vec4 darker = vec4(0.0, 0.0, 0.0, clamp(darken * coverage, 0.0, 1.0));
    // Nearly a switch: part way, the added light and the darkening cancel and
    // the items fade, and one choice for all of them leaves no seam to hide.
    vec4 vibrant = mix(lighter, darker, smoothstep(0.64, 0.66, average));
    // White and grey have no chroma and stay vibrant; colour is drawn as it is
    // (the layer is premultiplied, so the texel is already src-over).
    vec3 straight = texel.rgb / max(texel.a, 1e-4);
    float chroma = max(max(straight.r, straight.g), straight.b) - min(min(straight.r, straight.g), straight.b);
    float own = keepsColour * smoothstep(0.1, 0.25, chroma);
    fragColor = mix(vibrant, texel, own) * qt_Opacity;
}
