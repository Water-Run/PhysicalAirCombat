// SPDX-License-Identifier: GPL-3.0-or-later
uniform sampler2D detailed:filter_linear,repeat_disable;
uniform sampler2D grain:filter_linear_mipmap_anisotropic,repeat_enable;
uniform vec2 bed_phase;
uniform vec2 scales;
uniform vec2 patch;
uniform float origin_height;
uniform float latitude_factor;
uniform float rim=80.;
uniform float stride=8.;
uniform vec3 haze=vec3(.56,.65,.71);
#include "res://shaders/air.gdshaderinc"
#include "res://shaders/surface_light.gdshaderinc"
uniform float extinction=.000025;
uniform float night;
uniform float wet;
uniform vec2 breeze;
uniform float sim_clock;
varying float channel_distance;
varying vec2 field_uv;
varying flat float code;
varying flat float seed;
varying vec3 pos;
varying vec3 coating;

#include "res://shaders/residential.gdshaderinc"

float bed_sample(vec2 p){
    vec2 geo=vec2(p.x,-p.y)/scales;
    geo.x*=1.+latitude_factor*geo.y;
    return max(0.,textureLod(detailed,((patch+geo)*900.+.5)/2701.,0.).r);
}

float floor_height(vec2 p,float width){
    vec2 f=fract((p+bed_phase)/width);
    vec2 left=p-f*width;
    vec2 dx=vec2(width,0.);
    float a=bed_sample(left);
    float b=bed_sample(left+dx);
    float c=bed_sample(left+dx.yx);
    float d=bed_sample(left+vec2(width));
    return a+(b-a)*f.x+(c-a)*f.y+(a-b-c+d)*max(0.,f.x+f.y-1.);
}

void vertex(){
    vec3 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
    float shift=world.x*world.z*latitude_factor/scales.y;
    world.x+=shift;
    VERTEX.x+=shift;
    code=UV2.x;
    channel_distance=COLOR.a;
    field_uv=bed_phase+world.xz;
    seed=UV2.y;
    pos=VERTEX;
    coating=pow(max(COLOR.rgb,vec3(.02)),vec3(2.2));
    if((code>=10. && code<18.) || abs(code-34.)<.1 || abs(code-36.)<.1 || abs(code-37.)<.1){
        // Ground paint follows the same LOD triangles as the road mesh.
        // Rigid roofs, bridges and buildings keep their surveyed datum.
        float distance_m=max(abs(world.x),abs(world.z));
        float width=stride*exp2(max(0.,ceil(log2(max(.001,distance_m/(stride*rim))))));
        float blend=smoothstep(.735,1.,distance_m/(width*rim));
        float height=floor_height(world.xz,width);
        if(blend>.0)height=mix(height,floor_height(world.xz,width*2.),blend);
        VERTEX.y+=height-MODEL_MATRIX[3].y-origin_height+min(.51,distance_m*.000067);
    }
    RECEIVE(world.xz,VERTEX.y+MODEL_MATRIX[3].y+air_origin.z)
    VERTEX.y-=dot(world.xz,world.xz)/12742000.;
}

float panels(vec2 p,vec2 width){
    vec2 d=max(fwidth(p)*.52,vec2(.002));
    float lod=1.-smoothstep(.15,.8,max(d.x,d.y));
    return mix(4.*width.x*width.y,estate_rect(fract(p)-.5,width,min(d,vec2(.43))),lod);
}

