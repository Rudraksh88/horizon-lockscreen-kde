#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// A disc of glass over the greeter's blurred backdrop: the Glass Tray Control
// Center's circular pills (glasstray cc/shaders/glassfield.frag, one shape,
// corner exponent 2), whose light is the Surfboard Grid's bell light
// (svelte-dock stacks/native/tooltippaint.cpp paintBellLight):
//  - the blurred backdrop under a translucent fill;
//  - a deep glow falling off exponentially and a thin rim, added plus-lighter
//    (alpha untouched, so the backdrop's colour stays), in a bell across the
//    disc, masked to the top and bottom; a side rim fading to mid-height;
//  - the light tinted by the hue beneath it (the glass-light skill's
//    lightColour), and dithered so the faint glow has no contour bands;
//  - a plus-darker outer ring, fainter across the top and bottom.
// A circle's distance is exact, so its contours pack evenly and need none of
// the skill's corner evening. No shadow: the pills sit on the wallpaper.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    vec4 disc;          // the disc's square in item coordinates (x, y, w, h)
    float inset;        // the body's distance in from the disc's edge
    vec4 fillColor;     // premultiplied
    float deepDepth;
    float deepLight;
    float rimDepth;
    float rimLight;
    float bellEnds;
    float bellPeak;
    float sideRim;
    float sideRimMiddle;
    float glowFalloffK;
    float lightScale;
    float vibrancy;
    float tintSaturation;
    float outerWidth;
    float outerOpacity;
    float outerCenterStrength;
    float outerCornerReach;
    vec2 windowSize;
    float flipY;
    float shift;
};
layout(binding = 1) uniform sampler2D source;

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it.
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

