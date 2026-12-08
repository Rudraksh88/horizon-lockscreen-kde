#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// Glyphs of liquid glass. `mask` is the text's coverage and `field` a Gaussian
// blur of it with deviation `sigma`, from which each pixel's signed distance to
// the glyph outline follows; `fine`, a narrower one with `sigmaFine`, places
// the rim. The glass is flat on top and rounds off over
// `bevel` at the outline. Its slope bends the backdrop, with a little dispersion,
// and shapes the light: a specular rim composited like SwiftUI's plusLighter,
// and a dark outline outside the glyph like plusDarker, which fades where the
// rim catches the light.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 effectSize;
    vec2 windowSize;
    float sigma;
    float sigmaFine;
    float bevel;
    float refraction;
    float dispersion;
    float blur;
    float lift;
    float saturation;
    float rim;
    float outline;
    float flipY;
    float shift;
    // A vertical fade across the glyphs, for the clock's digit wipe: alpha
    // rises from 0 at y = rampFrom to 1 at y = rampTo, as smootherstep rises,
    // in logical pixels from the top of the glyphs' text box. `rampOn` 0
    // leaves the glyphs opaque.
    float rampOn;
    float rampFrom;
    float rampTo;
    // How far below this item's top the glyphs' text box starts.
    float rampOrigin;
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D clear;
layout(binding = 3) uniform sampler2D mask;
layout(binding = 4) uniform sampler2D field;
layout(binding = 5) uniform sampler2D fine;

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it.
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

// The inverse error function (Giles, 2010), in single precision.
float erfinv(float x) {
    float w = -log((1.0 - x) * (1.0 + x));
    float p;
    if (w < 5.0) {
        w -= 2.5;
        p = 2.81022636e-08;
        p = 3.43273939e-07 + p * w;
        p = -3.5233877e-06 + p * w;
        p = -4.39150654e-06 + p * w;
        p = 0.00021858087 + p * w;
        p = -0.00125372503 + p * w;
        p = -0.00417768164 + p * w;
        p = 0.246640727 + p * w;
        p = 1.50140941 + p * w;
    } else {
        w = sqrt(w) - 3.0;
        p = -0.000200214257;
        p = 0.000100950558 + p * w;
        p = 0.00134934322 + p * w;
        p = -0.00367342844 + p * w;
        p = 0.00573950773 + p * w;
        p = -0.0076224613 + p * w;
        p = 0.00943887047 + p * w;
        p = 1.00167406 + p * w;
        p = 2.83297682 + p * w;
    }
    return p * x;
}

// Signed distance to the outline, positive inside, in logical pixels. A
// Gaussian-blurred straight edge is the normal distribution's CDF of the
// distance, so its inverse recovers the distance within about 3 sigma.
float distanceAt(vec2 at) {
    float f = clamp(texture(field, at).a, 1e-4, 1.0 - 1e-4);
    return sigma * 1.41421356 * erfinv(2.0 * f - 1.0);
}
float fineDistanceAt(vec2 at) {
    float f = clamp(texture(fine, at).a, 1e-4, 1.0 - 1e-4);
    return sigmaFine * 1.41421356 * erfinv(2.0 * f - 1.0);
}

// The outline's outward normal by the fine field, which rises into the glyph,
// from its differences half a logical pixel either side.
vec2 fineNormalAt(vec2 at) {
    vec2 x = vec2(0.5, 0.0) / effectSize;
    vec2 y = vec2(0.0, 0.5) / effectSize;
    vec2 rise = vec2(texture(fine, at + x).a - texture(fine, at - x).a, texture(fine, at + y).a - texture(fine, at - y).a);
    return length(rise) > 1e-5 ? -normalize(rise) : vec2(0.0);
}

// The digit wipe's opacity at `y`: smootherstep, whose slope eases to nothing
// at both ends, so the fade has no visible edge; dithered by a device pixel's
// interleaved gradient noise against 8-bit banding over a long ramp.
float rampAt(float y, vec2 device) {
    if (rampOn < 0.5) return 1.0;
    float t = clamp((y - rampFrom) / (rampTo - rampFrom), 0.0, 1.0);
    float fade = t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
    float noise = fract(52.9829189 * fract(dot(device, vec2(0.06711056, 0.00583715))));
    return clamp(fade + (noise - 0.5) / 255.0, 0.0, 1.0);
}

vec3 backdrop(sampler2D image, vec2 window, vec2 offset) {
    // Dispersion: red bends least and blue most.
    return vec3(texture(image, backdropAt(window + offset * (1.0 - dispersion))).r,
                texture(image, backdropAt(window + offset)).g,
                texture(image, backdropAt(window + offset * (1.0 + dispersion))).b);
}

