// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;
uniform sampler2D detailed:filter_linear,repeat_disable;
uniform sampler2D grain:filter_linear_mipmap_anisotropic,repeat_enable;
uniform vec2 patch;
uniform vec2 scales;
uniform float latitude_factor;
uniform float night;
uniform float rain;
uniform float extinction;
uniform vec3 haze;
uniform float range_m=10000.;
varying float style;
varying float distance_m;
varying vec2 planar;

void vertex(){
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    vec2 geo=vec2(world.x,-world.z)/scales;
    geo.x*=1.+latitude_factor*geo.y;
    float bed=max(0.,textureLod(detailed,((patch+geo)*900.+.5)/2701.,0.).r);
    float relative=VERTEX.y-UV2.y;
    // At a landing the pavement conforms to each shoulder, not a single
    // centre elevation. Elevated cross sections keep a rigid, level deck.
    float landing=1.-smoothstep(.94,2.74,max(.0,relative));
    distance_m=length(world.xz);
    float lift=.066+min(.28,distance_m*.000046);
    float sink=smoothstep(.77*range_m,.97*range_m,distance_m);
    VERTEX.y+=landing*(bed-UV2.y)+lift-dot(world.xz,world.xz)/12742000.-sink*12.;
    planar=VERTEX.xz;
    style=UV2.x;
}

float stripe(float x,float half_width,float filter_width) {
    return (1.-smoothstep(half_width-filter_width,half_width+filter_width,abs(x)))*
        min(1.,half_width/max(filter_width,.0002));
}
void fragment(){
    vec3 color;
    float rough=.81;
    vec3 bulb=vec3(0.);
    float d=length(VERTEX);
    float fine=1.-smoothstep(36.,420.,d);
    vec4 grain_a=texture(grain,planar/35.34);
    vec4 sand=texture(grain,planar/2.92);
    vec2 aa=clamp(fwidth(UV)*.53,vec2(.0017),vec2(2.));
    if (style>0.){
        NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(.0,1.,.0));
        float lanes=max(1.,round(style/3.483));
        float shoulder=min(.59,style*.043);
        float tyre_width=(style-shoulder*2.)/lanes;
        float x=UV.x;
        float edge=style*.5-shoulder;
        float boundary=stripe(abs(x)-edge,.111,aa.x);
        float separation=abs(mod(x+edge+tyre_width*.5,tyre_width)-tyre_width*.5);
        float dash=stripe(mod(UV.y,9.)-4.5,1.794,aa.y);
        float division=stripe(separation,.08,aa.x)*dash*step(abs(x),edge-.36);
        float center=stripe(x,.089,aa.x)*step(2.,lanes)*(1.-step(3.,lanes));
        float groove=exp(-pow(abs(separation-tyre_width*.266)/.37,2.));
        color=vec3(.081,.084,.086)*(1.012-.113*groove+.165*(grain_a.r-.5));
        color=mix(color,vec3(.668,.668,.608),max(boundary,division)*(.92-.218*grain_a.b));
        color=mix(color,vec3(.849,.563,.079),.91*center);
        color*=1.-.32*rain;
        rough=.802-.394*rain;
        bulb=vec3(.397,.173,.036)*night*step(.78,grain_a.a)*.24;
    }else{
        // Web, soffit, narrow reflective rail cap and barrier paint.
        float stain=1.-.121*stripe(mod(UV.y,5.42)-2.71,.034,aa.y);
        color=vec3(.19,.184,.175)*stain;
        if(style> -1.5)color*=.53;
        if(style< -2.5)color=vec3(.47,.483,.454);
        if(style< -3.5){
            float paint=stripe(mod(UV.y,5.)-2.5,.34,aa.y);
            color=mix(vec3(.39,.408,.397),vec3(.926,.605,.06),paint);
            bulb=paint*night*vec3(.39,.265,.13);
        }
    }
    float trans=exp(-d*extinction);
    ALBEDO=color*(.96+grain_a.r*.087+(sand.a-.5)*fine*.176)*trans;
    ROUGHNESS=rough;
    SPECULAR=.246+.256*rain;
    METALLIC=.044;
    EMISSION=haze*(1.-trans)+bulb*trans;
}
