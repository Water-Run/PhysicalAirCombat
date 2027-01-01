// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D paint : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec3 pigment = vec3(1.0);
uniform vec3 lamp = vec3(0.0);
uniform float metal : hint_range(0,1) = 0.2;
uniform float rough : hint_range(0,1) = 0.56;
uniform float panel_scale = 0.0;
uniform float lacquer = 0.0;
uniform float finish_age = 0.0;
uniform sampler2D rain_flux : hint_default_black, filter_nearest, repeat_disable;
uniform float backlight = 0.0;
uniform bool cockpit = false;
uniform bool stencilled = false;
uniform bool has_grain = false;
uniform bool finish_map = false;
uniform bool both_faces = false; // lining sheet, same coat on either side
uniform mat4 reference;
uniform vec4 outlet=vec4(0.);
uniform vec3 spar; // inboard, shared seam, outboard
uniform vec4 bearing_zone=vec4(0.); // span, chord fraction, half width, transition
uniform vec4 ribs[10]; // x, leading z, trailing z, y
uniform int rib_count=0;
uniform sampler2D rails : filter_nearest, repeat_disable;
uniform float hinge_u=-1.;
uniform float blade_tip=0.;
varying float blade_coordinate;
uniform vec2 flap_track=vec2(1.,0.);
uniform sampler2D skeleton : filter_nearest,repeat_disable;
uniform int member=-1;
uniform int inspection=0;
// Internal tank walls in section view. A negative fraction means there
// is no measurement for this aircraft or replay frame.
uniform float fuel_fraction=-1.;
uniform vec4 fuel_plane=vec4(0.);
uniform bool interior=false;
uniform bool structure_active=false;
uniform bool openings_only=false;
uniform bool detached_piece=false;
uniform bool panel_only=false;
uniform bool rigid_link=false;
uniform bool under_skin=false;
varying float local_damage;
varying flat int opening_count;
uniform float skin_temperature=0.;
// Loaded tyre, see tyre_shape.gd. Both in the frame of this mesh.
uniform vec4 casing=vec4(0.); // axle y and z, bead radius, outer radius
uniform vec4 footprint=vec4(0.); // ground plane, see ground() there

instance uniform vec3 modal : instance_index(0);
instance uniform vec4 hot : instance_index(1);
instance uniform vec4 failure : instance_index(2);
instance uniform vec3 extent : instance_index(3);
instance uniform vec3 c0 : instance_index(4);
instance uniform vec3 c1 : instance_index(5);
instance uniform vec3 c2 : instance_index(6);
instance uniform vec3 c3 : instance_index(7);
instance uniform vec3 c4 : instance_index(8);
instance uniform vec3 c5 : instance_index(9);
instance uniform vec3 c6 : instance_index(10);
instance uniform vec3 c7 : instance_index(11);
instance uniform vec4 cabin_cut : instance_index(12);
// x mode, y airflow temperature proxy, z dynamic pressure (Pa),
// w attachment demand/capacity. Unrecorded channels are negative.
instance uniform vec4 store_field : instance_index(13);
// Strain of the three loaded sections and the axial half-length.
instance uniform vec4 store_damage : instance_index(14);
varying vec3 location;
varying float cavity;
varying vec2 grid;
varying float diagnostic;
varying float material_heat;

#include "res://shaders/airframe.gdshaderinc"

vec3 analytic_colour(float value){
    float x=clamp(value,0.,1.);
    vec3 low=mix(vec3(.005,.019,.13),vec3(.025,.35,.85),smoothstep(0.,.33,x));
    vec3 mid=mix(low,vec3(.043,.881,.614),smoothstep(.31,.54,x));
    vec3 warm=mix(mid,vec3(1.,.678,.031),smoothstep(.53,.761,x));
    return mix(warm,vec3(.908,.04,.009),smoothstep(.68,.974,x));
}

