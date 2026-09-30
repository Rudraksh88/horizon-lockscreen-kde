#version 140
// SPDX-License-Identifier: GPL-2.0-or-later
#include "colormanagement.glsl"
uniform sampler2D sampler;
// The two blurred levels of the snapshot around the blur wanted, blended by
// `blurMix`; with `lowerSharp`, the snapshot itself stands for the lower one.
uniform sampler2D lowerSampler;
uniform sampler2D upperSampler;
uniform float lowerSharp;
uniform float blurMix;
uniform sampler2D wallpaperSampler;
uniform float wallpaperEnabled;
// Offset and size of the output's crop in wallpaper texture coordinates.
uniform vec4 wallpaperRect;
// 1 at the locked end of the transition, 0 at the desktop end.
uniform float progress;
uniform float unlocking;
// The lock screen's parallax drift, in screen heights; positive is downward.
uniform float wallpaperShift;
uniform float aspect;
uniform float overlayOpacity;
in vec2 uv;
out vec4 fragColor;

// Matches the greeter's fallback background when there is no still wallpaper.
vec3 horizonBackground(vec2 at) {
    float x = (at.x - 0.5) * aspect;
    float distance = at.y - (0.80 + 0.085 * x * x);
    float halo = exp(-abs(distance) * 17.0) * exp(-x * x * 1.5);
    float rim = exp(-abs(distance) * 370.0) * exp(-x * x);
    vec3 background = mix(vec3(0.019, 0.031, 0.057), vec3(0.037, 0.057, 0.093), at.y);
    background += vec3(0.09, 0.16, 0.26) * halo * 0.40;
    background += vec3(0.18, 0.30, 0.46) * rim * 0.35;
    return background * (1.0 - 0.3 * smoothstep(0.0, 0.15, distance));
}

// A cubic B-spline read of a smaller texture, in four bilinear fetches: its
// curves have no corners where the texels were, which bilinear magnification
// shows as a grid.
vec4 bicubic(sampler2D image, vec2 at) {
    vec2 size = vec2(textureSize(image, 0));
    vec2 texel = at * size - 0.5;
    vec2 f = fract(texel);
    texel -= f;
    vec4 x = vec4(1.0, 2.0, 3.0, 4.0) - f.x;
    vec4 y = vec4(1.0, 2.0, 3.0, 4.0) - f.y;
    x = x * x * x;
    y = y * y * y;
    vec4 wx = vec4(x.x, x.y - 4.0 * x.x, x.z - 4.0 * x.y + 6.0 * x.x, 0.0);
    wx.w = 6.0 - wx.x - wx.y - wx.z;
    vec4 wy = vec4(y.x, y.y - 4.0 * y.x, y.z - 4.0 * y.y + 6.0 * y.x, 0.0);
    wy.w = 6.0 - wy.x - wy.y - wy.z;
    vec4 corners = texel.xxyy + vec2(-0.5, 1.5).xyxy;
    vec4 sums = vec4(wx.x + wx.y, wx.z + wx.w, wy.x + wy.y, wy.z + wy.w);
    vec4 taps = (corners + vec4(wx.y, wx.w, wy.y, wy.w) / sums) / size.xxyy;
    float sx = sums.x / (sums.x + sums.y);
    float sy = sums.z / (sums.z + sums.w);
    return mix(mix(texture(image, taps.yw), texture(image, taps.xw), sx),
               mix(texture(image, taps.yz), texture(image, taps.xz), sx), sy);
}

// The lock screen, moved down by `shift` of the screen height and enlarged
// just enough that the image still covers the screen.
vec3 lockScreen(float shift) {
    float zoom = 1.0 - 2.0 * abs(shift);
    vec2 at = vec2(0.5 + (uv.x - 0.5) * zoom, 0.5 + (uv.y - 0.5) * zoom - shift);
    // The wallpaper texture's first row is the top of the image.
    return wallpaperEnabled > 0.5 ? texture(wallpaperSampler, wallpaperRect.xy + at * wallpaperRect.zw).rgb
                                  : horizonBackground(at);
}

void main() {
    float p = clamp(progress, 0.0, 1.0);
    float x = (uv.x - 0.5) * aspect;
    bool unlock = unlocking > 0.5;
    // How far the wipe has risen. It rises when locking and again when unlocking,
    // so every movement runs upward.
    float sweep = unlock ? 1.0 - p : p;
    vec3 background = lockScreen(wallpaperShift);
    vec3 color = background;
    if (p < 1.0) {
        // The desktop drifts up as it recedes, and rises into place as it returns.
        float drop = (unlock ? 0.02 : -0.02) * p * p;
        vec2 sampleUv = (uv - vec2(0.5, 0.5 + drop)) / mix(1.0, 0.94, p) + 0.5;
        vec2 texUv = vec2(clamp(sampleUv.x, 0.0, 1.0), 1.0 - clamp(sampleUv.y, 0.0, 1.0));
        vec3 lower = lowerSharp > 0.5 ? texture(sampler, texUv).rgb : bicubic(lowerSampler, texUv).rgb;
        vec3 desktop = mix(lower, bicubic(upperSampler, texUv).rgb, blurMix);
        desktop = mix(desktop, vec3(dot(desktop, vec3(0.2126, 0.7152, 0.0722))), p * 0.35);
        desktop *= 1.0 - p * 0.32;
        // The desktop sits on black. Only the wipe reveals the lock screen.
        vec2 edge = min(sampleUv, 1.0 - sampleUv) / max(fwidth(sampleUv), vec2(1e-6));
        vec3 stage = desktop * clamp(min(edge.x, edge.y) + 0.5, 0.0, 1.0);
        float boundary = mix(1.24, -0.38 - 0.15 * aspect * aspect, sweep) + 0.15 * x * x;
        float above = 1.0 - smoothstep(boundary - 0.17, boundary + 0.17, uv.y);
        // Below the rising wipe: the lock screen when locking, the desktop when unlocking.
        color = unlock ? mix(stage, background, above) : mix(background, stage, above);
    }
    vec4 managed = nitsToDestinationEncoding(sourceEncodingToNitsInDestinationColorspace(vec4(color, 1.0)));
    fragColor = vec4(managed.rgb * overlayOpacity, overlayOpacity);
}
