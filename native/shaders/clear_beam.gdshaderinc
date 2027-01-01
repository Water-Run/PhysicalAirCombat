// SPDX-License-Identifier: GPL-3.0-or-later
// Share of a beam that clear air lets through, as in sky_light.gd. Mass is the air
// mass along it less one, of molecules and of aerosol.
vec3 clear_beam(vec2 mass,float height_m){
    float h=max(0.,height_m);
    return exp(-mass.x*vec3(.047,.092,.192)*exp(-h/8000.)-mass.y*vec3(.036,.044,.056)*exp(-h/1600.));
}
