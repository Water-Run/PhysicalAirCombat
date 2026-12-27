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
uniform float backlight = 0.0;
uniform bool cockpit = false;
uniform bool stencilled = false;
uniform bool has_grain = false;
uniform mat4 reference;
uniform vec4 outlet=vec4(0.);
uniform vec3 spar; // inboard, shared seam, outboard
uniform vec4 ribs[10]; // x, leading z, trailing z, y
uniform int rib_count=0;
uniform sampler2D rails : filter_nearest, repeat_disable;
uniform float hinge_u=-1.;
uniform sampler2D skeleton : filter_nearest,repeat_disable;
uniform int member=-1;
uniform int inspection=0;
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
varying vec3 location;
varying float cavity;
varying vec2 grid;
varying float diagnostic;
varying float material_heat;

vec3 lattice(vec3 p,int id) {
    vec4 center=texelFetch(skeleton,ivec2(0,id),0);
    vec3 half_dim=texelFetch(skeleton,ivec2(1,id),0).xyz;
    if(half_dim.x<=0.)return vec3(0.);
    int dir=int(center.w);
    vec3 uvw=clamp((p-center.xyz)/(2.*max(half_dim,vec3(.001)))+.5,vec3(0.),vec3(1.));
    if(dir==1)uvw=uvw.yzx;
    else if(dir==2)uvw=uvw.zxy;
    float k=uvw.x*5.;
    int j=clamp(int(k),0,4);
    float ratio=k-float(j);
    vec3 shift=vec3(0.);
    float wsum=0.;
    for(int i=0;i<8;i++){
        float live=texelFetch(skeleton,ivec2(28+4*j+i,id),0).w;
        if(live<=0.001)continue;
        float w=((i&1)!=0?uvw.y:1.-uvw.y)*((i&2)!=0?uvw.z:1.-uvw.z)*((i&4)!=0?ratio:1.-ratio);
        vec3 dp=texelFetch(skeleton,ivec2(3+4*j+i,id),0).xyz;
        shift+=dp*w;
        wsum+=w;
    }
    return wsum>0.0001 ? shift/wsum : vec3(0.);
}

vec3 airframe(vec3 p,int id){
    vec3 local=lattice(p,id);
    if(id>2 || detached_piece)return local;
    // Identical overlap field at the seams of the three fuselage meshes.
    // A disconnected end never pulls the remaining centre section.
    vec4 keel=texelFetch(skeleton,ivec2(0,0),0);
    vec3 extent_=texelFetch(skeleton,ivec2(1,0),0).xyz;
    int neighbour=p.z<keel.z?1:2;
    vec3 size_=texelFetch(skeleton,ivec2(1,neighbour),0).xyz;
    if(size_.x<=0.||extent_.z<=0.)return local;
    float t=smoothstep(.70,1.14,abs(p.z-keel.z)/extent_.z);
    return mix(id==0?local:lattice(p,0),id==neighbour?local:lattice(p,neighbour),t);
}