void fragment(){
    if(!FRONT_FACING)NORMAL=-NORMAL;
    float range_m=length(VERTEX);
    float fine=1.-smoothstep(140.,1240.,range_m);
    vec4 dirt=texture(grain,UV/18.7);
    vec3 c=coating;
    float rough=.742;
    float metal=.036;
    float shine=0.;
    vec3 light=vec3(0.);
    int mat=int(code+.5);
    float glass=0.;
    vec2 p=UV;
    if(mat==1 || mat==7 || mat==4 || mat==20){
        // Office curtain walls, large hall glazing and stone window bays.
        bool hall=mat==7;
        vec2 step_m=mat==4?vec2(2.8,3.68):hall?vec2(2.71,5.62):vec2(1.68,4.);
        vec2 grid=p/step_m;
        float resolution=1.-smoothstep(.285,1.056,max(fwidth(grid.x),fwidth(grid.y)));
        float occupancy=room_seed(floor(grid*vec2(mat==1?.33:1.,1.)),seed);
        vec3 tint=c;
        if(mat==20){
            c=estate_wall(p,seed,3.23,3.06,occupancy,glass)*(.454+.879*coating);
            tint=vec3(.137,.187,.238);
        }else{
            glass=panels(grid,mat==4?vec2(.287,.343):vec2(.478,hall?.481:.434));
            if(mat==4)tint=vec3(.088,.116,.137);
            else c*=mat==1?1.31:1.68;
        }
        float sky=clamp(dot(normalize(mat3(INV_VIEW_MATRIX)*VIEW),vec3(0.,-1.,0.)),0.,1.);
        float sky_mix=clamp(.27+sky*.68+(.5-dirt.a)*.06,.1,1.);
        vec3 reflection=mix(vec3(.026,.052,.067),tint,sky_mix);
        reflection*=.91+.15*mix(.52,occupancy,resolution);
        c=mix(c,reflection,glass);
        rough=mix(.5,.137,glass);
        metal=.23;
        shine=.434;
        vec3 fixture=mix(vec3(1.,.547,.216),vec3(.598,.789,1.),mix(.42,smoothstep(.62,.985,occupancy),resolution));
        light+=glass*fixture*room_light(night,occupancy,resolution,hall?.636*room_use.z:
                   ((mat==4 || mat==20)?.364*room_use.x:.364*room_use.y),p,seed)*.271;
        float tenancy=hall?2.:(mat==4 || mat==20)?0.:1.;
        room_section(c,light,grid,step_m,VIEW,NORMAL,VIEW_MATRIX[1].xyz,seed,tenancy,glass,range_m);
    }else if(mat==38){
        // Structural perimeter glazing. Large spandrels and horizontal
        // fins survive the distance at which an individual room vanishes.
        vec2 pitch=vec2(1.53,4.09);
        vec2 grid=p/pitch;
        vec2 footprint=fwidth(grid);
        float resolved=1.-smoothstep(.48,1.7,max(footprint.x,footprint.y));
        float panel=panels(grid,vec2(.479,.398));
        float gasket=panels(grid+vec2(0.,.462),vec2(.5,.021));
        vec3 reflected=mat3(INV_VIEW_MATRIX)*reflect(-VIEW,NORMAL);
        float skyline=smoothstep(-.36,.28,reflected.y+.018*(dirt.r-.5));
        float fresnel=pow(clamp(1.-abs(dot(VIEW,NORMAL)),0.,1.),3.);
        vec3 tint=mix(c*.356,c*.922+vec3(.034,.049,.076),skyline);
        float offices=room_seed(floor(grid*vec2(.25,1.)),seed);
        float bands=panels((p+vec2(0.,.74))/vec2(120.,32.7),vec2(.5,.019));
        c=mix(c*.48,tint*(.893+.184*mix(.51,offices,resolved)),panel);
        c+=vec3(.19,.23,.25)*gasket+fresnel*vec3(.027,.043,.068);
        c*=1.-.35*bands;
        rough=.255+.103*(1.-panel);
        metal=.174;
        shine=.216;
        vec3 lamp=mix(vec3(1.,.666,.331),vec3(.561,.731,1.),smoothstep(.15,.84,offices));
        light+=lamp*panel*room_light(night,offices,resolved,.407*room_use.y,p,seed)*.321;
        light+=night*c*(.073+.414*bands);
        room_section(c,light,grid,pitch,VIEW,NORMAL,VIEW_MATRIX[1].xyz,seed,1.,panel,range_m);
    }else if(mat==39){
        // Brushed metal mullions and parapets. Edge strip luminance
        // softens with distance instead of turning a tower solid white.
        c*=.788+.323*dirt.a;
        rough=.423;
        metal=.518;
        light=night*c*mix(.241,.453,fine);
    }else if(mat==40){
        // Individual coloured panes inside an authored masonry arch.
        vec2 glass_grid=p/vec2(.461,.717);
        float panel=panels(glass_grid,vec2(.453,.464));
        float shade=room_seed(floor(glass_grid),seed);
        vec3 pane=mix(vec3(.053,.169,.258),vec3(.399,.133,.093),smoothstep(.4,.9,shade));
        pane=mix(pane,vec3(.539,.409,.108),smoothstep(.9,.99,shade));
        c=mix(vec3(.036),pane,panel);
        light=night*c*panel*.91;
        rough=.296;
        metal=.152;
    }else if(mat==41){
        // Granite ashlar, with staggered vertical joints and a subtle
        // mineral difference between adjacent blocks.
        vec2 courses=p/vec2(.497,.239);
        courses.x+=.5*mod(floor(courses.y),2.);
        float joint=panels(courses,vec2(.484,.469));
        float colour=room_seed(floor(courses),seed);
        c*=.683+.139*joint+.301*mix(.5,colour,fine)+.13*(dirt.a-.5);
        rough=.89;
    }else if(mat==42){
        // Continuous light diffusers, without floor or apartment masks.
        vec2 cells=p/vec2(1.393,1.389);
        float glass_strip=panels(cells,vec2(.486,.481));
        float vertical=.5+.5*cos(6.2831853*cells.x);
        float chamber=.5+.5*sin(6.2831853*cells.y*.25);
        c*=.722+.183*glass_strip+.08*vertical;
        vec3 lantern=mix(vec3(.35,.77,.96),vec3(1.,.878,.722),chamber*.704);
        light=night*lantern*(.471+.319*glass_strip+.142*vertical);
        rough=.294;
        metal=.156;
    }else if(mat==2 || mat==8 || mat==19){
        vec2 size=mat==2?vec2(.211,.324):(mat==8?vec2(.565,.227):vec2(1.25,.587));
        vec2 rows=p/size;
        rows.x+=.5*mod(floor(rows.y),2.);
        float emboss=panels(rows,vec2(.476,.449));
        c*=.72+.31*emboss;
        if(mat==2)rough=.41;
    }else if(mat==3 || mat==23){
        float rib=panels(p/vec2(.842,5.7),vec2(.463,.487));
        c*=.712+.29*rib;
        metal=mat==23?.32:.148;
        rough=mat==23?.382:.577;
    }else if(mat==5 || mat==6 || mat==21 || mat==22){
        // LED cladding, architectural line lights, sign letters and beacons.
        float watts=mat==21?1.37:(mat==5?.65:1.94);
        light=c*watts*smoothstep(.012,.71,night);
        if(mat==22)light+=c*.15;
        rough=.33;
    }else if(mat==9){
        vec2 crown=vec2(pos.x+pos.y*.61,pos.z-pos.y*.73);
        vec2 leaf_uv=vec2(pos.y+pos.z*.35,pos.x-pos.z*.63);
        vec4 cluster=texture(grain,crown/89.);
        vec4 leaves=texture(grain,leaf_uv/36.);
        float detail=1.-smoothstep(160.,850.,range_m);
        float canopy=clamp(.46+(cluster.g-.5)*1.13+(leaves.b-.5)*.79,0.,1.);
        float edge=abs(dot(NORMAL,VIEW));
        if(edge<detail*(.51-canopy))discard;
        vec3 perturb=mat3(VIEW_MATRIX)*(vec3(cluster.g,cluster.b,leaves.g)-.5);
        NORMAL=normalize(NORMAL+perturb*detail*.96);
        c*=.55+.42*cluster.r+.58*canopy;
        c*=mix(vec3(.62,.77,.73),vec3(1.16,1.08,.831),canopy);
        rough=.968;
    }else if(mat==11){
        c*=.653+.613*dirt.g+.133*texture(grain,p/4.5).b;
    }else if(mat==12){
        // Short-fetch water shares the ground river palette, wind and
        // simulation clock. The mask follows the bank, including at bridges.
        vec2 direction=normalize(breeze+vec2(.241,-.719));
        vec2 lateral=vec2(-direction.y,direction.x);
        float strength=clamp(length(breeze)*.078,0.,1.);
        float energy=.22+.39*strength;
        float center=smoothstep(.0,.82,channel_distance);
        vec2 large_uv=(field_uv-direction*(1.86+strength*2.4)*sim_clock)/256.;
        vec2 wave_uv=(field_uv+lateral*(.75+.54*strength)*sim_clock-direction*sim_clock*1.2)/32.;
        vec2 broad=texture(grain,large_uv).gb*2.-1.;
        vec2 ripple=texture(grain,wave_uv).gb*2.-1.;
        vec2 slope=(broad*.079+ripple*.102)*energy*.39*(.27+.73*center);
        slope+=direction*dot(slope,direction)*.32;
        vec3 normal_w=normalize(vec3(slope.x,1.,slope.y));
        NORMAL=normalize(mat3(VIEW_MATRIX)*normal_w);
        float grazing=pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),4.);
        vec3 noise=texture(grain,field_uv/174.).rgb;
        float fines=clamp(.52+.32*noise.r+.21*(1.-center),0.,1.);
        c=mix(vec3(.009,.070,.076),vec3(.069,.101,.071),fines);
        c*=.688+noise.r*.31+.268*dirt.g;
        c=mix(c,vec3(.044,.086,.057),.79*(1.-center));
        c+=vec3(.055,.079,.103)*grazing;
        rough=mix(.33,.171,center);
        shine=.27;
    }else if(mat==10 || mat==13){
        vec2 tiles=p/(mat==10?vec2(4.,4.):vec2(1.51,1.07));
        c*=.864+.142*panels(tiles,vec2(.49,.49));
    }else if(mat==15){
        c*=.81+.17*smoothstep(.42,.58,abs(fract(p.y/10.)-.5)*2.);
    }else if(mat==16){
        c*=.75+.28*dirt.b;
    }else if(mat==17){
        float stripe=panels(p/vec2(11.,2.79),vec2(.237,.021));
        c=mix(c,vec3(.81,.81,.776),stripe*fine*.83);
        vec2 lane=fract(p/vec2(20.,34.))-.5;
        light+=vec3(.095,.061,.023)*night*exp(-dot(lane,lane)*11.);
    }else if(mat==18){
        c*=.29+.819*panels(p/vec2(3.8,.312),vec2(.49,.352));
        rough=.473;
        metal=.385;
    }else if(mat==24){
        c*=.87+.14*panels(p/vec2(3.5,3.425),vec2(.48,.484));
    }else if(mat==26){
        vec2 shop=p/vec2(3.16,4.64);
        float pane=panels(shop,vec2(.471,.38));
        float band=panels(shop+vec2(.0,.231),vec2(.499,.092));
        float accent=room_seed(floor(shop*vec2(.28,1.)),seed);
        c=mix(vec3(.413,.417,.421),c*.404,pane);
        vec3 tint=mix(vec3(.416,.89,1.),vec3(1.,.714,.458),accent);
        c=mix(c,tint*.266,band*.51);
        light=night*tint*(.061*pane+.149*band)*(.41+.53*accent);
        metal=.24;
        rough=.32;
    }else if(mat==27){
        c*=.72+.44*dirt.g;
    }else if(mat==28){
        // Ceramic fins and the perforated band above the clear lobby.
        float slat=panels(p/vec2(.57,1.32),vec2(.36,.489));
        float opening=panels(p/vec2(.973,1.4),vec2(.26,.232));
        float mask=opening*(1.-smoothstep(2.,15.,p.y));
        c=mix(c*(.69+.34*slat),vec3(.047,.088,.098),mask);
        light=night*vec3(1.,.63,.272)*(.068+.173*mask);
        rough=.48;
    }else if(mat==29){
        c*=.929+.074*panels(p/vec2(.791,3.81),vec2(.472,.471));
        rough=.453;
        metal=.23;
    }else if(mat==35){
        // Recessed bands of glazing below pale ceramic fins on the
        // historic district's department stores. Filter before shrinking.
        vec2 mullion=p/vec2(1.12,4.46);
        float opening=panels(mullion,vec2(.424,.339));
        float screens=panels(p/vec2(9.04,4.46),vec2(.376,.398));
        float warm=room_seed(floor(p/vec2(5.61,4.46)),seed);
        float band=panels((p+vec2(0.,.317))/vec2(10.7,4.46),vec2(.486,.021));
        float aperture=opening*mix(.36,1.,screens);
        c=mix(c*.92,vec3(.062,.098,.131),aperture);
        light=night*(vec3(.236,.184,.123)*aperture*(.53+.47*warm)+
                     vec3(.339,.253,.158)*band);
        rough=.531;
        metal=.128;
    }else if(mat==36){
        c*=.81+.29*dirt.r;
        light+=night*c*.19;
        rough=.64;
    }else if(mat==37){
        // The skirt around a solid stripe represents the darker worn
        // pavement beneath it. Filter the true width against the pixel
        // footprint so a far painted lane cannot blink in and out.
        float dist=abs(p.x);
        float filter_m=clamp(fwidth(p.x)*.49,.015,1.31);
        float width=clamp(seed,.06,.87);
        float stroke=1.-smoothstep(width-filter_m,width+filter_m,dist);
        float shoulder=1.-smoothstep(width+.07-filter_m,width+.135+filter_m,dist);
        vec3 base=mix(vec3(.152,.156,.15),vec3(.072,.067,.053),shoulder);
        c=mix(base,c*(.862+.221*dirt.g),stroke);
        light=night*c*(.08+.19*stroke);
        rough=.732;
    }else if(mat==34){
        vec2 panels_m=vec2(5.26,5.37);
        vec2 bays=p/panels_m;
        float slab=panels(bays,vec2(.489,.49));
        float taxi=panels(p/vec2(23.41,122.7),vec2(.416,.432));
        float tyres=texture(grain,p/vec2(18.9,176.3)).a;
        float age=room_seed(floor(bays),.676);
        float res=1.-smoothstep(.26,1.17,max(fwidth(bays.x),fwidth(bays.y)));
        vec2 service=p/vec2(76.3,124.8);
        float stain=texture(grain,service).a;
        float moisture=mix(.59+.24*slab,.675,res*.16)+.19*(dirt.g-.5);
        c*=moisture+.126*(tyres-.5)+.108*(taxi-.5)+.148*(age-.5)*res+.162*(stain-.5);
        light=night*vec3(.043,.036,.025)*(.53+.41*slab);
        rough=.758-.162*stain;
    }else if(mat==33){
        vec2 aperture=p/vec2(1.55,1.48);
        float holes=panels(aperture,vec2(.182,.274));
        c=mix(c,vec3(.051,.089,.108),holes*.87);
        light=night*vec3(.26,.416,.671)*(.096+.303*holes);
        rough=.52;
    }else if(mat==31){
        c*=.69+.307*panels(p/vec2(2.9,3.09),vec2(.482,.471));
        rough=.62;
    }else if(mat==32){
        vec2 grid=p/vec2(1.791,3.06);
        float framed=panels(grid,vec2(.443,.349));
        float shade=panels(grid+vec2(0.,.32),vec2(.46,.149));
        float dither=1.-smoothstep(.23,.87,max(fwidth(grid.x),fwidth(grid.y)));
        float roll=room_seed(floor(grid*.5),seed);
        c=mix(c*.909,vec3(.054,.086,.106),framed*(1.-shade*.68));
        c*=1.-shade*.136;
        light=framed*vec3(.144,.109,.071)*room_light(night,roll,dither,.26*room_use.x,p,seed);
        room_section(c,light,grid,vec2(1.791,3.06),VIEW,NORMAL,VIEW_MATRIX[1].xyz,seed,.0,framed,range_m);
        rough=.46;
    }else if(mat==25){
        c*=.74+.27*panels(p/vec2(.671,.671),vec2(.45,.457));
    }
    c*=.91+.129*dirt.r+.04*fine*(dirt.a-.5);
    float high=max(0.,origin_height+INV_VIEW_MATRIX[3].y+.45*(mat3(INV_VIEW_MATRIX)*VERTEX).y);
    float trans=exp(-range_m*extinction*exp(-high*.000155));
    ALBEDO=c*trans*mix(1.,.831,wet);
    EMISSION=trans*(light+c*night*.069)+(1.-trans)*airlight(haze,normalize(mat3(INV_VIEW_MATRIX)*VERTEX),extinction);
    ROUGHNESS=clamp(rough-.21*wet,.115,.995);
    METALLIC=metal;
    SPECULAR=.307+shine;
    SURFACE_LIGHT;
#ifdef LANDMARK_OVERLAP
    // Complementary, deterministic screen coverage. This is also used
    // in the shadow pass. Only the overlap variant needs fragment kill,
    // keeping the ordinary material eligible for the solid depth pass.
    vec2 pixel=floor(FRAGCOORD.xy);
    float edge=fract(52.9829189*fract(dot(pixel,vec2(.06711056,.00583715))));
    if((edge<lod_mix.x)!=(lod_mix.y>.5))discard;
#endif
}
