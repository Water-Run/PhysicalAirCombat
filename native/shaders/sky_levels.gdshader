// SPDX-License-Identifier: GPL-3.0-or-later
shader_type canvas_item;
render_mode blend_disabled,unshaded;
// The sky for every height and every cover of cloud above it: its light on level
// faces up and down, as the mean of both and half the difference, the same for the
// faces along x and along z, and below those the sky over the ground itself.
// received_light.gdshaderinc reads it for everything that does not stand at
// the height of the aircraft, so none of it depends on where the aircraft is.
// The engine lights the aircraft from the same dome. ambient_light_energy does not
// scale that part, only the even colour mixed into it at night.
#include "res://shaders/sky_colour.gdshaderinc"
#include "res://shaders/skyglow.gdshaderinc"
#include "res://shaders/sky_level.gdshaderinc"
// Colours of the dome in clear air, and under a closed deck.
uniform vec3 clear_horizon=vec3(.523,.674,.79);
uniform vec3 clear_zenith=vec3(.083,.242,.51);
uniform vec3 grey_horizon=vec3(.523,.674,.79);
uniform vec3 grey_zenith=vec3(.083,.242,.51);
// Light of the towns. At night it is part of the ambient light in atmosphere.gd.
uniform float urban=0.;
// Sunlight at the ground, as part of that from a high sun with the same colour.
uniform float sun_gain=1.;
const int RAYS=48;

vec3 linear(vec3 c){return mix(c/12.92,pow(max(vec3(0.),(c+.055)/1.055),vec3(2.4)),step(.04045,c));}

// The sky in a cone about one direction. A cone of a whole half sphere, weighted by
// its area in the plane, is the light on a face.
vec3 falling(vec3 face,float sine,int rays,float height_m,float cover){
    float overhead=1.-smoothstep(reflection_floor,reflection_top,height_m);
    float shade=smoothstep(.4,1.,cover);
    float muted=shade*overhead;
    vec3 low=mix(clear_horizon,grey_horizon,muted);
    vec3 high=mix(clear_zenith,grey_zenith,muted);
    // The land below lies under the clouds.
    vec3 ground=ground_tone*(sun_at(0.)*1.956*sun_gain*(1.-.837*smoothstep(.37,.995,cover))*max(0.,sun_dir.y)
        +mix(mix(clear_horizon,grey_horizon,shade),mix(clear_zenith,grey_zenith,shade),.83));
    vec3 side=normalize(cross(face,abs(face.y)>.5?vec3(1.,0.,0.):vec3(0.,1.,0.)));
    vec3 across=cross(face,side);
    vec3 sum=vec3(0.);
    vec3 towns=vec3(0.);
    for(int i=0;i<rays;++i){
        float r=sine*sqrt((float(i)+.5)/float(rays));
        float turn=float(i)*2.3999632;
        vec3 ray=face*sqrt(1.-r*r)+(side*cos(turn)+across*sin(turn))*r;
        // Waves and panes do not mirror what lies behind them.
        if(sine<1.)ray=normalize(vec3(ray.x,max(.012,ray.y),ray.z));
        vec3 color=air_colour(ray,height_m,low,high);
        if(daylight<1. && i%4==0)towns+=urban_sky(ray,max(0.,height_m),60000.,0.,0.);
        if(sky_rise(ray,height_m)<=.008)color=down_colour(ray,height_m,color,low,ground,land_share);
        sum+=cloud_radiance(ray,color,height_m,cover);
    }
    vec3 total=(sum+towns*4.*(1.-daylight))/float(rays);
    if(sine<1.)return total;
    float energy=mix(.69+.25*moonlight,.886+.092*muted-.08*smoothstep(1300.,12500.,height_m),daylight);
    float bounce=urban*(.68+.32*muted);
    vec3 glow=linear(mix(vec3(64.,78.,105.),vec3(136.,121.,101.),bounce)/255.);
    return mix(glow*energy,total,mix(.69-.27*bounce,1.,daylight));
}

void fragment(){
    vec2 cell=floor(UV*vec2(WIDE,LEVELS+TILE));
    vec3 light=vec3(0.);
    if(cell.y>=LEVELS){
        vec2 at=vec2(mod(cell.x,TILE),cell.y-LEVELS)/(TILE-1.);
        light=falling(square_ray(at),.3,16,0.,floor(cell.x/TILE)/(COVERS-1.));
    }else if(cell.x<6.*COVERS){
        float side=floor(cell.x/COVERS);
        float axis=floor(side*.5);
        vec3 n=vec3(axis==1.?1.:0.,axis==0.?1.:0.,axis==2.?1.:0.);
        float height_m=level_height(cell.y/(LEVELS-1.),reflection_floor,reflection_top);
        float cover=mod(cell.x,COVERS)/(COVERS-1.);
        light=.5*(falling(n,1.,RAYS,height_m,cover)+(mod(side,2.)<.5?1.:-1.)*falling(-n,1.,RAYS,height_m,cover));
    }
    COLOR=vec4(light,1.);
}
