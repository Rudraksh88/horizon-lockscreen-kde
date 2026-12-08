#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// One axis of a wide Gaussian blur of the glyph coverage, for GlassText's drop
// shadow. It spans three standard deviations either side in `taps` steps of
// `stride`, in the source's texture coordinates, each no longer than a source
// texel, so that no stroke falls between them. `origin` and `extent` place
// this item's texture coordinates in the source's, and nothing lies outside
// the source. `tint` colours the result, premultiplied.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 stride;
    float taps;
    vec2 origin;
    vec2 extent;
    vec4 tint;
    // The glyphs' digit wipe (glass-text.frag), in logical pixels from the
    // top of the casting glyphs' text box, which lies `rampOrigin` below this
    // item's top; `size` is this item's.
    float rampOn;
    float rampFrom;
    float rampTo;
    float rampOrigin;
    vec2 size;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 at = origin + qt_TexCoord0 * extent;
    float sum = 0.0;
    float total = 0.0;
    for (int i = -64; i <= 64; ++i) {
        float k = float(i);
        if (abs(k) > taps)
            continue;
        float x = 3.0 * k / taps;
        float weight = exp(-0.5 * x * x);
        vec2 tap = at + stride * k;
        float inside = float(tap.x >= 0.0 && tap.x <= 1.0 && tap.y >= 0.0 && tap.y <= 1.0);
        sum += weight * inside * texture(source, tap).a;
        total += weight;
    }
    float fade = 1.0;
    if (rampOn > 0.5) {
        float t = clamp((qt_TexCoord0.y * size.y - rampOrigin - rampFrom) / (rampTo - rampFrom), 0.0, 1.0);
        fade = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
    }
    fragColor = tint * (sum / total) * qt_Opacity * fade;
}