vec3 analytic_colour(float value){
    float x=clamp(value,0.,1.);
    vec3 low=mix(vec3(.005,.019,.13),vec3(.025,.35,.85),smoothstep(0.,.33,x));
    vec3 mid=mix(low,vec3(.043,.881,.614),smoothstep(.31,.54,x));
    vec3 warm=mix(mid,vec3(1.,.678,.031),smoothstep(.53,.761,x));
    return mix(warm,vec3(.908,.04,.009),smoothstep(.68,.974,x));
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
    vec3 tangent=vec3(1.,0.,0.)+dx,along=vec3(0.,0.,1.)+dz;
    vec3 up=vec3(0.,1.,0.);
    n=normalize(cross(up,along)*n.x+cross(along,tangent)*n.y+cross(tangent,up)*n.z);
    vec3 dest=p+off;
    if(hinge_u>=0. && abs(angle)>.00001){
        vec3 pivot=vec3(p.x,rib.z,mix(rib.x,rib.y,hinge_u))+mix(le,te,hinge_u);
        vec3 axis=normalize(vec3(1.,sign_x*dr.z,sign_x*mix(dr.x,dr.y,hinge_u))+
                            sign_x*mix(front,back,hinge_u));
        vec3 delta=dest-pivot;
        float cosine=cos(angle),sine=sin(angle);
        dest=pivot+delta*cosine+cross(axis,delta)*sine+axis*dot(axis,delta)*(1.-cosine);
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
        vec4 sample_=texelFetch(skeleton,ivec2(2,member),0);
        material_heat=sample_.a;
        if(inspection==6)diagnostic=clamp(sample_.x*.5,0.,1.);
        if(inspection==4 && rib_count==0)diagnostic=.5;
    }
    if((structure_active || openings_only) && member>=0 && member<24 && !under_skin){
        opening_count=clamp(int(texelFetch(skeleton,ivec2(27,member),0).w),0,14);
    }
    if(structure_active && failure.w>.012 && member>=0 && !under_skin && !rigid_link){
        local_damage=material_loss(p,member);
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

float hash31(vec3 p) {
    p=fract(p*0.1031);
    p+=dot(p,p.zyx+31.27);
    return fract((p.x+p.y)*p.z);
}
float tear_noise(vec3 q) {
    vec3 base=floor(q);
    vec3 f=fract(q);
    f=f*f*(3.-2.*f);
    float k=0.;
    for(int j=0;j<8;j++){
        vec3 bit=vec3(float(j&1),float((j>>1)&1),float((j>>2)&1));
        vec3 w=mix(1.-f,f,bit);
        k+=hash31(base+bit)*w.x*w.y*w.z;
    }
    return k;
}
// Reconstruct a shared contour between surviving cell centres. Use the
// same material coordinates on the parent and loose sheet. The small
// roughness term perturbs a boundary only, never an intact patch.
vec2 sheet_sample(ivec2 index,int side){
    ivec2 cell=clamp(index,ivec2(0),ivec2(49,11));
    float strain=texelFetch(skeleton,cell+ivec2(0,36+12*side),0).a;
    return vec2(step(1.,strain),strain);
}
vec2 sheet_contour(vec2 uv,int side,vec3 material){
    vec2 address=uv*vec2(5.,12.)-.5;
    ivec2 index=ivec2(floor(address));
    vec2 f=fract(address);
    vec2 a=sheet_sample(index,side);
    vec2 b=sheet_sample(index+ivec2(1,0),side);
    vec2 c=sheet_sample(index+ivec2(0,1),side);
    vec2 d=sheet_sample(index+ivec2(1,1),side);
    vec2 field=mix(mix(a,b,f.x),mix(c,d,f.x),f.y);
    if(field.x>0. && field.x<1.){
        vec2 fringe=vec2(tear_noise(material*32.)-.5,tear_noise(material.zyx*23.+vec3(3.))-.5);
        vec2 t=clamp(f+fringe*vec2(.41,.23),vec2(0.),vec2(1.));
        field=mix(mix(a,b,t.x),mix(c,d,t.x),t.y);
    }
    return field;
}
void fragment(){
    if(cabin_cut.w>.5 && abs(location.x-cabin_cut.x)<.69 && abs(location.z-cabin_cut.z)<2.03)discard;
    float rupture=.0;
    if(panel_only && (rib_count<2 || abs(location.x)<spar.x || grid.y<-.002 || grid.y>1.002))discard;
    if(detached_piece){
        vec4 h=texelFetch(skeleton,ivec2(1,63),0);
        if(h.w>.5){
            vec4 origin=texelFetch(skeleton,ivec2(0,63),0);
            vec3 f=clamp(.5+.5*(location-origin.xyz)/max(h.xyz,vec3(.001)),vec3(0.),vec3(.99999));
            vec3 cell=origin.w<.5?f:(origin.w<1.5?f.yzx:f.zxy);
            ivec3 coord=ivec3(cell*vec3(12.,4.,4.));
            vec4 bits=texelFetch(skeleton,ivec2(2+coord.x,63),0);
            int damage=(int(bits[coord.y])>>(coord.z*4))&15;
            if(damage==15)discard;
            rupture=float(damage)/15.;
        }
    }
    if(structure_active && rib_count>1 && abs(location.x)>=spar.x && grid.y>=-.002 && grid.y<=1.002){
        int side=location.x<0.?0:1;
        vec2 sheet=sheet_contour(grid,side,location);
        if(sheet.x>=.5)discard;
        rupture=max(rupture,max(sheet.y,smoothstep(.12,.54,sheet.x)));
    }
    if(structure_active && member>=0 && rib_count==0 && !detached_piece){
        vec4 origin=texelFetch(skeleton,ivec2(0,member),0);
        vec3 h=texelFetch(skeleton,ivec2(1,member),0).xyz;
        vec3 f=clamp(.5+.5*(location-origin.xyz)/max(h,vec3(.001)),vec3(0.),vec3(.99999));
        vec3 cell=origin.w<.5?f:(origin.w<1.5?f.yzx:f.zxy);
        ivec3 coord=ivec3(cell*vec3(12.,4.,4.));
        vec4 bits=texelFetch(skeleton,ivec2(52+coord.x,member),0);
        int packed_bits=int(coord.y==0?bits.r:(coord.y==1?bits.g:(coord.y==2?bits.b:bits.a)));
        int damage=(packed_bits>>(coord.z*4))&15;
        if(damage==15)discard;
        rupture=float(damage)/15.;
    }
    // The outer sheet can open before the support underneath fails.
    // The local reference position follows the same lattice on detached
    // pieces and when seeking back and forth through a recording.
    if(opening_count>0) {
        vec3 origin=texelFetch(skeleton,ivec2(0,member),0).xyz;
        for(int k=0;k<opening_count;k++){
            vec4 patch=texelFetch(skeleton,ivec2(50+k,36+member),0);
            vec3 d=location-patch.xyz;
            // Resolve the radial difference between the simulation shell
            // and the curved fuselage paint in the same angular sector.
            if(member<=2 && dot(location.xy-origin.xy,patch.xy-origin.xy)>0.){
                vec2 radial=patch.xy-origin.xy;
                d.xy-=radial*dot(d.xy,radial)/max(.0001,dot(radial,radial));
            }
            float distance_m=length(d);
            if(distance_m>=patch.w*1.52)continue;
            float edge=patch.w*(.86+.28*tear_noise(location*39.));
            if(distance_m<edge)discard;
            rupture=max(rupture,1.-smoothstep(edge,edge+patch.w*.45,distance_m));
        }
    }
    vec4 ink=texture(paint,UV);
    vec3 dye=pow(max(COLOR.rgb,vec3(0.0)),vec3(2.2))*pigment;
    float dust=has_grain ? texture(grain,UV).r-0.675 : 0.0;
    float reflection=clamp(rough + dust*0.23,0.075,0.987);
    vec3 albedo=ink.rgb*dye*max(0.61,1.0+dust*.096);
    float light=clamp(cavity,0.0,1.0);
    float luminance=dot(ink.rgb,vec3(.2126,.7152,.0722));
    float detail=panel_scale*luminance + dust*.000086;
    // Derivative bump mapping works even on parametric surfaces without
    // a tangent chart. Fade subpixel scratches with the texture mip chain.
    vec3 dx=dFdx(VERTEX), dy=dFdy(VERTEX);
    vec3 r1=cross(dy,NORMAL), r2=cross(NORMAL,dx);
    float determinant_uv=dot(dx,r1);
    vec3 grad=sign(determinant_uv)*(dFdx(detail)*r1+dFdy(detail)*r2);
    vec3 before=NORMAL;
    if(abs(determinant_uv)>0.0000000000001)
        NORMAL=normalize(before-clamp(grad/max(abs(determinant_uv),.0000000000001),vec3(-.186),vec3(.186)));
    float soot=0.0;
    if(failure.w>0.001 || rupture>.01) {
        float fleck=hash31(floor(location*118.0));
        float damage=clamp(failure.w,0.0,1.0);
        float crush=smoothstep(.14,.88,max(rupture,local_damage));
        float cell_crack=tear_noise(location*vec3(6.,9.,7.)+fleck*.12);
        float scratch=tear_noise(location*vec3(9.,9.,34.));
        float peel=smoothstep(.05,.16,cell_crack*.67+scratch*.33+crush*.46-.71)*crush;
        albedo=mix(albedo,vec3(.352,.374,.393)*(.48+.69*fleck),peel);
        soot=smoothstep(.21,.96,damage)*(.31+.26*fleck)+crush*(.27+.41*cell_crack);
        soot=min(.94,soot);
        albedo=mix(albedo,vec3(.019,.014,.012),soot);
    }
    AO=0.17+0.83*light;
    AO_LIGHT_AFFECT=0.43;
    ALBEDO=albedo*mix(cockpit?.63:.81,1.0,light)*(1.-.84*rupture);
    METALLIC=stencilled?.036:metal;
    ROUGHNESS=clamp(reflection+soot*.23+panel_scale*(.27-luminance)*290.0,.067,.966);
    SPECULAR=cockpit?.354:.453;
    CLEARCOAT=lacquer;
    CLEARCOAT_ROUGHNESS=clamp(rough*.78,.099,.65);
    EMISSION=lamp+hot.rgb+albedo*(backlight+hot.w);
    bool store=store_field.x>.5;
    int display_mode=store?int(store_field.x+.5):inspection;
    if(display_mode==1){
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
        }
        vec3 tint=analytic_colour(field);
        if(display_mode==3){
            tint=mix(vec3(.013,.006,.037),vec3(.294,.161,.635),smoothstep(.0,.32,field));
            tint=mix(tint,vec3(.881,.108,.029),smoothstep(.264,.606,field));
            tint=mix(tint,vec3(1.,.922,.46),smoothstep(.576,.884,field));
        }
        if(store && field<0.)tint=vec3(.17,.19,.22);
        ALBEDO=tint*.461;EMISSION=tint*(.421+.35*light);METALLIC=0.;ROUGHNESS=.771;
    }
}
