#version 140
// SPDX-License-Identifier: GPL-2.0-or-later
uniform mat4 modelViewProjectionMatrix;
in vec4 position;
in vec4 texcoord;
out vec2 uv;
out vec2 sourceUv;
void main() {
    gl_Position = modelViewProjectionMatrix * position;
    // GLTexture::render already supplies vertically flipped texture coordinates.
    sourceUv = texcoord.st;
    uv = vec2(texcoord.s, 1.0 - texcoord.t);
}
