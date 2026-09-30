#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// Glyphs of liquid glass. `mask` is the text's coverage and `bevel` a blurred
// copy of it, which gives each stroke a rounded profile: its slope bends the
// backdrop and catches the light at the rims.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 effectSize;
    vec2 windowSize;
    float refraction;
    float clarity;
    float lift;
    float rim;
    float shadow;
    float flipY;
    float shift;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D clear;
layout(binding = 3) uniform sampler2D mask;
layout(binding = 4) uniform sampler2D bevel;

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it.
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

void main() {
    float dpr = 1.0 / max(abs(dFdx(qt_TexCoord0.x)) * effectSize.x, 1e-4);
    vec2 window = gl_FragCoord.xy / dpr;
    if (flipY > 0.5) window.y = windowSize.y - window.y;

    float coverage = texture(mask, qt_TexCoord0).a;
    // A soft shadow under the strokes keeps them legible on bright wallpapers.
    float shade = shadow * texture(bevel, qt_TexCoord0 - vec2(0.0, 4.0) / effectSize).a * (1.0 - coverage);
    if (coverage <= 0.0) {
        fragColor = vec4(0.0, 0.0, 0.0, shade) * qt_Opacity;
        return;
    }

    vec2 texel = 1.0 / effectSize;
    float height = texture(bevel, qt_TexCoord0).a;
    vec2 gradient = vec2(texture(bevel, qt_TexCoord0 + vec2(texel.x, 0.0)).a - texture(bevel, qt_TexCoord0 - vec2(texel.x, 0.0)).a,
                         texture(bevel, qt_TexCoord0 + vec2(0.0, texel.y)).a - texture(bevel, qt_TexCoord0 - vec2(0.0, texel.y)).a);
    // The blurred mask rises toward the middle of a stroke; its normal points out.
    vec2 normal = length(gradient) > 1e-5 ? -normalize(gradient) : vec2(0.0);
    float edge = 1.0 - clamp((height - 0.5) * 2.2, 0.0, 1.0);
    float lens = edge * edge;

    // The rim shows the backdrop just beyond the stroke, with slight dispersion.
    vec2 offset = normal * refraction * lens;
    vec2 red = backdropAt(window + offset);
    vec2 green = backdropAt(window + offset * 1.1);
    vec2 blue = backdropAt(window + offset * 1.2);
    vec3 frosted = vec3(texture(source, red).r, texture(source, green).g, texture(source, blue).b);
    vec3 clean = vec3(texture(clear, red).r, texture(clear, green).g, texture(clear, blue).b);
    vec3 color = mix(frosted, clean, clarity);

    // Glass gathers light, a little more toward the top.
    color = 1.0 - (1.0 - color) * (1.0 - lift * (0.75 + 0.5 * (1.0 - qt_TexCoord0.y)));
    vec2 light = normalize(vec2(-0.45, -0.89));
    float facing = dot(normal, light);
    // The stroke's thickness darkens its inner rim away from the light.
    color *= 1.0 - 0.14 * lens * max(-facing, 0.0);
    // A thin bright rim all round, a broad glint on the lit edges, and a weaker one opposite.
    float line = 1.0 - smoothstep(0.5, 0.58, height);
    float glint = lens * pow(max(facing, 0.0), 2.0);
    float back = lens * pow(max(-facing, 0.0), 3.0);
    color += rim * (0.6 * line * (0.45 + 0.55 * abs(facing)) + 0.5 * glint + 0.22 * back);

    fragColor = (vec4(color, 1.0) * coverage + vec4(0.0, 0.0, 0.0, shade)) * qt_Opacity;
}
