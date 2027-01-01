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
#include "res://shaders/air.gdshaderinc"
uniform float range_m=10000.;
uniform float rim=80.;
uniform float stride=8.;
uniform vec2 phase;
varying float style;
varying vec2 contact_face;
varying vec2 planar;
varying vec2 light_uv;
varying float raised;

uniform vec2 runway_origin;
uniform vec2 runway_axis;
uniform vec3 runway_dims;
#include "res://shaders/road_clip.gdshaderinc"

float elevation(vec2 p){
    vec2 geo=metric_geo(p,scales,latitude_factor)+patch;
    float source=clip_detail(detailed,geo);
    float approach=runway_fraction(p,runway_origin,runway_axis,runway_dims);
    return mix(max(0.,source),runway_dims.z,approach)-dot(p,p)/12742000.;
}

float det2(vec2 a,vec2 b){return a.x*b.y-a.y*b.x;}

float grid_size(vec2 p){
    float radial=max(abs(p.x),abs(p.y));
    float width=stride*exp2(max(0.,ceil(log2(max(.001,radial/(stride*rim))))));
    vec2 test=abs(p+mod(phase,vec2(2.*width)));
    if(max(test.x,test.y)>width*rim)return width*2.;
    if(width>stride){
        test=abs(p+mod(phase,vec2(width)));
        if(max(test.x,test.y)<=width*rim*.5)return width*.5;
    }
    return width;
}

// Returns height at p, followed by the two slopes of that actual face.
vec3 road_plane(vec2 p,out vec2 a,out vec2 u,out vec2 v){
    float width=grid_size(p);
    vec2 uv=(p+mod(phase,vec2(width)))/width;
    vec2 cell=floor(uv);
    a=cell*width-mod(phase,vec2(width));
    vec2 axis=vec2(width,0.);
    vec2 b=a+axis;
    vec2 c=a+axis.yx;
    if(fract(uv.x)+fract(uv.y)>1.){
        a+=axis+axis.yx;
        b=a-axis;
        c=a-axis.yx;
    }
    if(max(abs(cell.x),abs(cell.y))+1.>.735*rim){
        // Odd vertices move towards the preceding even vertex. The
        // owner is either this cell or one of its three +axis neighbours.
        // Reproduce the terrain's A-B-C / B-D-C diagonal after the move.
        for(int j=0;j<4;j++){
            vec2 k=cell+vec2(float(j%2),float(j/2));
            if(k.x < -rim || k.y < -rim || k.x>=rim || k.y>=rim)continue;
            vec2 e=clip_corner(k,width,phase,rim);
            vec2 f=clip_corner(k+vec2(1.,0.),width,phase,rim);
            vec2 g=clip_corner(k+vec2(0.,1.),width,phase,rim);
            vec2 h=clip_corner(k+vec2(1.),width,phase,rim);
            if(det2(g-f,p-f)<0.){e=h;}
            float area=det2(f-e,g-e);
            if(abs(area)<.0000003*width*width)continue;
            vec2 t=vec2(det2(p-e,g-e),det2(f-e,p-e))/area;
            if(t.x>=-.00004 && t.y>=-.00004 && t.x+t.y<=1.00004){
                a=e;b=f;c=g;
                break;
            }
        }
    }
    float h0=elevation(a);
    vec2 dh=vec2(elevation(b),elevation(c))-h0;
    u=b-a;
    v=c-a;
    vec2 slope=vec2(v.y*dh.x-u.y*dh.y,u.x*dh.y-v.x*dh.x)/det2(u,v);
    return vec3(h0+dot(p-a,slope),slope);
}