float coverage(float distance, vec2 slope) {
    vec2 s = abs(slope);
    float major = max(max(s.x, s.y), 0.00001);
    float minor = min(s.x, s.y);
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

float band(float d, float a, float b, vec2 slope) {
    return max(coverage(d + a, slope) - coverage(d + b, slope), 0.0);
}

// exp(-k u), rescaled to run from 1 to 0; linear when k is (almost) zero.
float glowFalloff(float u) {
    if (glowFalloffK < 1e-4) return 1.0 - u;
    float end = exp(-glowFalloffK);
    return (exp(-glowFalloffK * u) - end) / (1.0 - end);
}

// The bands' added light over depths lo .. hi, per unit of depth: each band a
// stroke of width step + 0.5 on its contour.
float bandsAdded(float lo, float hi, float depth, bool exponential) {
    if (depth <= 0.0) return 0.0;
    float steps = max(ceil(depth), 1.0);
    float stepSize = depth / steps;
    float halfWidth = (stepSize + 0.5) * 0.5;
    float sum = 0.0;
    for (int i = 0; i < 64; ++i) {
        if (float(i) >= steps) break;
        float centre = inset + float(i) * stepSize;
        float u = float(i) / steps;
        float shape = exponential ? glowFalloff(u) : 1.0 - u;
        sum += shape * clamp(min(hi, centre + halfWidth) - max(lo, centre - halfWidth), 0.0, hi - lo);
    }
    return sum / (hi - lo);
}

float bellGlow(float depth) {
    if (deepLight <= 0.0) return 0.0;
    float f = depth - 0.5;
    float row = floor(f);
    float a = row < 0.0 ? 0.0 : bandsAdded(row, row + 1.0, deepDepth, true);
    float b = row + 1.0 < 0.0 ? 0.0 : bandsAdded(row + 1.0, row + 2.0, deepDepth, true);
    return deepLight * mix(a, b, f - row);
}

float bellRimLight(float depth, float unit) {
    if (rimLight <= 0.0) return 0.0;
    return rimLight * bandsAdded(depth - 0.5 * unit, depth + 0.5 * unit, rimDepth, false);
}

// A circle has no straight span: the bell runs across its whole width.
float bellAcross(float x) {
    float t = clamp((x - disc.x) / max(disc.z, 1.0), 0.0, 1.0);
    return (bellPeak + bellEnds) * 0.5 + (bellPeak - bellEnds) * 0.5 * cos(6.28318530718 * (t - 0.5));
}

// The painter's vertical mask: 1 at the top, 0 from `fade` to 1 - fade of the
// body height, 1 again at the bottom.
float verticalMask(float y, float bodyBottom, float bandDepth, float radius) {
    float fade = clamp((inset + radius * 0.5 + bandDepth) / max(bodyBottom, 1.0), 0.0, 0.5);
    if (fade <= 0.0) return 0.0;
    float t = y / max(bodyBottom, 1.0);
    return clamp(max(1.0 - t / fade, (t - (1.0 - fade)) / fade), 0.0, 1.0);
}

float ringOpacity(float x, float radius) {
    float centre = outerOpacity * outerCenterStrength;
    float t = clamp((x - disc.x) / max(disc.z, 1.0), 0.0, 1.0);
    float side = clamp((radius * outerCornerReach + outerWidth) / max(disc.z, 1.0), 0.05, 0.25);
    return mix(outerOpacity, centre, clamp(min(t, 1.0 - t) / side, 0.0, 1.0));
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float dither(vec2 pixel) {
    return hash12(pixel) + hash12(pixel + vec2(17.0, 59.0)) - 1.0;
}

// The light's colour: the hue beneath at full brightness, half its lost
// luminance given back, as the glass-light skill's lightColour.
vec3 lightColour(vec3 c) {
    if (vibrancy <= 0.0) return vec3(1.0);
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = max(mix(vec3(luma), c, tintSaturation), 0.0);
    float top = max(max(c.r, c.g), c.b);
    if (top <= 0.0) return vec3(1.0);
    float weight = vibrancy * smoothstep(0.02, 0.12, top);
    vec3 hue = c / top;
    float hueLuma = dot(hue, vec3(0.2126, 0.7152, 0.0722));
    hue *= mix(1.0, 1.0 / max(hueLuma, 0.3), 0.5);
    return mix(vec3(1.0), hue, weight);
}

void main() {
    // Device pixels per logical pixel, from how fast the texture coordinate changes.
    float dpr = 1.0 / max(abs(dFdx(qt_TexCoord0.x)) * itemSize.x, 1e-4);
    vec2 window = gl_FragCoord.xy / dpr;
    if (flipY > 0.5) window.y = windowSize.y - window.y;
    vec3 under = texture(source, backdropAt(window)).rgb;

    vec2 p = qt_TexCoord0 * itemSize;
    float radius = 0.5 * min(disc.z, disc.w);
    float d = length(p - disc.xy - 0.5 * disc.zw) - radius;
    // Derivatives in uniform control flow, before any branching.
    vec2 slope = vec2(dFdx(d), dFdy(d));
    float unit = length(vec2(dFdx(p.x), dFdy(p.x)));
    if (d > 2.0) {
        fragColor = vec4(0.0);
        return;
    }

    float fillCoverage = coverage(d + inset, slope);
    vec4 colour = vec4(under, 1.0) * fillCoverage;
    colour = fillColor * fillCoverage + colour * (1.0 - fillColor.a * fillCoverage);

    float depth = -d;
    if (depth > 0.0 && depth < deepDepth + inset + 2.0 && lightScale > 0.0) {
        float bodyBottom = disc.w - inset;
        float y = p.y - disc.y;
        float t = clamp(y / max(bodyBottom, 1.0), 0.0, 1.0);
        float side = sideRimMiddle + (sideRim - sideRimMiddle) * abs(2.0 * t - 1.0);
        float across = bellAcross(p.x);
        float rimRow = max(verticalMask(y, bodyBottom, rimDepth, radius) * across, side);
        float lit = (bellGlow(depth) * verticalMask(y, bodyBottom, deepDepth, radius) * across
                     + bellRimLight(depth, unit) * rimRow)
            * coverage(d + inset, slope) * lightScale;
        if (lit > 0.0) {
            vec3 code = floor(lit * 255.0 * lightColour(under) + dither(gl_FragCoord.xy) + 0.5);
            colour.rgb = min(colour.rgb + max(code, vec3(0.0)) / 255.0, vec3(1.0));
        }
    }

    // The plus-darker outer ring.
    float ringInset = max(outerWidth, inset);
    float ring = band(d, ringInset - outerWidth * 0.5, ringInset + outerWidth * 0.5, slope) * ringOpacity(p.x, radius);
    colour = colour * (1.0 - ring) + vec4(0.0, 0.0, 0.0, ring);
    fragColor = colour * qt_Opacity;
}
