// SPDX-License-Identifier: GPL-3.0-or-later
// Colour of the sky in one direction, for any height of the observer. The dome
// draws it, and sky_levels.gdshader adds it up for the surfaces that do not
// stand at the height of the aircraft.
uniform vec3 sun_dir = vec3(.68,.55,.476);
uniform vec3 moon_dir=vec3(0.,-1.,0.);
uniform float moonlight=0.;
#include "res://shaders/clear_beam.gdshaderinc"
uniform vec2 sun_mass=vec2(0.);
uniform vec2 moon_mass=vec2(0.);
uniform vec3 zenith=vec3(.083,.242,.51);
uniform vec3 horizon=vec3(.523,.674,.79);
uniform float daylight=1.;
uniform float dusk=0.;
uniform float altitude=0.;
#include "res://shaders/weather_span.gdshaderinc"
uniform sampler2D climate : filter_linear_mipmap,repeat_enable;
uniform vec2 origin_uv;
uniform float haze_depth=.04; // aerosol column above the sea
uniform sampler3D cloud_noise:filter_linear,repeat_enable;
uniform float reflected_cover=0.;
uniform float reflection_floor=2450.;
uniform float reflection_top=4850.;
// Mean reflectance of the land below, and its share of what is there.
uniform vec3 ground_tone=vec3(0.);
uniform float land_share=0.;

vec3 sun_at(float height_m){return vec3(1.,.948,.883)*clear_beam(sun_mass,height_m);}

// The full cloud pass is composited after opaque lighting. Estimate its
// large lobes in the environment probe too, so sunlit cloud decks reflect
// off the undersides of aircraft instead of an empty dark hemisphere.
// With an even cover of zero or more it leaves the map aside and looks at fixed
// places of the noise, so that the mean over many rays is smooth in height.
vec3 cloud_radiance(vec3 ray,vec3 clear_sky,float height_m,float even_cover){
    if(reflected_cover<=.0)return clear_sky;
    float slab=reflection_top-reflection_floor;
    float y=mix(reflection_floor,reflection_top,ray.y<.0?.77:.28);
    float path=(y-height_m)/(abs(ray.y)>.025?ray.y:sign(ray.y+.00001)*.025);
    // How much of the layer is left in this direction. On the way out through the
    // top it thins to nothing, and the light of the sky with it, not at one height.
    float left=clamp((ray.y<.0?height_m-reflection_floor:reflection_top-height_m)/max(slab,1.),0.,1.);
    if(left<=.0)return clear_sky;
    // From within there are no gaps to look through. The side behind the eye
    // decides how far within it is, the one ahead is in what is left.
    float inside=ray.y<.0?1.-smoothstep(reflection_top-max(slab*.35,1.),reflection_top,height_m):
        smoothstep(reflection_floor,reflection_floor+max(slab*.35,1.),height_m);
    float s=clamp(path,90.,58000.);
    vec2 st=origin_uv+ray.xz*s/WX_WIDTH;
    vec3 p=even_cover<0.?vec3(st.x,y/WX_WIDTH,st.y)*WX_GRAIN:ray*3.7;
    vec3 warp=textureLod(cloud_noise,p*.137+vec3(.013,.423,.17),0.).rgb;
    vec4 n=textureLod(cloud_noise,p+.65*(warp-.5),0.);
    float cover=even_cover<0.?clamp(textureLod(climate,st,0.).b*reflected_cover,0.,1.):even_cover;
    float visibility=smoothstep(.796,1.118,.66*n.r+.53*n.g+.56*cover)*sqrt(cover);
    visibility=max(inside*cover,visibility*(1.-.76*smoothstep(29000.,58000.,s)));
    visibility*=(1.-exp(-6.*left))/.99752;
    float phase=.52+.48*max(0.,dot(ray,sun_dir));
    vec3 diffuse=mix(vec3(.134,.194,.285),vec3(.431,.527,.693),smoothstep(-.7,.1,-ray.y));
    vec3 reflected=daylight*(diffuse+sun_at(height_m)*phase*mix(.188,.83,n.g)*smoothstep(-.04,.19,sun_dir.y));
    return mix(clear_sky,reflected+.008*moonlight*clear_beam(moon_mass,height_m),clamp(visibility,0.,1.));
}

// Phase relative to the forward peak. The broad aerosol lobe belongs
// in the radiance cache, whereas the bright disc is a separate light.
float forward_peak(float g,float cosine){
    float w=(1.-g)*(1.-g);
    float ratio=w/(w+2.*g*(1.-cosine));
    return ratio*sqrt(ratio);
}

float sky_rise(vec3 ray,float height_m){return ray.y+.036*sqrt(max(0.,height_m/4130.));}
vec3 air_colour(vec3 ray,float height_m,vec3 low,vec3 high){
    float y=sky_rise(ray,height_m);
    float mu=clamp(dot(ray,sun_dir),-1.,1.);
    float h=pow(clamp(y+.016,.0,1.),.411);
    float mie=pow(max(0.,mu),11.)*.229+pow(max(0.,mu),76.)*.481;
    vec3 color=mix(low,high*(1.-.63*clamp(height_m/25000.,0.,1.)),h);
    color*=1.+.073*mu*mu;
    color+=sun_at(height_m)*(mie+.14*pow(max(mu,0.),4.))*daylight;
    color+=vec3(.6,.179,.046)*exp(-abs(y)*9.3)*dusk*pow(max(0.,.54+.46*mu),3.);
    if(daylight<1.){
        float cosine=clamp(dot(ray,moon_dir),-1.,1.);
        float air=1.-exp(-haze_depth*exp(-max(0.,height_m)/2100.)/max(.085,y));
        float broad=.52*forward_peak(.76,cosine)+1.45*forward_peak(.944,cosine);
        color+=vec3(.54,.72,1.)*clear_beam(moon_mass,height_m)*moonlight*air*broad*(1.-daylight);
    }
    return color;
}

// What lies below the horizon, in clear air. The dome itself shows no land.
vec3 down_colour(vec3 ray,float height_m,vec3 above,vec3 low,vec3 lit,float land){
    float down=1.-smoothstep(-.431,.007,sky_rise(ray,height_m));
    vec3 color=mix(above,low*vec3(.164,.206,.276),down);
    if(land>0.){
        // Haze between the ground and the observer, same as buildings.
        float path=height_m/max(.02,-ray.y);
        color=mix(color,mix(above,mix(low,lit,exp(-path*.000025)),down),land);
    }
    return color;
}
