#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// Vibrancy for small type and glyphs on the greeter, as a layer effect: over a
// dark backdrop, the wallpaper's own colours as the date's glass shows them,
// saturated and lightened by `lift` (plusLighter, R = min(1, S + D)); over a
// light one, plusDarker, R = max(0, D + S - 1), light taken from it
// (1 - S = `darken`). Either way the wallpaper's colours tint the item. Each is
// made as a colour and laid over at the coverage, never added or taken past
// what the backdrop holds: past that a blend clips, and an antialiased edge
// clips with it into a hard, oversharpened step. Which of the two is one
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
    float sceneSaturation;
    // Where the probe will rest, from where it is: the choice of light or dark
    // is made for the settled scene, not each frame of the lock's slide.
    vec2 settle;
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

// The backdrop once the wallpaper's drift has settled to rest.
vec2 backdropAtRest(vec2 window) {
    return window / windowSize;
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
    // spacing. Taken where the probe and the wallpaper come to rest, so the
    // choice holds still while the lock slides and the wallpaper drifts in: a
    // wallpaper near the threshold would otherwise flicker between the two.
    const vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    vec2 origin = (probeInWindow > 0.5 ? probe.xy : window - qt_TexCoord0 * itemSize + probe.xy) + settle;
    float average = 0.0;
    for (int j = 0; j < 3; ++j) {
        for (int i = 0; i < 8; ++i) {
            vec2 at = origin + probe.zw * vec2((float(i) + 0.5) / 8.0, (float(j) + 0.5) / 3.0);
            average += dot(texture(scene, backdropAtRest(at)).rgb, luma);
        }
    }
    average /= 24.0;
    // The backdrop behind this fragment: the blurred scene, near enough the
    // wallpaper under a glyph's thin strokes. `behind` has its saturation
    // undone (MultiEffect mixes away from Rec. 601 grey by 1 + saturation),
    // for plusDarker to take from.
    vec3 blurred = texture(scene, backdropAt(window)).rgb;
    float grey = dot(blurred, vec3(0.299, 0.587, 0.114));
    vec3 behind = clamp(mix(vec3(grey), blurred, 1.0 / (1.0 + sceneSaturation)), 0.0, 1.0);
    // Over a dark backdrop, the wallpaper's own colours as the date's glass
    // shows them (glass-text.frag): the blurred scene saturated as a blur
    // material saturates it, then lightened by `lift` as plusLighter adds it.
    // The shader makes that colour and lays it over at the coverage, so an
    // antialiased edge blends evenly into the wallpaper and never clips.
    vec3 body = clamp(mix(vec3(dot(blurred, vec3(0.2126, 0.7152, 0.0722))), blurred, 1.16), 0.0, 1.0);
    body = min(body + lift, 1.0);
    vec4 lighter = vec4(body * coverage, coverage);
    // plusDarker cannot subtract through the scene graph's blending (its
    // source cannot go below zero), so the shader makes the colour it gives,
    // D + S - 1 with D the backdrop, and lays that over at the coverage. Over
    // a backdrop lighter than 0.7 it takes more, in proportion, so the item
    // keeps its contrast on the palest wallpapers instead of fading.
    float take = darken * max(1.0, dot(behind, luma) / 0.7);
    vec4 darker = vec4((behind - min(vec3(take), behind)) * coverage, coverage);
    // A switch, never a blend: both are colours made from the backdrop, and
    // part of each lands near the backdrop's own tone, fading the items on
    // just the wallpapers that sit at the threshold. One choice for all the
    // items sharing a probe leaves no seam to hide.
    vec4 vibrant = average < 0.65 ? lighter : darker;
    // White and grey have no chroma and stay vibrant; colour is drawn as it is
    // (the layer is premultiplied, so the texel is already src-over).
    vec3 straight = texel.rgb / max(texel.a, 1e-4);
    float chroma = max(max(straight.r, straight.g), straight.b) - min(min(straight.r, straight.g), straight.b);
    float own = keepsColour * smoothstep(0.1, 0.25, chroma);
    fragColor = mix(vibrant, texel, own) * qt_Opacity;
}
