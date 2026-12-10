#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// The line under the password field, masked to its box with the box's top and
// bottom edges feathered (HorizonGreeter.qml, messageLine): as a line rises
// out of the box, or into it from below, it fades through the edge rather than
// being cut by it. The box holds still while the line moves by `offsetY`;
// inside it the line is untouched, and over `feather` px past either edge it
// fades out.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    // How far the line is below its place in the box, in px.
    float offsetY;
    float feather;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 colour = texture(source, qt_TexCoord0);
    // Where this point of the line is in the box.
    float y = qt_TexCoord0.y * itemSize.y + offsetY;
    float shown = smoothstep(-feather, 0.0, y) * (1.0 - smoothstep(itemSize.y, itemSize.y + feather, y));
    fragColor = colour * shown * qt_Opacity;
}
