#version 440
// SPDX-License-Identifier: MIT
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 viewportSize;
} ubuf;
void main() {
    vec2 uv = qt_TexCoord0;
    float x = (uv.x - 0.5) * ubuf.viewportSize.x / max(1.0, ubuf.viewportSize.y);
    float d = uv.y - (0.80 + 0.085 * x * x);
    float halo = exp(-abs(d) * 17.0) * exp(-x * x * 1.5);
    float rim = exp(-abs(d) * 370.0) * exp(-x * x);
    vec3 color = mix(vec3(0.019, 0.031, 0.057), vec3(0.037, 0.057, 0.093), uv.y);
    color += vec3(0.09, 0.16, 0.26) * halo * 0.40;
    color += vec3(0.18, 0.30, 0.46) * rim * 0.35;
    color *= 1.0 - 0.3 * smoothstep(0.0, 0.15, d);
    fragColor = vec4(color, 1) * ubuf.qt_Opacity;
}