varying float junction;
varying float contact_height;
varying float pavement_offset;
varying float conform;
void vertex(){
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    float shift=world.x*world.z*latitude_factor/scales.y;
    VERTEX.x+=shift/MODEL_MATRIX[0].x;
    world.x+=shift;
    float relative=VERTEX.y-UV2.y;
    conform=1.-smoothstep(.94,2.74,max(.0,relative));
    contact_face=vec2(0.);
    float solid=VERTEX.y-dot(world.xz,world.xz)/12742000.;
    float h=solid;
    if(conform>.00001){
        vec2 a,u,v;
        h=mix(solid,road_plane(world.xz,a,u,v).x+relative,conform);
        // The displaced face centroid distinguishes the two halves
        // of every cell, including corners shared with another ring.
        contact_face=a+(u+v)/3.;
    }
    VERTEX.y=h+.066;
    contact_height=VERTEX.y;
    pavement_offset=relative;
    planar=VERTEX.xz;
    vec2 chart=vec2(world.x,-world.z)/scales;
    light_uv=(patch+chart+light_map.xy)*light_map.zw;
    raised=1.-conform;
    style=UV2.x;
    junction=2.;
    if(style>0. && NORMAL.y>.01 && NORMAL.z>.01){
        junction=4.*NORMAL.x/NORMAL.y;
    }
}

float stripe(float x,float half_width,float filter_width) {
    return (1.-smoothstep(half_width-filter_width,half_width+filter_width,abs(x)))*
        min(1.,half_width/max(filter_width,.0002));
}
// Surface of one road tier: 1 motorway, 2 expressway or main road, 3 secondary,
// 4 street, 5 lane or village road. Paint follows GB 5768.3, 0.15 m wide on the
// first two and 0.10 to 0.15 m on the third. Each term returns to its average
// over the pixel, so a line fades before it can flicker.
vec4 tier_look(float tier,bool oneway,bool link,float lanes,float pavement,vec2 uv,vec2 aa,float gap,vec4 coarse,vec4 fine_grain,float near){
    float detail=1.-smoothstep(.14,1.32,max(aa.x,aa.y*.19));
    float opening=smoothstep(.97,1.04,abs(gap));
    float half_width=pavement*.5;
    float wear=coarse.r-.5;
    if(tier>4.5){
        // Cast cement panels. Soil covers the edges.
        vec3 cement=vec3(.246,.236,.211)*(1.+.34*wear);
        float joint=stripe(mod(uv.y,5.)-2.5,.018,aa.y)+.6*stripe(uv.x,.012,aa.x)*step(4.4,pavement);
        float soil=smoothstep(half_width-.55-.5*coarse.g,half_width-.02,abs(uv.x));
        cement=mix(cement,vec3(.075,.071,.062),min(1.,joint)*.75*detail);
        return vec4(mix(cement,vec3(.152,.128,.092),soil*.72),1.);
    }
    if(tier>3.5){
        // Patched town asphalt without paint, between two pale kerbs.
        vec3 street=vec3(.121,.119,.115)*(1.+.42*wear+.1*(fine_grain.g-.5)*near);
        float kerb=smoothstep(half_width-.34-aa.x,half_width-.3+aa.x,abs(uv.x))*opening;
        return vec4(mix(street,vec3(.262,.255,.24),kerb*.86),1.);
    }
    bool motorway=tier<1.5;
    bool main_road=!motorway && tier<2.5;
    vec3 tar=motorway?vec3(.058,.061,.066):main_road?vec3(.076,.078,.081):vec3(.101,.101,.1);
    float lane=motorway?3.75:main_road?min(3.6,(pavement-.8)/lanes):min(3.35,(pavement-.5)/lanes);
    float carriage=min(lanes*lane,pavement-.5);
    lane=carriage/lanes;
    // One-way lanes keep to the median. The hard shoulder or cycle strip is outside.
    float left=(oneway && !link)?-half_width+min(motorway?.65:.45,(pavement-carriage)*.5):-carriage*.5;
    float x=uv.x-left;
    float paint_width=motorway||main_road?.09:.065;
    float line=stripe(x,paint_width,aa.x)+stripe(x-carriage,paint_width,aa.x);
    float inside=step(lane*.5,x)*step(x,carriage-lane*.5);
    float side=abs(mod(x+lane*.5,lane)-lane*.5);
    // 6 m marks and 9 m gaps at speed, 2 m and 4 m in town.
    float period=motorway?15.:6.;
    float dash=stripe(mod(uv.y,period)-period*.5,motorway?3.:1.,aa.y);
    float divide=stripe(side,motorway?.075:.06,aa.x)*inside*dash;
    float middle=0.;
    if(!oneway && lanes>1.5){
        float off=x-carriage*.5;
        // Two solid lines from four lanes up, else one broken line.
        middle=lanes>3.5?stripe(abs(off)-.15,.06,aa.x):stripe(off,.06,aa.x)*stripe(mod(uv.y,10.)-5.,2.,aa.y);
        divide*=step(.9,abs(off));
    }
    float groove=exp(-pow(abs(side-lane*.27)/.36,2.))*step(0.,x)*step(x,carriage);
    vec3 color=tar*(1.+(motorway?.12:.24)*wear-.11*groove*opening);
    float shoulder=step(carriage+.1,x);
    if(motorway)color=mix(color,vec3(.092,.093,.094),.55*shoulder);
    vec3 white=vec3(.69,.69,.65)*(motorway?1.:main_road?.94:.78)*(1.-.24*coarse.b);
    float marks=min(1.,line*(tier>2.5?.55:1.)+divide)*opening;
    vec3 near_color=mix(mix(color,white,marks),vec3(.82,.55,.09),.9*middle*opening);
    float share=(2.*paint_width*2.*(tier>2.5?.55:1.)+(lanes-1.)*.12*(motorway?.4:.33))/pavement;
    return vec4(mix(mix(tar,white,share),near_color,detail),1.);
}