// Interpolate the peak load ratio at the eight neighbouring frame
// corners. Missing ties never carry load across a rendered hole.
float local_load(vec3 p,int row){
    vec4 c=texelFetch(skeleton,ivec2(0,row),0);
    vec3 h=max(texelFetch(skeleton,ivec2(1,row),0).xyz,vec3(.001));
    vec3 uvw=clamp((p-c.xyz)/(2.*h)+.5,vec3(0.),vec3(1.));
    if(int(c.w)==1)uvw=uvw.yzx;
    else if(int(c.w)==2)uvw=uvw.zxy;
    float s=uvw.x*5.;
    int j=clamp(int(s),0,4);
    uvw.x=s-float(j);
    float value=0.;
    for(int i=0;i<8;i++){
        int index=4*j+i;
        float enabled=texelFetch(skeleton,ivec2(28+index,row),0).w;
        if(enabled<.001)continue;
        vec3 weight=mix(1.-uvw,uvw,vec3(float((i>>2)&1),float(i&1),float((i>>1)&1)));
        value+=weight.x*weight.y*weight.z*texelFetch(skeleton,ivec2(3+index,row),0).w;
    }
    return value;
}

vec3 skin_displacement(vec3 p) {
    vec3 w = clamp((p-failure.xyz) / (2.0*max(extent,vec3(0.007)))+0.5,vec3(-0.2),vec3(1.2));
    vec3 front = mix(mix(c0,c1,w.x),mix(c2,c3,w.x),w.y);
    vec3 aft = mix(mix(c4,c5,w.x),mix(c6,c7,w.x),w.y);
    return mix(front,aft,w.z);
}

// Differential of the actual deformed material surface. Both edges are
// sampled from the same beam stations as the hinge bearings and hardpoints.
vec3 carry(in vec3 p,inout vec3 n,float angle,out vec2 material_uv) {
    float x=clamp(abs(p.x),spar.x,spar.z);
    int row=p.x<0.?0:2;
    float sign_x=p.x<0.?-1.:1.;
    bool inner=x<spar.y;
    float spacing=(inner?spar.y-spar.x:spar.z-spar.y)*.2;
    float position=(inner?0.:5.)+(x-(inner?spar.x:spar.y))/spacing;
    int i=clamp(int(position),0,9);
    float u=clamp(position-float(i),0.,1.);
    vec3 a=texelFetch(rails,ivec2(i,row),0).xyz;
    vec3 b=texelFetch(rails,ivec2(i+1,row),0).xyz;
    vec3 c=texelFetch(rails,ivec2(i,row+1),0).xyz;
    vec3 d=texelFetch(rails,ivec2(i+1,row+1),0).xyz;
    vec3 le=mix(a,b,u),te=mix(c,d,u);
    vec3 front=(b-a)/spacing,back=(d-c)/spacing;
    int r=1;
    for(int j=1;j<9;j++){
        if (j>=rib_count-1 || x<=ribs[j].x)break;
        r=j+1;
    }
    vec4 q=ribs[r-1],s=ribs[r];
    vec3 dr=(s.yzw-q.yzw)/max(.0001,s.x-q.x);
    vec3 rib=q.yzw+dr*(x-q.x);
    float chord=max(.005,rib.y-rib.x);
    float v=clamp((p.z-rib.x)/chord,-.28,1.28);
    material_uv=vec2(position,v);
    vec3 off=mix(le,te,v);
    vec3 dz=(te-le)/chord;
    vec3 dx=sign_x*(mix(front,back,v)-dz*mix(dr.x,dr.y,v));
    float d_bay=abs(x-bearing_zone.x);
    if(bearing_zone.z>0. && d_bay<bearing_zone.z+bearing_zone.w){
        float loc=5.+5.*(bearing_zone.x-spar.y)/(spar.z-spar.y);
        int k=clamp(int(loc),5,9);
        vec3 anchor=mix(mix(texelFetch(rails,ivec2(k,row),0).xyz,texelFetch(rails,ivec2(k+1,row),0).xyz,loc-float(k)),
            mix(texelFetch(rails,ivec2(k,row+1),0).xyz,texelFetch(rails,ivec2(k+1,row+1),0).xyz,loc-float(k)),bearing_zone.y);
        float ratio=clamp((d_bay-bearing_zone.z)/bearing_zone.w,0.,1.);
        float w=ratio*ratio*(3.-2.*ratio);
        float dw=6.*ratio*(1.-ratio)*sign(x-bearing_zone.x)*sign_x/bearing_zone.w;
        dx=dx*w+(off-anchor)*dw;
        dz*=w;
        off=mix(anchor,off,w);
    }
    vec3 tangent=vec3(1.,0.,0.)+dx,along=vec3(0.,0.,1.)+dz;
    vec3 up=vec3(0.,1.,0.);
    n=normalize(cross(up,along)*n.x+cross(along,tangent)*n.y+cross(tangent,up)*n.z);
    vec3 dest=p+off;
    if(hinge_u>=0. && abs(angle)>.00001){
        vec3 pivot=vec3(p.x,rib.z,mix(rib.x,rib.y,hinge_u))+mix(le,te,hinge_u);
        vec3 axis=normalize(vec3(1.,sign_x*dr.z,sign_x*mix(dr.x,dr.y,hinge_u))+
                            sign_x*mix(front,back,hinge_u));
        vec3 delta=dest-pivot;
        float cosine=cos(angle*flap_track.x),sine=sin(angle*flap_track.x);
        dest=pivot+delta*cosine+cross(axis,delta)*sine+axis*dot(axis,delta)*(1.-cosine);
        dest.z+=sin(angle)*chord*flap_track.y;
        n=n*cosine+cross(axis,n)*sine+axis*dot(axis,n)*(1.-cosine);
    }
    return dest-p;
}

