#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// A rounded rectangle filled with one colour, its corners the menus' squircle
// (a p-norm of `cornerExponent`): GlassMenu's row highlight, concentric with
// the menu body's corners. The quad is padded by `padding` so the
// antialiased edge is not clipped.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 boxSize;
    float padding;
    float radius;
    float cornerExponent;
    vec4 color;     // premultiplied
};

float boxDistance(vec2 p, vec2 halfSize) {
    float r = min(radius, min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - halfSize + r;
    vec2 outside = max(q, vec2(0.0));
    float corner = pow(pow(outside.x, cornerExponent) + pow(outside.y, cornerExponent), 1.0 / cornerExponent);
    return corner + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    vec2 full = boxSize + 2.0 * padding;
    vec2 p = qt_TexCoord0 * full - full * 0.5;
    float d = boxDistance(p, boxSize * 0.5);
    float aa = max(length(vec2(dFdx(d), dFdy(d))), 1e-4);
    fragColor = color * clamp(0.5 - d / aa, 0.0, 1.0) * qt_Opacity;
}
