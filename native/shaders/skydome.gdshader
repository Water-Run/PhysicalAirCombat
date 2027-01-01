// SPDX-License-Identifier: GPL-3.0-or-later
shader_type sky;

#include "res://shaders/sky_colour.gdshaderinc"
#include "res://shaders/skyglow.gdshaderinc"
uniform vec3 moon_north=vec3(0.,1.,0.);
uniform float moon_radius=.0045;
uniform bool has_moon_maps=false;
uniform sampler2D moon_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D moon_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 lunar_filter=vec3(1.);
uniform vec3 sun_color = vec3(1.,.9,.78);
// Sky light below the clouds here, over that below the overcast of the preset.
uniform float deck_gain=1.;
// Light leaving the ground below.
uniform vec3 ground_light=vec3(0.);

// The inspection stage is over open water. Intersect a ray with the
// curved sea and use the same two bands of wave slopes as ground.gdshader.
uniform bool offshore = false;
uniform sampler2D sea_detail : filter_linear_mipmap, repeat_enable;
vec3 sea_light(vec3 ray,vec3 air) {
    float e=altitude/6371000.;
    float slope=-ray.y;
    float disc=slope*slope-2.*e;
    if(slope<0. || disc<=0.)return air;
    float range=2.*altitude/(slope+sqrt(disc));
    vec2 p=ray.xz*range;
    float pixel=max(.01,range*.00047);
    float lod=log2(pixel);
    vec2 a=textureLod(sea_detail,p/512.,max(0.,lod)).gb*2.-1.;
    vec2 b=textureLod(sea_detail,p.yx/64.,max(0.,lod+3.)).gb*2.-1.;
    vec2 c=textureLod(sea_detail,p/4096.,max(0.,lod-3.)).gb*2.-1.;
    vec2 wave=a*.132+b*.122+c*.039;
    vec3 n=normalize(vec3(wave.x,1.,wave.y)+vec3(p.x,0.,p.y)/6371000.);
    vec3 reflected=reflect(ray,n);
    float grazing=clamp(dot(-ray,n),0.,1.);
    float fresnel=.022+.978*pow(1.-grazing,5.);
    vec3 skylight=mix(horizon,zenith,pow(clamp(reflected.y,0.,1.),.46));
    vec3 key=sun_dir.y>0.?sun_dir:moon_dir;
    vec3 direct=sun_dir.y>0.?sun_color:vec3(.46,.64,1.)*(.095*moonlight)*lunar_filter;
    float light=smoothstep(-.03,.077,key.y);
    float mu=max(0.,dot(reflected,key));
    float shine=pow(mu,144.)*.49+pow(mu,1440.)*8.;
    vec3 water=vec3(.009,.087,.147)*daylight*(.7+.24*c.x+.18*a.y);
    water+=vec3(.00054,.0015,.0031)*(1.+moonlight);
    water=mix(water,skylight,fresnel*.65);
    water+=shine*direct*light*(.13+fresnel);
    water+=vec3(.48,.55,.58)*daylight*smoothstep(.78,1.1,a.x+.49*b.y);
    float trans=exp(-range*.000036)*smoothstep(0.,.014,sqrt(disc));
    return mix(air,water,trans);
}

float stars(vec3 ray) {
    vec3 p=ray*460.;
    vec3 block=floor(p);
    float f=fract(dot(fract(block*.1031),vec3(7.13,18.11,15.78)));
    float g=fract(sin(dot(block,vec3(4.137,13.315,53.461)))*1347.23);
    float size=1.-smoothstep(.017,.09,length(fract(p)-.5));
    return size*step(.716,f)*pow(g,5.);
}

