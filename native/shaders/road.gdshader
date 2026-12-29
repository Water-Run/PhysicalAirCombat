// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;
uniform sampler2D detailed:filter_linear,repeat_disable;
uniform sampler2D light_grid:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform vec4 light_map;
uniform sampler2D grain:filter_linear_mipmap_anisotropic,repeat_enable;
uniform vec2 patch;
uniform vec2 scales;
uniform float latitude_factor;
uniform float night;
uniform float rain;
uniform float extinction;
uniform vec3 haze;
uniform float range_m=10000.;
uniform float rim=80.;
uniform float stride=8.;
uniform vec2 phase;
varying float style;
varying float distance_m;
varying vec2 planar;
varying vec2 light_uv;
varying float raised;

float sample_bed(vec2 p){
    vec2 geo=vec2(p.x,-p.y)/scales;
    geo.x*=1.+latitude_factor*geo.y;
    return max(0.,textureLod(detailed,((patch+geo)*900.+.5)/2701.,0.).r);
}
vec2 triangle_height(vec2 p,float width){
    vec2 f=fract((p+phase)/width);
    vec2 origin=p-f*width;
    vec2 lane=vec2(width,0.);
    float a=sample_bed(origin);
    float b=sample_bed(origin+lane);
    float c=sample_bed(origin+lane.yx);
    float d=sample_bed(origin+vec2(width));
    float y=a+(b-a)*f.x+(c-a)*f.y+(a-b-c+d)*max(0.,f.x+f.y-1.);
    float grade=max(max(abs(a-b),abs(a-c)),max(abs(d-b),abs(d-c)))/width;
    return vec2(y,grade);
}
void vertex(){
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    // Project the actual station, including across a district boundary.
    float shift=world.x*world.z*latitude_factor/scales.y;
    VERTEX.x+=shift/MODEL_MATRIX[0].x;
    world.x+=shift;
    float farthest=max(abs(world.x),abs(world.z));
    float step_m=stride*exp2(max(0.,ceil(log2(max(.001,farthest/(stride*rim))))));
    // Use the same grid diagonal and LOD transition as the ground. A
    // single full-resolution DEM sample clips into coarse mountain cells.
    float blend=smoothstep(.735,1.,farthest/(step_m*rim));
    vec2 bed=triangle_height(world.xz,step_m);
    if(blend>0.)bed=mix(bed,triangle_height(world.xz,step_m*2.),blend);
    float relative=VERTEX.y-UV2.y;
    // At a landing the pavement conforms to each shoulder, not a single
    // centre elevation. Elevated cross sections keep a rigid, level deck.
    float landing=1.-smoothstep(.94,2.74,max(.0,relative));
    distance_m=length(world.xz);
    // SP01 contact includes 66 mm of wearing course. A tiny distant
    // offset suppresses depth precision noise outside the contact zone.
    float lift=.066+min(1.35,max(0.,distance_m-128.)*.000154);
    // Quarter-distance samples can straddle different grid diagonals
    // on a hillside. Keep the slope bias out of the wheel contact zone.
    lift+=landing*smoothstep(.02,.16,bed.y)*.29*smoothstep(10.,36.,distance_m);
    VERTEX.y+=landing*(bed.x-UV2.y)+lift-dot(world.xz,world.xz)/12742000.;
    planar=VERTEX.xz;
    vec2 chart=vec2(world.x,-world.z)/scales;
    light_uv=(patch+chart+light_map.xy)*light_map.zw;
    raised=1.-landing;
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
    // A filtered lane group replaces markings too small to resolve.
    // Evaluate derivatives before the distance branch. Keep the far
    // path free of anisotropic grain reads and periodic dash functions.
    vec2 aa=max(fwidth(UV)*.53,vec2(.0017));
    float detail=1.-smoothstep(.14,1.32,max(aa.x,aa.y*.19));
    vec4 grain_a=vec4(.5);
    vec4 sand=vec4(.5);
    vec2 dx=dFdx(planar);
    vec2 dy=dFdy(planar);
    if(d<1600.)grain_a=mix(textureGrad(grain,planar/35.34,dx/35.34,dy/35.34),vec4(.5),smoothstep(900.,1600.,d));
    if(d<420.)sand=textureGrad(grain,planar/2.92,dx/2.92,dy/2.92);
    if (style>0.){
        NORMAL=normalize(mat3(VIEW_MATRIX)*vec3(.0,1.,.0));
        float flags=floor(style/64.);
        float pavement=style-64.*flags;
        float marked=floor(mod(flags,64.)/4.);
        float lanes=marked>0.?marked:max(1.,round(pavement/3.483));
        float family=mod(flags,4.);
        bool dedicated=family>2.5;
        bool trunk=family>.5 && family<2.5;
        // White shoulders and lane paint integrated over one road
        // cross-section. No new lanes are added to the ground mesh.
        float fraction=(.444+.16*(lanes-1.)*.4)/max(pavement,2.);
        vec3 average=vec3(.078,.081,.083)+vec3(.57,.57,.52)*fraction;
        if(trunk)average*=.78;
        if(dedicated)average=vec3(.155,.091,.06);
        color=average;
        if(detail>.001){
            float shoulder=min(.59,pavement*.043);
            float tyre_width=(pavement-shoulder*2.)/lanes;
            float x=UV.x;
            float edge=pavement*.5-shoulder;
            float boundary=stripe(abs(x)-edge,.111,aa.x);
            float separation=abs(mod(x+edge+tyre_width*.5,tyre_width)-tyre_width*.5);
            float dash=stripe(mod(UV.y,9.)-4.5,1.794,aa.y);
            float division=stripe(separation,.08,aa.x)*dash*step(abs(x),edge-.36);
            float center=stripe(x,.089,aa.x)*step(2.,lanes)*(1.-step(3.,lanes))*(1.-step(64.,flags));
            float groove=exp(-pow(abs(separation-tyre_width*.266)/.37,2.));
            color=vec3(.081,.084,.086)*(1.012-.113*groove+.165*(grain_a.r-.5));
            if(dedicated){
                float band=stripe(abs(x)-edge+.23,.088,aa.x);
                color=mix(color,vec3(.17,.052,.031),.68);
                color=mix(color,vec3(.84,.47,.09),band);
            }
            color=mix(color,vec3(.668,.668,.608),max(boundary,division)*(.92-.218*grain_a.b));
            color=mix(color,vec3(.849,.563,.079),.91*center);
            color=mix(average,color,detail);
        }
        color*=1.-.32*rain;
        rough=.802-.394*rain;
        if(night>.001){
            // Resolve the footprint of luminaires on the two shoulders.
            // Arclength comes from the road network before the tile cut.
            // As the footprint gets small retain its mean energy instead
            // of flickering between the peak and an unlit patch.
            float pitch=trunk?38.:31.;
            vec2 environment=textureLod(light_grid,light_uv,.51).rg;
            float occupied=smoothstep(.005,.19,environment.r);
            // Light populous streets and bridge approaches before sparse
            // rural roads. The occupancy field is shared with terrain.
            float supply=mix(.091,1.,occupied);
            supply=max(supply,(trunk?.29:.07)+raised*(trunk?.58:.31));
            if(dedicated)supply=max(.77,supply);
            float reach=trunk?14.:10.;
            float offset=mod(UV.y+.5*pitch,pitch)-.5*pitch;
            float outboard=(.5*pavement-abs(UV.x))*.74;
            float footprint=exp(-(offset*offset+outboard*outboard)/(reach*reach));
            float integrated=clamp(1.77*reach/pitch,.2,.68);
            float pool=mix(footprint,integrated,smoothstep(.65,5.,aa.y));
            vec3 lamp=trunk?vec3(1.,.69,.394):vec3(.96,.529,.193);
            if(dedicated)lamp=vec3(.815,.82,.727);
            float lit=trunk?.123:.086;
            float diffuse=dot(color,vec3(.2126,.7152,.0722));
            float glint=exp(-outboard*outboard*.74)*rain*pool;
            bulb=night*lamp*supply*((.069+lit*pool)*(.45+5.94*diffuse)+glint*.12);
        }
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
        // Catch spill and the reflector caps along elevated lanes. This
        // also keeps the opaque concrete median visible from a low angle.
        float spill=style< -2.5?.162:(style< -1.5?.073:.024);
        float repeat_m=abs(mod(UV.y+4.,8.)-4.);
        float reflector=stripe(repeat_m,.16,aa.y)*float(style< -2.5);
        bulb+=night*vec3(1.,.687,.415)*(spill+.42*reflector);
    }
    // Match the column-density approximation used by the terrain.
    float air_height=max(0.,.45*(INV_VIEW_MATRIX*vec4(VERTEX,1.)).y-MODEL_MATRIX[3].y);
    float trans=exp(-d*extinction*exp(-air_height*.000155));
    ALBEDO=color*(.96+grain_a.r*.087+(sand.a-.5)*fine*.176)*trans;
    ROUGHNESS=rough;
    SPECULAR=.246+.256*rain;
    METALLIC=.044;
    vec3 outward=normalize(mat3(INV_VIEW_MATRIX)*VERTEX);
    vec3 air=haze*(.63+.365*clamp(1.-abs(outward.y)*1.25,0.,1.));
    EMISSION=air*(1.-trans)+bulb*trans;
}