float material_loss(vec3 p,int id){
    vec4 center=texelFetch(skeleton,ivec2(0,id),0);
    vec3 h=texelFetch(skeleton,ivec2(1,id),0).xyz;
    vec3 g=clamp((p-center.xyz)/(2.*max(h,vec3(.001)))+.5,vec3(0.),vec3(1.));
    if(center.w>.5)g=center.w<1.5?g.yzx:g.zxy;
    int cell=clamp(int(g.x*5.),0,4);
    vec3 t=vec3(g.yz,g.x*5.-float(cell));
    float retained=0.;
    for(int k=0;k<8;k++){
        float load=texelFetch(skeleton,ivec2(28+4*cell+k,id),0).w;
        retained+=load*((k&1)!=0?t.x:1.-t.x)*((k&2)!=0?t.y:1.-t.y)*((k&4)!=0?t.z:1.-t.z);
    }
    return clamp(1.-retained,0.,1.);
}

void vertex(){
    blade_coordinate=VERTEX.x;
    if(casing.w>0. && footprint.z>0.){
        float height=footprint.z-VERTEX.x*footprint.w;
        vec2 q=VERTEX.yz-casing.xy;
        float rho=length(q),depth=dot(q,footprint.xy);
        if(rho>casing.z && depth>0. && height<casing.w){
            float over=sqrt(max(casing.w*casing.w-rho*rho+depth*depth,0.))-height;
            if(over>0.)VERTEX.yz-=footprint.xy*over*clamp((rho-casing.z)/(casing.w-casing.z),0.,1.);
        }
    }
    local_damage=0.;
    opening_count=0;
    vec3 p = (reference * vec4(VERTEX,1.0)).xyz;
    location=p;
    vec3 offset = vec3(0.0);
    grid=vec2(0.);
    diagnostic=.0;
    material_heat=.0;
    mat3 to_mesh = transpose(mat3(reference));
    if (rib_count>1) {
        vec3 n=mat3(reference)*NORMAL;
        offset=carry(p,n,modal.x,grid);
        if(structure_active && abs(p.x)<spar.x){
            // The long root extension shares the body displacement field
            // at the cockpit, blending out to the actual moving wing seam.
            float weight=smoothstep(.50*spar.x,spar.x,abs(p.x));
            offset=mix(airframe(p,0),offset,weight);
        }
        // A gear leaf cut from a deforming wing rotates in the local
        // hinge frame. R*(offset + R^-1*d - d) keeps the pin at d.
        if(rigid_link)offset+=modal;
        NORMAL=normalize(to_mesh*n);
        if(structure_active && inspection==4){
            int side=p.x<0.?0:1;
            vec4 force=texelFetch(skeleton,ivec2(clamp(int(grid.x),0,9),32+side),0);
            diagnostic=.5+.47*tanh(force.x*.000078);
        }
    } else if(rigid_link){
        offset=vec3(0.);
    } else if(structure_active && member>=0){
        offset=airframe(p,member);
    } else if (failure.w>0.00001) {
        vec3 change=skin_displacement(p);
        offset+=change;
        // Transform normals with the local inverse-transpose Jacobian.
        vec3 a=skin_displacement(p+vec3(0.012,0.0,0.0))-change;
        vec3 b=skin_displacement(p+vec3(0.0,0.012,0.0))-change;
        vec3 c=skin_displacement(p+vec3(0.0,0.0,0.012))-change;
        mat3 jac=mat3(1.0)+mat3(a,b,c)*(1.0/0.012);
        if(abs(determinant(jac))>0.015){
            NORMAL=normalize(to_mesh*transpose(inverse(jac))*mat3(reference)*NORMAL);
        }
    }
    if(structure_active && member>=0){
        vec4 sample_=texelFetch(skeleton,ivec2(2,structure_row(member)),0);
        material_heat=sample_.a;
        if(inspection==6 || inspection==3){
            int row=structure_row(member);
            vec4 origin=texelFetch(skeleton,ivec2(20+member,35),0);
            // Older recordings carry force in N, not local utilisation.
            if(origin.w<.5)diagnostic=clamp(sample_.x,0.,1.);
            else if(inspection==6)diagnostic=local_load(p,row);
            else{
                vec4 hot_spot=texelFetch(skeleton,ivec2(20+member,34),0);
                vec3 extent_m=max(texelFetch(skeleton,ivec2(1,row),0).xyz,vec3(.08));
                vec3 d=(p-hot_spot.xyz)/(.32+extent_m*.62);
                float hot_core=exp(-.72*dot(d,d));
                bool engine=member==7 || member==8 || (member>=16 && member<24);
                if(engine){
                    float axial=(p.z-texelFetch(skeleton,ivec2(0,row),0).z)/extent_m.z;
                    hot_core=max(hot_core,smoothstep(-.88,.76,axial));
                }
                material_heat=max(sample_.a*.15,hot_spot.w*hot_core);
            }
        }
        if(inspection==4 && (rib_count==0 || abs(p.x)<spar.x)){
            vec4 field=texelFetch(skeleton,ivec2(10+member,32),0);
            // Surface pressure in Pa, signed in the member's normal
            // direction. A missing record from a legacy tape is neutral.
            float normal_load=(member==11 || member==12)?field.x:field.y;
            diagnostic=.5+.47*tanh(0.000078*normal_load/max(.001,field.w));
        }
    }
    if((structure_active || openings_only) && member>=0 && member<24 && !under_skin){
        opening_count=clamp(int(texelFetch(skeleton,ivec2(27,member),0).w),0,14);
    }
    if(structure_active && failure.w>.012 && member>=0 && !under_skin && !rigid_link){
        local_damage=material_loss(p,structure_row(member));
        float buckle=smoothstep(.17,.88,local_damage);
        float wrinkle=.59*sin(21.*p.z+13.*p.x)+.41*sin(39.*p.z-14.*p.y);
        offset+=normalize(mat3(reference)*NORMAL)*buckle*(wrinkle*.026-.019);
    }
    if(outlet.w>.001){
        float run=clamp(((p.z-outlet.z)/outlet.w-.18)/.82,0.,1.);
        float travel=mix(-.117,.012,clamp(modal.x,0.,1.));
        offset.xy+=(p.xy-outlet.xy)*travel*run;
        offset.z-=run*travel*travel*outlet.w*.24;
    }
    VERTEX+=to_mesh*offset;
    cavity=COLOR.a;
}

