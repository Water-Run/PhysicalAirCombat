// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Readout on the equivalent barrel. The mesh's local -Z points upwards
// after the quarter turn in store_cutaway.gd.
uniform float radius_m = 1.0;
uniform float surface = 0.0;
varying float elevation;
void vertex() {
    elevation = -VERTEX.z / radius_m;
}
void fragment() {
    float aa = max(fwidth(elevation), 0.002);
    float wet = 1.0 - smoothstep(surface - aa, surface + aa, elevation);
    float rim = 1.0 - smoothstep(0.008, 0.008 + aa, abs(elevation - surface));
    if (abs(surface) >= 1.0) {
        rim = 0.0;
        wet = step(0.0, surface);
    }
    vec3 colour = mix(vec3(0.052, 0.075, 0.104), vec3(0.009, 0.217, 0.252), wet);
    ALBEDO = mix(colour, vec3(0.51, 1.0, 0.89), rim);
    EMISSION = colour * 0.22 + vec3(0.2, 0.7, 0.56) * rim;
    ROUGHNESS = mix(0.61, 0.32, wet);
    METALLIC = mix(0.45, 0.20, wet);
}
