#version 140
// SPDX-License-Identifier: GPL-2.0-or-later
// One axis of a Gaussian blur with a deviation of about 1.7 texels: nine taps,
// read in five bilinear fetches. `direction` is one texel along the axis.
uniform sampler2D sampler;
uniform vec2 direction;
in vec2 sourceUv;
out vec4 fragColor;
void main() {
    vec4 color = texture(sampler, sourceUv) * 0.227027;
    color += texture(sampler, sourceUv + direction * 1.384615) * 0.316216;
    color += texture(sampler, sourceUv - direction * 1.384615) * 0.316216;
    color += texture(sampler, sourceUv + direction * 3.230769) * 0.070270;
    color += texture(sampler, sourceUv - direction * 3.230769) * 0.070270;
    fragColor = color;
}
