#version 140
// SPDX-License-Identifier: GPL-2.0-or-later
#include "colormanagement.glsl"
uniform sampler2D sampler;
uniform sampler2D blurredSampler;
uniform sampler2D wallpaperSampler;
uniform float wallpaperEnabled;
// Offset and size of the output's crop in wallpaper texture coordinates.
uniform vec4 wallpaperRect;
uniform float progress;
uniform float aspect;
uniform float overlayOpacity;
in vec2 uv;
out vec4 fragColor;

// Matches the greeter's fallback background when there is no still wallpaper.
vec3 horizonBackground(float x) {
    float distance = uv.y - (0.80 + 0.085 * x * x);
    float halo = exp(-abs(distance) * 17.0) * exp(-x * x * 1.5);
    float rim = exp(-abs(distance) * 370.0) * exp(-x * x);
    vec3 background = mix(vec3(0.019, 0.031, 0.057), vec3(0.037, 0.057, 0.093), uv.y);
    background += vec3(0.09, 0.16, 0.26) * halo * 0.40;
    background += vec3(0.18, 0.30, 0.46) * rim * 0.35;
    return background * (1.0 - 0.3 * smoothstep(0.0, 0.15, distance));
}

void main() {
    float p = clamp(progress, 0.0, 1.0);
    float x = (uv.x - 0.5) * aspect;
    // The wallpaper texture's first row is the top of the image.
    vec3 background = wallpaperEnabled > 0.5
        ? texture(wallpaperSampler, wallpaperRect.xy + uv * wallpaperRect.zw).rgb
        : horizonBackground(x);
    vec3 color = background;
    if (p < 1.0) {
        vec2 sampleUv = (uv - 0.5) / mix(1.0, 0.94, p) + 0.5;
        vec2 texUv = vec2(clamp(sampleUv.x, 0.0, 1.0), 1.0 - clamp(sampleUv.y, 0.0, 1.0));
        vec3 desktop = mix(texture(sampler, texUv).rgb, texture(blurredSampler, texUv).rgb, smoothstep(0.0, 0.08, p));
        desktop = mix(desktop, vec3(dot(desktop, vec3(0.2126, 0.7152, 0.0722))), p * 0.35);
        desktop *= 1.0 - p * 0.32;
        float boundary = mix(1.24, -0.38 - 0.15 * aspect * aspect, p) + 0.15 * x * x;
        float arc = 1.0 - smoothstep(boundary - 0.17, boundary + 0.17, uv.y);
        // The receding desktop sits on black. Only the wipe reveals the lock screen.
        vec2 edge = min(sampleUv, 1.0 - sampleUv) / max(fwidth(sampleUv), vec2(1e-6));
        float inside = clamp(min(edge.x, edge.y) + 0.5, 0.0, 1.0);
        color = mix(background, desktop * inside, arc);
    }
    vec4 managed = nitsToDestinationEncoding(sourceEncodingToNitsInDestinationColorspace(vec4(color, 1.0)));
    fragColor = vec4(managed.rgb * overlayOpacity, overlayOpacity);
}
