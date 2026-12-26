// SPDX-License-Identifier: GPL-3.0-or-later
shader_type sky;

uniform vec3 sun_dir = vec3(.68,.55,.476);
uniform vec3 sun_color = vec3(1.,.9,.78);
uniform vec3 zenith=vec3(.083,.242,.51);
uniform vec3 horizon=vec3(.523,.674,.79);
uniform float daylight=1.;
uniform float dusk=0.;
uniform float altitude=0.;
uniform sampler2D climate : filter_linear_mipmap,repeat_enable;
uniform vec2 origin_uv;
uniform float overcast=0.;

float stars(vec3 ray) {
    vec3 p=ray*460.;
    vec3 block=floor(p);
    float f=fract(dot(fract(block*.1031),vec3(7.13,18.11,15.78)));
    float g=fract(sin(dot(block,vec3(4.137,13.315,53.461)))*1347.23);
    float size=smoothstep(.09,.017,length(fract(p)-.5));
    return size*step(.716,f)*pow(g,5.);
}

void sky(){
    vec3 ray=normalize(EYEDIR);
    float height=clamp(altitude/25000.,0.,1.);
    float y=ray.y+.036*sqrt(max(0.,altitude/4130.));
    float mu=clamp(dot(ray,sun_dir),-1.,1.);
    float h=pow(clamp(y+.016,.0,1.),.411);
    float mie=pow(max(0.,mu),11.)*.229+pow(max(0.,mu),76.)*.481;
    vec3 color=mix(horizon,zenith*(1.-.63*height),h);
    color*=1.+.073*mu*mu;
    color+=sun_color*(mie+.14*pow(max(mu,0.),4.))*daylight;
    color+=vec3(.6,.179,.046)*exp(-abs(y)*9.3)*dusk*pow(max(0.,.54+.46*mu),3.);
    if(y>.008){
        vec2 offset=ray.xz*max(.012,(9150.-altitude)/65536.)/max(.001,ray.y);
        vec2 uv=origin_uv+mat2(vec2(.77,.24),vec2(-.41,1.41))*offset;
        float high=texture(climate,uv).g*.62+texture(climate,uv*2.846).r*.38;
        float cloud=smoothstep(.554,.828,high)*smoothstep(.03,.37,y)*(.18+.4*overcast);
        color=mix(color,sun_color*(.54+.31*daylight),cloud*daylight);
        color+=vec3(.73,.81,1.)*stars(ray)*smoothstep(0.,.29,y)*pow(1.-daylight,4.);
    } else {
        float down=smoothstep(.007,-.431,y);
        color=mix(color,horizon*vec3(.164,.206,.276),down);
    }
    // The solar disk subtends about half a degree. Keep it out of the
    // radiance cache to avoid double lighting and sparkling specular dots.
    if(!AT_CUBEMAP_PASS) {
        float sun=smoothstep(.999983,.999993,mu);
        float glare=.66*pow(max(mu,0.),411.)+.73*pow(max(mu,0.),2400.);
        color+=sun_color*daylight*(glare+sun*17.)*smoothstep(-.018,.024,y);
    }
    COLOR=max(color,vec3(0.));
}
