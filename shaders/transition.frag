#version 440
// SPDX-License-Identifier: MIT
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 viewportSize;
    float progress;
    float desktopScale;
    float arcEnabled;
} ubuf;
layout(binding = 1) uniform sampler2D source;

void main()
{
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);
    float aspect = ubuf.viewportSize.x / max(1.0, ubuf.viewportSize.y);
    float x = (uv.x - 0.5) * aspect;

    // An analytical horizon: a restrained cold halo above a dark curved surface.
    float horizon = 0.80 + 0.085 * x * x;
    float distance = uv.y - horizon;
    float halo = exp(-abs(distance) * 17.0) * exp(-x * x * 1.5);
    float rim = exp(-abs(distance) * 370.0) * exp(-x * x * 1.0);
    vec3 background = mix(vec3(0.019, 0.031, 0.057), vec3(0.037, 0.057, 0.093), uv.y);
    background += vec3(0.09, 0.16, 0.26) * halo * 0.40;
    background += vec3(0.18, 0.30, 0.46) * rim * 0.35;
    background *= 1.0 - 0.3 * smoothstep(0.0, 0.15, distance);

    float scale = mix(1.0, ubuf.desktopScale, p);
    vec2 sampleUv = (uv - 0.5) / scale + 0.5;
    vec3 desktop = texture(source, clamp(sampleUv, 0.0, 1.0)).rgb;
    desktop = mix(desktop, vec3(dot(desktop, vec3(0.2126, 0.7152, 0.0722))), p * 0.35);
    desktop *= 1.0 - p * 0.32;

    // Soft moving arc hides the desktop from the bottom upwards.
    // Endpoints are exact: no residual desktop texture at p == 1.
    float boundary = mix(1.24, -0.38 - 0.15 * aspect * aspect, p) + 0.15 * x * x;
    float arc = 1.0 - smoothstep(boundary - 0.17, boundary + 0.17, uv.y);
    float fade = 1.0 - smoothstep(0.0, 1.0, p);
    float desktopOpacity = mix(fade, arc * (1.0 - 0.25 * p), ubuf.arcEnabled);
    float inside = step(0.0, sampleUv.x) * step(sampleUv.x, 1.0)
                 * step(0.0, sampleUv.y) * step(sampleUv.y, 1.0);
    vec3 color = mix(background, desktop, desktopOpacity * inside);
    fragColor = vec4(color, 1.0) * ubuf.qt_Opacity;
}