void fragment(){
    DEPTH=FRAGCOORD.z;
    // A long road triangle may span several terrain faces. Intersect
    // along this pixel's actual ray so both draw passes retain the same
    // depth order. Treat an overpass as rigid unless a coarser relief
    // surface has overtopped it. No global height or slope bias.
    // A planar street patch with all vertices on one terrain face
    // already has the correct interpolated height at every pixel.
    vec2 spread=fwidth(contact_face);
    bool flat_face=(spread.x+spread.y<.0001 && abs(pavement_offset)<.0001);
    if(style>0. && !flat_face && PROJECTION_MATRIX[3][3]<.5){
        vec3 line=mat3(INV_VIEW_MATRIX)*VERTEX;
        vec2 start=CAMERA_POSITION_WORLD.xz+line.xz;
        float shift=0.;
        float travel=max(.001,length(line.xz));
        // At a shallow slope the local intersection can lie several
        // cells away. Stop before an unrelated terrain face or skyline.
        float limit=min(.97,max(.18,14.*grid_size(start)/travel));
        float lo=-limit;
        float hi=limit;
        bool bridge=abs(pavement_offset)>.001;
        for(int j=0;j<23;j++){
            vec2 a,u,v;
            vec3 plane=road_plane(start-line.xz*shift,a,u,v);
            float error=plane.x+.066-(contact_height-line.y*shift);
            if(abs(error)<=.002 || (bridge && j==0 && error<0.))break;
            float denom=dot(line.xz,plane.yz)-line.y;
            // A ridge facing away from this camera is real occlusion.
            // Do not transport a road across its silhouette.
            if(denom<=.0001)break;
            if(error>0.)lo=shift;else hi=shift;
            float advance=clamp(error/denom,-.081*limit,.081*limit);
            float next_t=shift+advance;
            if(next_t<=lo || next_t>=hi)next_t=.5*(lo+hi);
            if(abs(next_t-shift)*travel<.009){
                shift=next_t;
                break;
            }
            // An exact ray-plane hit inside the same triangle needs no
            // second terrain read. A boundary crossing requires another
            // plane, including where the grid folds between levels.
            if(abs(next_t-(shift+error/denom))<.0000005){
                vec2 q=start-line.xz*next_t-a;
                vec2 uv=vec2(det2(q,v),det2(u,q))/det2(u,v);
                if(uv.x>=0. && uv.y>=0. && uv.x+uv.y<=1.){
                    shift=next_t;
                    break;
                }
            }
            shift=next_t;
        }
        if(abs(shift)>.000000001){
            vec4 clip=PROJECTION_MATRIX*vec4(VERTEX*(1.-shift),1.);
            float z=clip.z/clip.w;
            DEPTH=z*(1.+CLIP_SPACE_FAR*.5)-CLIP_SPACE_FAR*.5;
        }
    }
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
            float center=stripe(x,.089,aa.x)*step(2.,lanes)*(1.-step(3.,lanes))*(1.-mod(floor(flags/64.),2.));
            float opening=smoothstep(.97,1.04,abs(junction));
            division*=opening;
            center*=opening;
            boundary*=opening;
            float groove=opening*exp(-pow(abs(separation-tyre_width*.266)/.37,2.));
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
        // tools/road_tiers.py adds a tier above the lane and one-way bits.
        // Zero is a road that was installed without one.
        float tier=mod(floor(flags/128.),8.);
        bool oneway=mod(floor(flags/64.),2.)>.5;
        if(tier>.5 && !dedicated){
            vec4 look=tier_look(tier,oneway,mod(floor(flags/1024.),2.)>.5,lanes,pavement,UV,aa,junction,grain_a,sand,fine);
            // Meet the colour that ground.gdshader gives this road once the mesh ends.
            vec3 far=tier<2.5?vec3(.083,.085,.087):vec3(.141,.134,.126);
            color=mix(look.rgb,far,smoothstep(2400.,9400.,d)*.85);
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
            // Mean illuminance of CJJ 45-2015 against a secondary road: 30, 20 and 10 lx.
            // A motorway is lit at its bridges, and a village road by few lamps.
            // The difference fades where the ground's own corridor lights take over.
            float share=tier<1.5?mix(.34,1.5,raised):tier<2.5?1.5:tier<3.5?1.:tier<4.5?.5:.25;
            if(tier>.5)supply*=mix(share,1.,smoothstep(2400.,9400.,d));
            float reach=trunk?14.:10.;
            // Periodic Gaussian shoulder lamps. Keep the mean and the
            // first two Fourier terms; blur only the terms that a pixel
            // cannot resolve. m=2 contributes at most 3.3%, m=3 <.021%.
            // For radius r, pitch p: mean=sqrt(pi)*r/p and the harmonic
            // gains are 2*exp(-(pi*m*r/p)^2).
            vec3 energy=trunk?vec3(.653009,.523879,.009415):vec3(.571759,.716149,.032879);
            float span=aa.y/(.53*pitch);
            float filter_k=exp(-1.644934*span*span);
            float first=cos(6.2831853*UV.y/pitch);
            float second=2.*first*first-1.;
            float fine_k=filter_k*filter_k;
            float outboard=(.5*pavement-abs(UV.x))*.74;
            float pool=energy.x*(1.+energy.y*first*filter_k+energy.z*second*fine_k*fine_k);
            pool*=exp(-outboard*outboard/(reach*reach));
            vec3 lamp=trunk?vec3(1.,.69,.394):vec3(.96,.529,.193);
            // The colour that ground.gdshader keeps for the main routes far away.
            if(tier>.5 && tier<2.5)lamp=vec3(1.,.69,.394);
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
        // Steel guard rail, clipped hedge and planted strip of a divided road.
        float added=style<-4.5?floor(.5-style):0.;
        if(style> -1.5)color*=.53;
        if(style< -2.5)color=vec3(.47,.483,.454);
        if(added>5.5){
            color=(added>6.5?vec3(.066,.104,.041):vec3(.038,.078,.029))*(.72+.66*grain_a.g+.5*(sand.r-.5)*fine);
            rough=.93;
        }else if(added>4.5){
            // Posts every two metres under a pressed steel beam.
            float beam=smoothstep(.36,.4,UV.x);
            float post=stripe(mod(UV.y,2.)-1.,.07,aa.y);
            color=vec3(.42,.435,.44)*(.8+.2*beam);
            if(max(beam,post)<.5 && aa.y<.3)discard;
        }else if(style< -3.5){
            float paint=stripe(mod(UV.y,5.)-2.5,.34,aa.y);
            color=mix(vec3(.39,.408,.397),vec3(.926,.605,.06),paint);
            bulb=paint*night*vec3(.39,.265,.13);
        }
        // Catch spill and the reflector caps along elevated lanes. This
        // also keeps the opaque concrete median visible from a low angle.
        float spill=style< -2.5?.162:(style< -1.5?.073:.024);
        float repeat_m=abs(mod(UV.y+4.,8.)-4.);
        float reflector=stripe(repeat_m,.16,aa.y)*float(style< -2.5);
        if(added>5.5){
            spill=.05;
            reflector=0.;
        }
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
    vec3 air=airlight(haze,outward,extinction);
    EMISSION=air*(1.-trans)+bulb*trans;
}
