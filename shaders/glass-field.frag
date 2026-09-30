#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// One pass of a separable Gaussian blur of the glyph coverage. Two passes, one
// along each axis, give GlassText a field it turns into a signed distance.
// Its 25 taps span three standard deviations either side, so their weights do
// not depend on the deviation; `stride` is a quarter of it, in texture coordinates.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 stride;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float sum = 0.0;
    float total = 0.0;
    for (int i = -12; i <= 12; ++i) {
        float x = float(i) * 0.25;
        float weight = exp(-0.5 * x * x);
        sum += weight * texture(source, qt_TexCoord0 + stride * float(i)).a;
        total += weight;
    }
    fragColor = vec4(sum / total);
}
