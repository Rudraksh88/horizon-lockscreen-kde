#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// A rounded pane of liquid glass: the greeter's blurred backdrop, bent outward
// at the rim, lifted, and lit from above. The effect item extends past the
// pane by `margin` on each side to leave room for its soft shadow.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 effectSize;
    vec2 windowSize;
    float margin;
    float radius;
    float bevel;
    float refraction;
    float frost;
    float rim;
    float shadow;
    float flipY;
    float shift;
};
layout(binding = 1) uniform sampler2D source;

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it.
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

float roundedBox(vec2 p, vec2 halfSize, float r) {
    vec2 q = abs(p) - halfSize + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    // Device pixels per logical pixel, from how fast the texture coordinate changes.
    float dpr = 1.0 / max(abs(dFdx(qt_TexCoord0.x)) * effectSize.x, 1e-4);
    vec2 window = gl_FragCoord.xy / dpr;
    if (flipY > 0.5) window.y = windowSize.y - window.y;

    vec2 halfSize = effectSize * 0.5 - margin;
    float r = min(radius, min(halfSize.x, halfSize.y));
    vec2 p = (qt_TexCoord0 - 0.5) * effectSize;
    float d = roundedBox(p, halfSize, r);
    float coverage = clamp(0.5 - d * dpr, 0.0, 1.0);

    // Outside the pane: a faint shadow, a little heavier below.
    float below = roundedBox(p - vec2(0.0, 2.0), halfSize, r);
    float shade = shadow * exp(-max(below, 0.0) / max(margin * 0.35, 1.0)) * (1.0 - coverage);
    if (coverage <= 0.0) {
        fragColor = vec4(0.0, 0.0, 0.0, shade) * qt_Opacity;
        return;
    }

    vec2 gradient = vec2(roundedBox(p + vec2(0.5, 0.0), halfSize, r) - roundedBox(p - vec2(0.5, 0.0), halfSize, r),
                         roundedBox(p + vec2(0.0, 0.5), halfSize, r) - roundedBox(p - vec2(0.0, 0.5), halfSize, r));
    vec2 normal = length(gradient) > 1e-5 ? normalize(gradient) : vec2(0.0);
    float edge = 1.0 - clamp(-d / max(bevel, 1.0), 0.0, 1.0);
    float lens = edge * edge * edge;

    // The curved rim shows the backdrop just beyond the pane, with slight dispersion.
    vec2 offset = normal * refraction * lens;
    vec3 color = vec3(texture(source, backdropAt(window + offset * 1.00)).r,
                      texture(source, backdropAt(window + offset * 1.08)).g,
                      texture(source, backdropAt(window + offset * 1.16)).b);
    color = mix(color, vec3(1.0), frost);

    // Light from above: a bright lit rim, a weaker one opposite, and a soft sheen.
    vec2 light = normalize(vec2(-0.45, -0.89));
    float facing = dot(normal, light);
    float band = 1.0 - smoothstep(0.0, 1.5, -d);
    float lit = band * (0.28 + 0.72 * pow(max(facing, 0.0), 1.5)) + band * 0.40 * pow(max(-facing, 0.0), 2.0);
    float sheen = lens * (0.22 * pow(max(facing, 0.0), 2.0) + 0.08);
    color += rim * (0.70 * lit + sheen);

    vec4 glass = vec4(color, 1.0) * coverage;
    fragColor = (glass + vec4(0.0, 0.0, 0.0, shade)) * qt_Opacity;
}
