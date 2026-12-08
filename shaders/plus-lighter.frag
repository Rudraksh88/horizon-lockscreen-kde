#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// plus-lighter, as Core Graphics defines kCGBlendModePlusLighter:
//     R = MIN(1, S + D)
// as a layer effect (macdialog qml/shaders/additive.frag). Qt Quick composites
// premultiplied src-over, dst = src.rgb + dst * (1 - src.a): zero alpha makes
// that a sum, and the render target clamps it. The layer's coverage becomes
// `intensity` of white light added to what lies beneath, so the colour
// beneath tints it.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float intensity;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    float coverage = texture(source, qt_TexCoord0).a;
    fragColor = vec4(vec3(min(coverage * intensity * qt_Opacity, 1.0)), 0.0);
}
