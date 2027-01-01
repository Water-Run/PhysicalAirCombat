// SPDX-License-Identifier: GPL-3.0-or-later
// Sun and sky as they reach one point of the scene. The engine has one sun and
// one sky for everything: those at the height of the aircraft, under the cloud
// around it. Ground, roads, buildings, water and trees stand elsewhere. Seen from
// above an overcast they would lie in full sun, and the whole country would blink
// as the aircraft crosses a small cloud. This gives the sun at the point as a part
// of the one at the aircraft and the light of the sky in full, by the formulas of
// sync() in atmosphere.gd, which sets these values for all shaders at once. In
// previews without an atmosphere the engine's own light stays.
#include "res://shaders/weather_span.gdshaderinc"
#include "res://shaders/sky_level.gdshaderinc"
#include "res://shaders/clear_beam.gdshaderinc"
#include "res://shaders/deck_light.gdshaderinc"
global uniform sampler2D air_climate:filter_linear,repeat_enable;
global uniform sampler2D air_levels:filter_linear,repeat_disable;
global uniform vec4 air_origin; // map position of the scene origin, its height in metres, cover scale
global uniform vec4 air_lamp; // towards the sun or moon, and low_exposure() of the sun, below zero for the moon
global uniform vec4 air_beam; // direct light at the aircraft, and share of the sky light that comes through the clouds
global uniform vec4 air_path; // air mass of molecules and aerosol less one, phase of the showers, 1 if any of this is set
global uniform vec2 air_deck; // loss of light per metre of cloud, and in the overcast of the preset
global uniform vec4 air_clear; // horizon in clear air, and cover at the aircraft
global uniform vec4 air_grey; // horizon under a closed deck, and level of the aircraft
varying vec3 sun_here;
varying vec4 sky_entry; // cover, level against the layer, light through the layer, part of it overhead

// xz in metres from the scene origin, height above the sea.
void receive(vec2 xz,float above_sea,out vec3 sun_part,out vec4 entry){
    if(air_path.w<.5){
        sun_part=vec3(1.);
        entry=vec4(0.,0.,1.,0.);
        return;
    }
    float height_m=max(0.,above_sea);
    bool moon=air_lamp.w<0.;
    vec2 place=air_origin.xy+xz/WX_WIDTH;
    vec4 cell=textureLod(air_climate,place,0.);
    float base=cell.r*5100.;
    float evolution=.87+.13*sin(air_path.z+cell.a*6.2+cell.b*4.7);
    float top=base+max(80.,cell.g*15300.-base)*(.8+.2*evolution);
    float cover=clamp(cell.b*air_origin.w,0.,1.);
    float path=clamp((base-height_m)/max(.12,air_lamp.y),0.,34000.);
    vec4 upwind=textureLod(air_climate,place+air_lamp.xz*path/WX_WIDTH,0.);
    float covered=clamp(upwind.b*air_origin.w,0.,1.);
    float overhead=1.-smoothstep(base,top,height_m);
    float sunshine=mix(1.,(moon?.033:.163)*deck_passed(air_deck,upwind,covered,overhead),smoothstep(.37,.995,covered)*overhead);
    float rise=moon?1.:(1.+.346/1.956*smoothstep(1300.,12500.,height_m))*(1.+air_lamp.w*exp(-height_m/2300.));
    sun_part=clear_beam(air_path.xy,height_m)*rise*sunshine/max(vec3(1e-6),air_beam.rgb);
    entry=vec4(cover,sky_level(height_m,base,top),mix(1.,deck_passed(air_deck,cell,cover,overhead),air_beam.w*smoothstep(.4,1.,cover)*overhead),overhead);
}

vec3 sky_side(float side,vec4 entry){
    return textureLod(air_levels,vec2((side*COVERS+entry.x*(COVERS-1.)+.5)/WIDE,(entry.y*(LEVELS-1.)+.5)/(LEVELS+TILE)),0.).rgb;
}

// Light of the sky on a face with this normal in the axes of the scene. The table has
// the mean of two opposite sides, and half their difference. Under a bright sky over
// dark ground the light follows the cosine, and so does the difference.
vec3 sky_light(vec3 n,vec4 entry){
    vec3 share=n*n;
    vec3 light=share.y*sky_side(0.,entry)+share.x*sky_side(2.,entry)+share.z*sky_side(4.,entry)
        +n.y*sky_side(1.,entry)+n.x*sky_side(3.,entry)+n.z*sky_side(5.,entry);
    return entry.z*max(vec3(0.),light);
}

// What a smooth surface mirrors, blurred as by small waves.
vec3 sky_mirror(vec3 ray,vec4 entry){
    float tile=entry.x*entry.w*(COVERS-1.);
    vec2 at=vec2(0.,LEVELS)+.5+sky_square(ray)*(TILE-1.);
    float below=min(floor(tile),COVERS-2.);
    vec2 size=vec2(WIDE,LEVELS+TILE);
    return entry.z*mix(textureLod(air_levels,(at+vec2(below*TILE,0.))/size,0.).rgb,
        textureLod(air_levels,(at+vec2((below+1.)*TILE,0.))/size,0.).rgb,tile-below);
}

// The engine mixes its own reflection with this by alpha. That one has the clouds
// around the aircraft in it, and stays where the aircraft is near, in the same air.
// On a rough surface a reflection is as blurred as the light on a face, and below
// the horizon there is no more in the dome than the ground.
vec4 sky_reflection(vec3 ray,float roughness,vec4 entry){
    float blurred=max(smoothstep(.25,.6,roughness),1.-smoothstep(-.15,.05,ray.y));
    float near=(1.-smoothstep(.03,.1,abs(entry.y-air_grey.a)))*(1.-smoothstep(.1,.3,abs(entry.x-air_clear.a)));
    vec3 seen=vec3(0.);
    if(blurred<1.)seen=(1.-blurred)*sky_mirror(ray,entry);
    if(blurred>0.)seen+=blurred*sky_light(ray,entry);
    return vec4(seen,1.-near*(1.-blurred));
}

// The sky at the horizon, which leaves and water show.
vec3 horizon_here(vec4 entry){return entry.z*mix(air_clear.rgb,air_grey.rgb,smoothstep(.4,1.,entry.x)*entry.w);}

// For vertex() or fragment(). No function may write a varying in their place.
#define RECEIVE(XZ,HEIGHT) {vec3 sun_part;vec4 entry;receive(XZ,HEIGHT,sun_part,entry);sun_here=sun_part;sky_entry=entry;}
// For the end of fragment().
#define RECEIVE_SKY IRRADIANCE=vec4(sky_light(mat3(INV_VIEW_MATRIX)*NORMAL,sky_entry),air_path.w)
#define RECEIVE_REFLECTION RADIANCE=air_path.w>.5?sky_reflection(mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL),ROUGHNESS,sky_entry):vec4(0.)
