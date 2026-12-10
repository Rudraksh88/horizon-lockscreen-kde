#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// A user's picture in a circle (Avatar): the texture, already cropped square,
// inside an exact circle whose edge is antialiased from its distance, a
// device pixel wide, so it stays smooth at any scale. The circle shows the
// middle `zoom` of the square: pictures often end in a border or a stray strip
// of something at their edges, which the circle's rim would trace. The quad
// is padded by `padding` past the circle: a quad ending at the circle would
// drop the antialiased edge where its side lands on a fractional pixel,
// leaving a straight cut.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float zoom;
    float padding;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 inner = itemSize - 2.0 * padding;
    vec2 p = qt_TexCoord0 * itemSize - padding;
    float radius = 0.5 * min(inner.x, inner.y);
    float d = length(p - 0.5 * inner) - radius;
    // Coverage across the edge, one device pixel wide.
    float w = max(fwidth(d), 1e-4);
    float c = clamp(0.5 - d / w, 0.0, 1.0);
    fragColor = texture(source, 0.5 + (p / inner - 0.5) * zoom) * c * qt_Opacity;
}
