#version 140
// SPDX-License-Identifier: GPL-2.0-or-later
// Halves an image. Each output texel falls between four input texels a side;
// four bilinear taps three quarters of a texel off its centre weigh them
// 1, 3, 3, 1 on each axis, a tent that keeps fine detail from aliasing.
uniform sampler2D sampler;
// One input texel, in texture coordinates.
uniform vec2 texel;
in vec2 sourceUv;
out vec4 fragColor;
void main() {
    vec2 near = texel * 0.75;
    fragColor = 0.25 * (texture(sampler, sourceUv + vec2(-near.x, -near.y)) + texture(sampler, sourceUv + vec2(near.x, -near.y))
                        + texture(sampler, sourceUv + vec2(-near.x, near.y)) + texture(sampler, sourceUv + vec2(near.x, near.y)));
}
