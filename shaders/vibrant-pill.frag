#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// A capsule in the Surfboard grid's subdued vibrancy (svelte-dock
// stacks/native/vibrant.frag), on the password field's squircle outline: the
// footer buttons' hover. That grid's white label effect turns a fill of alpha
// a into grey 15.4 a at alpha a: light added to the backdrop rather than paint
// over it. Output the same premultiplied pair directly: `lift` is the added
// light and the alpha follows from the ratio. The quad is padded by `padding`
// so the antialiased edge is not clipped.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 pillSize;
    float padding;
    float cornerExponent;
    float lift;
    // The corners' radius: a capsule when it reaches half the height.
    float radius;
};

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

void main() {
    vec2 full = pillSize + 2.0 * padding;
    vec2 p = qt_TexCoord0 * full - full * 0.5;
    float c = coverage(capsuleDistance(p, pillSize * 0.5));
    fragColor = vec4(vec3(lift), lift / 15.4) * c * qt_Opacity;
}
