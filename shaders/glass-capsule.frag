#version 440
// SPDX-License-Identifier: GPL-2.0-or-later
// A capsule, or a rounded rectangle, of the Surfboard dock tooltip's Glass style over the greeter's
// blurred backdrop: the password field, as the Stacks grid draws its search
// field (svelte-dock stacks/native/glassblob.frag, on one capsule, over the
// blur its HeaderBackdrop puts behind the pill). It evaluates what the tooltip
// painter draws, per fragment:
//  - the blurred backdrop and the fill on the outline at `inset`;
//  - each light band as the painter builds it: `steps` strokes of width
//    step + 0.5 on the contours at insets innerEdge + i step, alpha fading
//    inwards, composited over each other on a 1x light map, masked by the
//    vertical top/bottom fade, then scaled up bilinearly and added to the fill
//    colour without alpha (plus-lighter);
//  - the dark outer ring, stroked on the outline, with the horizontal
//    side-to-centre gradient.
// The painter's contours at inset i are the capsule shrunk by i, which are
// exactly the level sets of the capsule's distance function; the cubic corner
// handle k becomes a p-norm exponent with the same 45-degree extent.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    vec4 capsule;       // the capsule's rectangle in item coordinates (x, y, w, h)
    float cornerExponent;
    float inset;
    float innerEdge;
    float bodyRadius;   // the requested radius, as the painter's fade uses it
    vec4 fillColor;     // premultiplied
    float deepDepth;
    float deepLight;
    float rimDepth;
    float rimLight;
    float outerWidth;
    float outerOpacity;
    float outerCenterStrength;
    float outerCornerReach;
    vec2 windowSize;
    // The scale the item is drawn at by its ancestors' animations: the
    // backdrop stays put under it, as a compositor's blur does.
    float itemScale;
    float flipY;
    float shift;
    // The light round the sides, as a share of the rim's, which the vertical
    // mask leaves out: Kvantum's glass menus light their sides too. Zero for
    // the dock's capsule.
    float sideRim;
};
layout(binding = 1) uniform sampler2D source;

// Where a window position finds the backdrop while the wallpaper on screen is
// drifted by `shift`, as KWin's Horizon effect draws it.
vec2 backdropAt(vec2 window) {
    vec2 at = window / windowSize;
    float zoom = 1.0 - 2.0 * abs(shift);
    return vec2(0.5 + (at.x - 0.5) * zoom, 0.5 + (at.y - 0.5) * zoom - shift);
}

// The rounded rectangle's distance: a capsule unless `bodyRadius` is smaller.
float capsuleDistance(vec2 p, vec4 rect) {
    vec2 halfSize = rect.zw * 0.5;
    float radius = min(bodyRadius, min(halfSize.x, halfSize.y));
    vec2 q = abs(p - rect.xy - halfSize) - halfSize + radius;
    vec2 outside = max(q, vec2(0.0));
    float corner = pow(pow(outside.x, cornerExponent) + pow(outside.y, cornerExponent), 1.0 / cornerExponent);
    return corner + min(max(q.x, q.y), 0.0) - radius;
}

// Straight-edge pixel coverage of distance < 0.
float coverage(float distance) {
    vec2 slope = abs(vec2(dFdx(distance), dFdy(distance)));
    float major = max(max(slope.x, slope.y), 0.00001);
    float minor = min(slope.x, slope.y);
    float x = abs(distance);
    float tail;
    if (x >= 0.5 * (major + minor)) {
        tail = 0.0;
    } else if (x <= 0.5 * (major - minor)) {
        tail = 0.5 - x / major;
    } else {
        float edge = 0.5 * (major + minor) - x;
        tail = edge * edge / (2.0 * major * max(minor, 0.00001));
    }
    return distance < 0.0 ? 1.0 - tail : tail;
}