void main() {
    // Device pixels per logical pixel, from how fast the texture coordinate changes.
    float dpr = 1.0 / max(abs(dFdx(qt_TexCoord0.x)) * effectSize.x, 1e-4);
    float hairline = 1.0 / dpr;
    vec2 window = gl_FragCoord.xy / dpr;
    if (flipY > 0.5) window.y = windowSize.y - window.y;

    float coverage = texture(mask, qt_TexCoord0).a;
    // Far outside the glyphs, the field has fallen to nothing.
    if (coverage <= 0.0 && texture(field, qt_TexCoord0).a < 1e-3) {
        fragColor = vec4(0.0);
        return;
    }
    float d = distanceAt(qt_TexCoord0);

    // The outline's normal, pointing out of the glyph, and how steep the glass
    // is here: flat on top, and steepest at the outline. Across a stroke thinner
    // than the bevel, the distance peaks at its spine, where the glass is flat.
    vec2 across = vec2(1.0, 0.0);
    vec2 grad = vec2(distanceAt(qt_TexCoord0 + across.xy / effectSize) - distanceAt(qt_TexCoord0 - across.xy / effectSize),
                     distanceAt(qt_TexCoord0 + across.yx / effectSize) - distanceAt(qt_TexCoord0 - across.yx / effectSize)) * 0.5;
    float along = length(grad);
    vec2 normal = along > 1e-4 ? -grad / along : vec2(0.0);
    float t = clamp(d / max(bevel, 1e-3), 0.0, 1.0);
    float slope = (1.0 - t) * (1.0 - t) * min(along, 1.0);

    vec2 light = normalize(vec2(-0.45, -0.89));

    // The body: the backdrop beneath, frosted, and bent at the rim to show what
    // lies just beyond the glyph.
    vec2 offset = normal * refraction * slope;
    // Frost blurs less through the steep rim, so what it bends stays legible.
    vec3 body = mix(backdrop(clear, window, offset), backdrop(source, window, offset), blur * (1.0 - 0.75 * slope));
    // Vibrancy: the backdrop's colours, saturated as a blur material saturates
    // them, and the light the glass gathers, a little more toward the top,
    // added as SwiftUI's plusLighter adds it: min(1, backdrop + light). The
    // colours then tint the brightening rather than wash out in it.
    body = clamp(mix(vec3(dot(body, vec3(0.2126, 0.7152, 0.0722))), body, saturation), 0.0, 1.0);
    body = min(body + lift * (0.8 + 0.4 * (1.0 - qt_TexCoord0.y)), 1.0);
    // Seen through the steep rim, the glass is thicker and a little darker.
    body *= 1.0 - 0.16 * slope;

    // The specular rim: a stroke inside the outline, a hairline all round that
    // widens where the outline faces the light, and less on the opposite side.
    // It follows the fine field, whose direction holds along a flat cap until a
    // pixel or two from its corners, and turns smoothly through them, so the rim
    // tapers around a corner or a point into the next edge; the coarse field's
    // direction turns across all of a cap.
    // No direction at the spine of a stroke the rim reaches across: no glint
    // there. The fine field's slope tells the spine; the coarse one's also
    // flattens toward the point where two curves meet, and would stop the rim
    // short of it.
    vec2 x = vec2(0.5, 0.0) / effectSize;
    vec2 y = vec2(0.0, 0.5) / effectSize;
    float rimD = fineDistanceAt(qt_TexCoord0);
    float rimAlong = length(vec2(fineDistanceAt(qt_TexCoord0 + x) - fineDistanceAt(qt_TexCoord0 - x),
                                 fineDistanceAt(qt_TexCoord0 + y) - fineDistanceAt(qt_TexCoord0 - y)));
    float facing = dot(fineNormalAt(qt_TexCoord0), light);
    float glint = (pow(max(facing, 0.0), 2.0) + 0.6 * pow(max(-facing, 0.0), 2.5)) * smoothstep(0.25, 0.6, rimAlong);
    float width = 0.8 * hairline + bevel * 0.6 * glint;
    float specular = rim * (0.2 + 0.8 * glint) * (1.0 - smoothstep(0.0, width, max(rimD, 0.0))) * coverage;

    // The dark outline: a stroke a device pixel and a half wide around the glyph,
    // the coverage dilated by a disc, which fades out where the rim is bright.
    // The distance above runs short in the crooks of joins; a dilation cannot.
    float darken = 0.0;
    if (outline > 0.0 && coverage < 1.0) {
        float dilated = coverage;
        vec2 reachOut = vec2(1.5 * hairline) / effectSize;
        for (int i = 0; i < 12; ++i) {
            float angle = float(i) * 0.52359878;
            vec2 toward = vec2(cos(angle), sin(angle)) * reachOut;
            dilated = max(dilated, max(texture(mask, qt_TexCoord0 + toward).a, texture(mask, qt_TexCoord0 + 0.5 * toward).a));
        }
        darken = outline * dilated * (1.0 - coverage) * (1.0 - smoothstep(0.15, 0.6, glint));
    }

    // Composite as premultiplied colour over the scene: the result on screen is
    // color + scene * (1 - alpha). The body is an ordinary layer.
    vec3 color = body * coverage;
    float alpha = coverage;
    // plusDarker: result = max(0, scene - darken). Subtracting takes a known
    // scene: the clear backdrop here stands for it. Eating a share of the scene
    // and adding back the estimate subtracts exactly where the estimate holds,
    // and never brightens where it does not.
    if (darken > 0.0) {
        vec3 scene = texture(clear, backdropAt(window)).rgb;
        float take = clamp(darken / max(dot(scene, vec3(0.2126, 0.7152, 0.0722)), 1e-3), 0.0, 1.0) * (1.0 - alpha);
        color = max(color + take * scene - darken, 0.0);
        alpha += take;
    }
    // plusLighter: result = min(1, scene + specular). Colour without coverage adds.
    color += vec3(specular);

    fragColor = vec4(color, alpha) * qt_Opacity * rampAt(qt_TexCoord0.y * effectSize.y - rampOrigin, gl_FragCoord.xy);
}
