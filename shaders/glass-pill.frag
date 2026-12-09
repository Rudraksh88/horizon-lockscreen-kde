#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// The menu bar's pill (TrayPill) as frosted glass: on the squircle capsule of
// vibrant-pill.frag, the greeter's blurred, saturated backdrop instead of the
// sharp wallpaper, lighter or darker than it by a set step of perceived
// lightness (CIE L*), keeping its hue. The steps were tuned by eye across a
// range of wallpapers: a rise of 13.5 over black easing to 10 from L* 30 up;
// a fall of 12 instead where the backdrop is light, from L* 71 to 80 under
// light glyphs and from 92 to 97 under dark ones, so the glyphs above it keep
// their contrast. The backdrop is the texture the greeter already blurs for
// its vibrancy, so the glass costs no blur of its own. The quad is padded by
// `padding` so the antialiased edge is not clipped.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 pillSize;
    float padding;
    float cornerExponent;
    // The corners' radius: a capsule when it reaches half the height.
    float radius;
    vec2 windowSize;
    float devicePixelRatio;
    float flipY;
    float shift;
    // The menu bar, in window coordinates: the glyphs judge the backdrop
    // across it (vibrant-text.frag), and the pill follows their choice.
    vec4 probe;
    // How strongly it stands apart: 1 under an open menu, less for focus.
    float strength;
};
layout(binding = 1) uniform sampler2D scene;

const vec3 luma = vec3(0.2126, 0.7152, 0.0722);

float capsuleDistance(vec2 p, vec2 halfSize) {
    float r = min(radius, min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - halfSize + r;
    vec2 outside = max(q, vec2(0.0));
    float corner = pow(pow(outside.x, cornerExponent) + pow(outside.y, cornerExponent), 1.0 / cornerExponent);
    return corner + min(max(q.x, q.y), 0.0) - r;
}

// Straight-edge pixel coverage of distance < 0.
float coverage(float distance) {
    vec2 slope = abs(vec2(dFdx(distance), dFdy(distance)));
    float major = max(max(slope.x, slope.y), 0.00001);
    float minor = min(slope.x, slope.y);
    float x = abs(distance);
    float tail;
    if (x >= 0.5 * (major + minor)) {
        tail = 0.0;
    } else if (x <= 0.5 * (major - minor)) {
        tail = 0.5 - x / major;
    } else {
        float edge = 0.5 * (major + minor) - x;
        tail = edge * edge / (2.0 * major * max(minor, 0.00001));
    }
    return distance < 0.0 ? 1.0 - tail : tail;
}

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it (vibrant-text.frag).
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

vec3 toLinear(vec3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c)); }
vec3 fromLinear(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}
// CIE L* from relative luminance, and back.
float lightness(float Y) { return Y > 0.008856 ? 116.0 * pow(Y, 1.0 / 3.0) - 16.0 : 903.3 * Y; }
float luminance(float L) { return L > 8.0 ? pow((L + 16.0) / 116.0, 3.0) : L / 903.3; }

// A colour brought to a luminance, keeping its hue: scaled, what scaling
// cannot reach (from black) added as grey, and anything past white drawn in
// toward grey at the same luminance.
vec3 atLuminance(vec3 linear, float target) {
    vec3 c = linear * min(target / max(dot(linear, luma), 1e-5), 3.0);
    c += vec3(max(target - dot(c, luma), 0.0));
    float top = max(max(c.r, c.g), c.b);
    if (top > 1.0) c = mix(vec3(target), c, (1.0 - target) / max(top - target, 1e-5));
    return c;
}

void main() {
    vec2 full = pillSize + 2.0 * padding;
    vec2 p = qt_TexCoord0 * full - full * 0.5;
    float c = coverage(capsuleDistance(p, pillSize * 0.5));
    // The window position from the fragment's, by the window's ratio: the
    // pill swells as it moves, so its own texture coordinates would not do.
    vec2 window = gl_FragCoord.xy / devicePixelRatio;
    if (flipY > 0.5) window.y = windowSize.y - window.y;

    // Whether the glyphs above it are dark: the same average across the bar,
    // over the wallpaper at rest, and the same switch, as vibrant-text.frag
    // makes.
    float average = 0.0;
    for (int j = 0; j < 3; ++j) {
        for (int i = 0; i < 8; ++i) {
            vec2 at = probe.xy + probe.zw * vec2((float(i) + 0.5) / 8.0, (float(j) + 0.5) / 3.0);
            average += dot(texture(scene, at / windowSize).rgb, luma);
        }
    }
    float darkGlyphs = average / 24.0 < 0.65 ? 0.0 : 1.0;

    vec3 behind = toLinear(texture(scene, backdropAt(window)).rgb);
    float L = lightness(dot(behind, luma));
    float rise = mix(13.5, 10.0, clamp(L / 30.0, 0.0, 1.0)) * strength;
    vec3 up = atLuminance(behind, luminance(min(L + rise, 100.0)));
    vec3 down = atLuminance(behind, luminance(max(L - 12.0 * strength, 0.0)));
    float fall = mix(smoothstep(71.0, 80.0, L), smoothstep(92.0, 97.0, L), darkGlyphs);
    vec3 glass = fromLinear(mix(up, down, fall));
    fragColor = vec4(glass, 1.0) * c * qt_Opacity;
}