// One 1x light-map row, `row` pixels in from the edge: the band's strokes
// composited over each other, weighted by how much of the row each covers.
float bandRow(float row, float depth, float amount) {
    if (row < 0.0 || depth <= 0.0 || amount <= 0.0) return 0.0;
    float steps = max(ceil(depth), 1.0);
    float stride = depth / steps;
    float halfWidth = (stride + 0.5) * 0.5;
    float alpha = 0.0;
    for (int i = 0; i < 64; ++i) {
        if (float(i) >= steps) break;
        float centre = max(innerEdge + float(i) * stride, inset);
        float cover = clamp(min(row + 1.0, centre + halfWidth) - max(row, centre - halfWidth), 0.0, 1.0);
        float a = amount * (1.0 - float(i) / steps) * cover;
        alpha = a + alpha * (1.0 - a);
    }
    return alpha;
}

// The light map sampled bilinearly `depth` logical pixels in from the edge.
float light(float depth, float bandDepth, float amount) {
    float f = depth - 0.5;
    float row = floor(f);
    return mix(bandRow(row, bandDepth, amount), bandRow(row + 1.0, bandDepth, amount), f - row);
}

// The painter's vertical mask: 1 at the top, 0 from `fade` to 1 - fade of the
// body height, 1 again at the bottom.
float verticalMask(float y, float bodyBottom, float bandDepth) {
    float fade = clamp((innerEdge + bodyRadius * 0.5 + bandDepth) / max(bodyBottom, 1.0), 0.0, 0.5);
    float t = y / max(bodyBottom, 1.0);
    if (fade <= 0.0) return 0.0;
    return clamp(max(1.0 - t / fade, (t - (1.0 - fade)) / fade), 0.0, 1.0);
}

// The outer ring's opacity across the capsule's width.
float ringOpacity(float x, vec4 rect) {
    float t = clamp((x - rect.x) / max(rect.z, 1.0), 0.0, 1.0);
    float side = clamp((bodyRadius * outerCornerReach + outerWidth) / max(rect.z, 1.0), 0.05, 0.25);
    float centre = outerOpacity * outerCenterStrength;
    float edge = min(t, 1.0 - t);
    return mix(outerOpacity, centre, clamp(edge / side, 0.0, 1.0));
}

// Area of the pixel between depths a and b (a < b): a stroke centred on a
// contour.
float band(float d, float a, float b) {
    return max(coverage(d + a) - coverage(d + b), 0.0);
}

void main() {
    // Device pixels per logical pixel, from how fast the texture coordinate
    // changes, less the scale the item is drawn at: scaled, it covers fewer
    // device pixels, and the backdrop would slide with it.
    float dpr = 1.0 / max(abs(dFdx(qt_TexCoord0.x)) * itemSize.x * max(itemScale, 1e-4), 1e-4);
    vec2 window = gl_FragCoord.xy / dpr;
    if (flipY > 0.5) window.y = windowSize.y - window.y;

    vec2 p = qt_TexCoord0 * itemSize;
    float d = capsuleDistance(p, capsule);
    float depth = -d;
    float bodyBottom = capsule.w - inset;
    float y = p.y - capsule.y;

    // The blurred backdrop, then the fill over it, both on the outline at `inset`.
    float fill = coverage(d + inset);
    vec4 colour = vec4(texture(source, backdropAt(window)).rgb, 1.0) * fill;
    colour = fillColor * fill + colour * (1.0 - fillColor.a * fill);
    float rimMask = verticalMask(y, bodyBottom, rimDepth);
    float added = light(depth, deepDepth, deepLight) * verticalMask(y, bodyBottom, deepDepth)
        + light(depth, rimDepth, rimLight) * max(rimMask, sideRim);
    colour.rgb = min(colour.rgb + added * coverage(d + innerEdge), vec3(1.0));

    float ringInset = max(outerWidth, inset);
    float ring = band(d, ringInset - outerWidth * 0.5, ringInset + outerWidth * 0.5) * ringOpacity(p.x, capsule);
    colour = colour * (1.0 - ring) + vec4(0.0, 0.0, 0.0, ring);
    fragColor = colour * qt_Opacity;
}
