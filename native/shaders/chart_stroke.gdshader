// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode unshaded;
uniform vec4 ink : source_color;
uniform float metres_per_pixel = 1.0;
uniform float weight = 1.0;
uniform bool subpixel_coverage = false;
varying float across;
varying float length_px;
varying float along;
varying float opacity;
void vertex(){
    // Instance X runs from start to end, Y is its unit normal. Expand
    // the sides and caps in pixel space without rebuilding the mesh.
    float inv = max(1e-9, INSTANCE_CUSTOM.x * metres_per_pixel);
    float half_width = weight * .5 + .62;
    across = VERTEX.y * 2.0 * half_width;
    length_px = .5 / inv;
    along = VERTEX.x * 2.0 * (length_px + half_width);
    VERTEX.y = across * metres_per_pixel;
    VERTEX.x += VERTEX.x * 2.0 * half_width * inv;
    // A chain of short segments covers the same pixel many times.
    // Account for their projected length when the chain is zoomed out.
    opacity = INSTANCE_CUSTOM.y * (subpixel_coverage ? min(1.0, length_px * 1.7) : 1.0);
}
void fragment(){
    float d = length(vec2(max(0.0,abs(along)-length_px),across));
    COLOR = vec4(ink.rgb,ink.a*opacity*clamp(.5*weight+.55-d,0.,1.));
}