#include "res://shaders/wing_sheet.gdshaderinc"
// The inside of a skin panel carries primer. Panel lines, stains and national
// markings belong to the outer face.
vec3 primer_coat(float light,float dust){
    return vec3(.084,.119,.116)*(.72+.28*light+.063*dust);
}

void fragment(){
    if(blade_tip>0. && blade_coordinate>blade_tip)discard;
    if(cabin_cut.w>.5 && abs(location.x-cabin_cut.x)<.69 && abs(location.z-cabin_cut.z)<2.03)discard;
    float rupture=.0;
    if(panel_only && (rib_count<2 || abs(location.x)<spar.x || grid.y<-.002 || grid.y>1.002))discard;
    if(detached_piece){
        rupture=fragment_damage(location);
        if(rupture>=1.)discard;
    }
    if(structure_active && rib_count>1 && abs(location.x)>=spar.x && grid.y>=-.002 && grid.y<=1.002){
        int side=location.x<0.?0:1;
        vec2 sheet=sheet_contour(grid,side,location);
        if(sheet.x>=.5)discard;
        rupture=max(rupture,max(sheet.y,smoothstep(.12,.54,sheet.x)));
    }
    float backing=0.;
    if(opening_count>0 && (tail_count>1 || (structure_active && has_wing_sheet(member)))){
        // Unlike the main wing the tail still uses the volume cells.
        // Nothing in the one-sided paint test can restore a lost cell.
        if(tail_count>1 && structure_active && !detached_piece &&
           removed_surface(location,member,true,0,rupture))discard;
        if(sheet_peeled(location,member,opening_count,rupture,backing))discard;
    }else if(removed_surface(location,member,structure_active && member>=0 && rib_count==0 && !detached_piece,opening_count,rupture))discard;
    vec4 ink=texture(paint,UV);
    vec3 dye=pow(max(COLOR.rgb,vec3(0.0)),vec3(2.2))*pigment;
    // Packed sheet finish in linear space. Decals only change albedo.
    vec3 finish=has_grain ? texture(grain,UV).rgb : vec3(.675,0.,.5);
    float dust=finish.r-(finish_map?.502:.675);
    float bare=finish_map?finish.g:0.;
    float pitch_m=max(length(dFdx(location)),length(dFdy(location)));
    float near_detail=1.-smoothstep(.0018,.013,pitch_m);
    float micro=0.;
    if(!cockpit && near_detail>.001){
        // A six millimetre grain scale also works on unwrapped pylons
        // and engines. Fade before the screen-space Nyquist limit.
        micro=(tear_noise(location*148.)-.5)*near_detail;
    }
    float reflection=clamp(rough+dust*(finish_map?.88:.23)+micro*.115,0.075,0.987);
    vec3 albedo=ink.rgb*dye*max(0.61,1.0+dust*.096);
    // Seen through an open wheel bay, from under a raised spoiler or on the
    // inner side of a door. finish_map marks the painted airframe skin.
    bool inner_face=finish_map && !both_faces && !cockpit && !FRONT_FACING;
    if(inner_face){
        albedo=primer_coat(clamp(cavity,0.,1.),dust);
        reflection=clamp(.66+dust*.23+micro*.115,.075,.987);
        bare=0.;
    }
    if(finish_age>0. && !inner_face && !cockpit && !under_skin && metal<.7 && inspection==0){
        float fade=finish_age*(.69+.24*tear_noise(location*1.51)+.07*near_detail);
        float grey=dot(albedo,vec3(.23,.68,.09));
        albedo=mix(albedo,vec3(grey),.12*fade);
        albedo=mix(albedo,vec3(.46,.45,.418),.058*fade);
        albedo*=1.-.065*fade*(1.-cavity);
        reflection=mix(reflection,.83,.24*fade);
    }
    float light=clamp(cavity,0.0,1.0);
    float luminance=dot(ink.rgb,vec3(.2126,.7152,.0722));
    // Evaluate both gradients before picking the illuminated face. A cut
    // sheet can leave opposite faces and discarded cells in one pixel
    // quad. Differentiating the face selection left black blocks on Metal.
    float grain_height=dust*.000086+micro*.000063;
    vec2 detail=vec2(panel_scale*(finish_map?finish.b:luminance)+grain_height,grain_height);
    // Derivative bump mapping works even on parametric surfaces without
    // a tangent chart. Fade subpixel scratches with the texture mip chain.
    vec3 dx=dFdx(VERTEX), dy=dFdy(VERTEX);
    vec3 r1=cross(dy,NORMAL), r2=cross(NORMAL,dx);
    float determinant_uv=dot(dx,r1);
    vec2 slope_x=dFdx(detail),slope_y=dFdy(detail);
    vec3 grad=sign(determinant_uv)*((inner_face?slope_x.y:slope_x.x)*r1+
                                   (inner_face?slope_y.y:slope_y.x)*r2);
    vec3 before=NORMAL;
    if(abs(determinant_uv)>0.0000000000001)
        NORMAL=normalize(before-clamp(grad/max(abs(determinant_uv),.0000000000001),vec3(-.186),vec3(.186)));
    float soot=0.0;
    if(failure.w>0.001 || rupture>.01 || material_heat>.01) {
        float fleck=hash31(floor(location*118.0));
        float crush=smoothstep(.14,.88,max(rupture,local_damage));
        float cell_crack=tear_noise(location*vec3(6.,9.,7.)+fleck*.12);
        float scratch=tear_noise(location*vec3(9.,9.,34.));
        float peel=smoothstep(.05,.16,cell_crack*.67+scratch*.33+crush*.46-.71)*crush;
        albedo=mix(albedo,vec3(.352,.374,.393)*(.48+.69*fleck),peel);
        // An overload scrapes the coating. Soot needs combustion at
        // this surface, independent of the parent member's health.
        bare=max(bare,peel);
        albedo*=1.-.17*crush*cell_crack;
        if(structure_active && member>=0){
            vec4 exposure=texelFetch(skeleton,ivec2(member,60),0);
            vec3 offset=location-exposure.xyz;
            float distance2=dot(offset,offset);
            soot=(.63+.31*fleck)*exp(-3.14159*distance2/max(.00001,exposure.w));
            soot*=smoothstep(.00001,.001,exposure.w);
            albedo=mix(albedo,vec3(.019,.014,.012),soot);
        }
    }
    AO=0.17+0.83*light;
    AO_LIGHT_AFFECT=0.43;
    ALBEDO=albedo*mix(cockpit?.63:.81,1.0,light)*(1.-.34*rupture);
    // Looking through one lost facing exposes the primer, not the
    // national markings on the exterior of the opposite sheet.
    if(backing>0. && !FRONT_FACING){
        ALBEDO=mix(ALBEDO,primer_coat(light,dust),smoothstep(.0,.32,backing));
    }
    METALLIC=stencilled || inner_face?.036:mix(metal,.87,bare)*(1.-soot*.91);
    float stain=finish_map?.0:panel_scale*(.27-luminance)*290.0;
    ROUGHNESS=clamp(mix(reflection,.32,bare)+soot*.23+stain,.067,.966);
    SPECULAR=cockpit?.354:.453;
    CLEARCOAT=(inner_face?0.:lacquer)*(1.-bare)*(1.-soot);
    CLEARCOAT_ROUGHNESS=clamp(rough*.78,.099,.65);
    if(!cockpit && !under_skin && !interior && !detached_piece && inspection==0 && FRONT_FACING){
        // Equilibrium coverage. Project liquid mass flux onto the actual
        // deformed facing, then allow faster runoff at high airspeed.
        vec4 water=texelFetch(rain_flux,ivec2(0),0);
        float flux=max(0.,dot(water.xyz,mat3(INV_VIEW_MATRIX)*before));
        float film=(1.-exp(-540.*flux/(1.+.027*water.w)))*(1.-soot);
        // Water F0 ~ 0.020 vs. 0.040 for the dielectric overcoat. Keep
        // the substrate metallicity, and replace rather than stack coats.
        ALBEDO*=1.-.107*film*(1.-METALLIC);
        ROUGHNESS=mix(ROUGHNESS,min(ROUGHNESS,.29),film*.65);
        CLEARCOAT=mix(CLEARCOAT,.51,film);
        CLEARCOAT_ROUGHNESS=mix(CLEARCOAT_ROUGHNESS,.112,film);
    }
    // Broaden subpixel GGX highlights with the pixel's normal variance.
    vec3 nx=dFdx(NORMAL),ny=dFdy(NORMAL);
    float variance=min(.075,.18*(dot(nx,nx)+dot(ny,ny)));
    vec2 width2=vec2(ROUGHNESS,CLEARCOAT_ROUGHNESS);
    width2*=width2;
    vec2 filtered=sqrt(sqrt(width2*width2+variance));
    ROUGHNESS=filtered.x;
    CLEARCOAT_ROUGHNESS=filtered.y;
    EMISSION=lamp+hot.rgb+albedo*(backlight+hot.w);
    bool store=store_field.x>.5;
    int display_mode=store?int(store_field.x+.5):inspection;
    if(display_mode==5 && fuel_fraction>=0.){
        // A pressure surface per closed vessel or rib bay. Old recordings
        // with only a scalar level retain the colour-only representation.
        float wet=fuel_fraction;
        float rim=0.;
        if(dot(fuel_plane.xyz,fuel_plane.xyz)>.5){
            vec3 at=location-vec3(0.,0.,reference[3].z);
            float head=dot(at,fuel_plane.xyz)+fuel_plane.w;
            float aa=max(fwidth(head),.001);
            wet=smoothstep(-aa,aa,head);
            rim=1.-smoothstep(.002,.002+aa,abs(head));
        }
        vec3 ink=mix(vec3(.145,.092,.043),vec3(.009,.335,.409),wet);
        ALBEDO=mix(ink,vec3(.47,.98,.88),rim)*(.55+.45*light);
        EMISSION=ink*.27+vec3(.19,.69,.53)*rim;
        METALLIC=.16;ROUGHNESS=.54;
    }else if(display_mode==1){
        ALBEDO=vec3(.652,.684,.713)*(.47+.53*light);
        METALLIC=.035;ROUGHNESS=.71;EMISSION=vec3(0.);
    }else if(display_mode==2){
        vec3 chart_normal=cross(dFdy(VERTEX),dFdx(VERTEX));
        if(dot(chart_normal,chart_normal)>.000000000001)NORMAL=normalize(chart_normal);
        ALBEDO=.14+.44*abs(NORMAL);
        ROUGHNESS=.85;METALLIC=.084;EMISSION=vec3(0.);
    }else if(display_mode==3 || display_mode==4 || display_mode==6){
        float field=display_mode==3?max(skin_temperature,material_heat):diagnostic;
        if(store){
            field=display_mode==3?store_field.y:(display_mode==4?store_field.z/100000.:store_field.w);
            if(display_mode==6 && store_damage.w>0.){
                float station=(location.z-store_field.z)/store_damage.w;
                float strain=station<-.57?store_damage.x:(station<.64?store_damage.y:store_damage.z);
                field=max(field,strain);
            }
        }
        vec3 tint=analytic_colour(field);
        if(display_mode==3){
            tint=mix(vec3(.013,.006,.037),vec3(.294,.161,.635),smoothstep(.0,.32,field));
            tint=mix(tint,vec3(.881,.108,.029),smoothstep(.264,.606,field));
            tint=mix(tint,vec3(1.,.922,.46),smoothstep(.576,.884,field));
        }
        if(display_mode==6){
            float x=clamp(field,0.,1.);
            tint=mix(vec3(.008,.22,.08),vec3(.085,.91,.23),smoothstep(.0,.23,x));
            tint=mix(tint,vec3(.995,.82,.032),smoothstep(.21,.59,x));
            tint=mix(tint,vec3(1.,.17,.009),smoothstep(.57,.83,x));
            tint=mix(tint,vec3(.91,.008,.014),smoothstep(.79,1.,x));
        }
        if(store && field<0.)tint=vec3(.17,.19,.22);
        ALBEDO=tint*.461;EMISSION=tint*(.421+.35*light);METALLIC=0.;ROUGHNESS=.771;
    }
}