void sky(){
    vec3 ray=normalize(EYEDIR);
    float y=sky_rise(ray,altitude);
    float mu=clamp(dot(ray,sun_dir),-1.,1.);
    vec3 color=air_colour(ray,altitude,horizon,zenith);
    // Reflections see the same skyglow. For the main view the
    // depth-aware cloud pass integrates it up to the first surface.
    if(daylight<1. && AT_CUBEMAP_PASS)color+=urban_sky(ray,max(0.,altitude),60000.,0.,0.)*(1.-daylight);
    if(y>.008){
        float star_mask=1.;
        if(!AT_CUBEMAP_PASS){
            float mc=dot(ray,moon_dir);
            if(mc>.998){
                vec3 mt=(ray-moon_dir*mc)/moon_radius;
                star_mask=smoothstep(.96,1.04,length(mt));
            }
        }
        color+=vec3(.73,.81,1.)*stars(ray)*smoothstep(0.,.29,y)*pow(max(0.,1.-daylight),4.)*star_mask;
    } else {
        color=down_colour(ray,altitude,color,horizon,ground_light,AT_CUBEMAP_PASS?land_share:0.);
    }
    // The solar disk subtends about half a degree. Keep it out of the
    // radiance cache to avoid double lighting and sparkling specular dots.
    if(!AT_CUBEMAP_PASS) {
        // Physically-based lunar disc using public-domain NASA LRO/LOLA albedo
        // and crater normal maps, Lommel-Seeliger dusty-regolith reflectance,
        // and additive behind-atmosphere transmission so the unlit limb never
        // casts a dark smudge over the foreground daytime Rayleigh sky.
        float cosine=dot(ray,moon_dir);
        if(cosine>.992 && y>-.015){
            vec3 tangent=(ray-moon_dir*cosine)/moon_radius;
            float r2=dot(tangent,tangent);
            float r=sqrt(r2);
            float aa=max(fwidth(r),.012);
            float disc_mask=1.-smoothstep(1.-aa,1.+aa,r);
            float elevation=smoothstep(-.012,.045,y);
            if(disc_mask>.001 && elevation>.001){
                float sz=sqrt(max(0.,1.-min(r2,1.)));
                vec3 m_up=normalize(moon_north-moon_dir*dot(moon_north,moon_dir));
                vec3 m_right=normalize(cross(moon_dir,m_up));
                float sx=dot(tangent,m_right);
                float sy=dot(tangent,m_up);
                float lon=atan(sx,max(sz,1.e-4));
                float lat=asin(clamp(sy,-1.,1.));
                vec2 muv=vec2(.5+lon/6.2831853,.5-lat/3.14159265);
                vec3 n_geo=normalize(m_right*sx+m_up*sy-moon_dir*sz);
                vec3 t_east=normalize(m_right*sz+moon_dir*sx);
                vec3 b_north=normalize(cross(n_geo,t_east));
                vec3 albedo=vec3(.42,.41,.39);
                vec3 n_surf=n_geo;
                if(has_moon_maps){
                    albedo=texture(moon_albedo,muv).rgb;
                    vec3 nm=texture(moon_normal,muv).rgb*2.-1.;
                    n_surf=normalize(t_east*nm.x+b_north*nm.y+n_geo*max(.15,nm.z));
                }
                float mu0_geo=dot(n_geo,sun_dir);
                float mu0=max(0.,dot(n_surf,sun_dir));
                float mu=max(.12,dot(n_surf,-moon_dir));
                // Soft macro-terminator from geometric sphere prevents dark-side
                // crater rims from lighting past the horizon of the Sun.
                float terminator=smoothstep(-.022,.055,mu0_geo);
                // Lommel-Seeliger regolith reflectance blended with Lambertian
                // crater relief and realistic opposition surge near full phase.
                float opp=pow(max(0.,dot(-moon_dir,sun_dir)),8.);
                float lommel=mu0/(mu0+mu+.001);
                float limb_soft=.78+.22*smoothstep(0.,.18,sz);
                float brdf=mix(lommel*1.65,mu0,0.24)*(1.+.28*opp)*terminator*limb_soft;
                // Subtle cool blue-grey earthshine visible only against dark night sky.
                vec3 earthshine=albedo*vec3(.0042,.0054,.0078)*(1.-daylight)*(1.-.65*moonlight);
                // Calibrated linear radiance: crisp maria & craters without white-out
                // under ACES at night, and natural translucent appearance in daylight.
                // The cloud pass already attenuates this ray. A gap in
                // the deck must reveal the disc without a second veil.
                vec3 moon_radiance=albedo*vec3(1.03,1.0,.94)*brdf*mix(1.72,1.18,daylight)+earthshine;
                color+=moon_radiance*lunar_filter*disc_mask*elevation;
            }
            // Subtle nocturnal atmospheric Mie halo around the lit Moon.
            float halo=exp(-r*.34)*.113+.082/(1.+1.15*r2);
            color+=vec3(.55,.68,1.)*lunar_filter*halo*moonlight*(1.-daylight)*elevation;
        }
        float sun=smoothstep(.999983,.999993,mu);
        float glare=.66*pow(max(mu,0.),411.)+.73*pow(max(mu,0.),2400.);
        color+=sun_color*daylight*(glare+sun*17.)*smoothstep(-.018,.024,y);
    }
    if(offshore)color=sea_light(ray,color);
    else if(AT_CUBEMAP_PASS)color=cloud_radiance(ray,color,altitude,-1.);
    COLOR=max(deck_gain*color,vec3(0.));
}
