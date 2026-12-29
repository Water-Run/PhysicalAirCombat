// SPDX-License-Identifier: GPL-3.0-or-later
// Shared by paint, glazing and the missing-material mask. All positions
// are in the undamaged airframe reference frame, including angled panes.
// Keep the strip and damage fields independent of the last three
// stations. Old tapes have empty spare rows and yield zero displacement.
// Auxiliary gear shares these slots only on aircraft without those stations.
int structure_row(int id){return id==38?31:(id<32?id:(id<35?id+29:id+26));}
vec3 lattice(vec3 p,int member_id) {
    int id=structure_row(member_id);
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
bool removed_surface(vec3 rest_pos,int body_id,bool has_grid,int cut_count,inout float rupture){
    if(has_grid){
        vec4 origin=texelFetch(skeleton,ivec2(0,structure_row(body_id)),0);
        vec3 h=texelFetch(skeleton,ivec2(1,structure_row(body_id)),0).xyz;
        vec3 f=clamp(.5+.5*(rest_pos-origin.xyz)/max(h,vec3(.001)),vec3(0.),vec3(.99999));
        vec3 cell=origin.w<.5?f:(origin.w<1.5?f.yzx:f.zxy);
        ivec3 coord=ivec3(cell*vec3(12.,4.,4.));
        vec4 bits=texelFetch(skeleton,ivec2(52+coord.x,structure_row(body_id)),0);
        int packed_bits=int(coord.y==0?bits.r:(coord.y==1?bits.g:(coord.y==2?bits.b:bits.a)));
        int damage=(packed_bits>>(coord.z*4))&15;
        if(damage==15)return true;
        rupture=float(damage)/15.;
    }
    // The outer sheet can open before the support underneath fails.
    // The local reference position follows the same lattice on detached
    // pieces and when seeking back and forth through a recording.
    if(cut_count>0) {
        vec3 origin=texelFetch(skeleton,ivec2(0,structure_row(body_id)),0).xyz;
        for(int k=0;k<cut_count;k++){
            vec4 patch=texelFetch(skeleton,ivec2(50+k,36+body_id),0);
            vec3 d=rest_pos-patch.xyz;
            // Resolve the radial difference between the simulation shell
            // and the curved fuselage paint in the same angular sector.
            if(body_id<=2 && dot(rest_pos.xy-origin.xy,patch.xy-origin.xy)>0.){
                vec2 radial=patch.xy-origin.xy;
                d.xy-=radial*dot(d.xy,radial)/max(.0001,dot(radial,radial));
            }
            float distance_m=length(d);
            if(distance_m>=patch.w*1.52)continue;
            float edge=patch.w*(.86+.28*tear_noise(rest_pos*39.));
            if(distance_m<edge)return true;
            rupture=max(rupture,1.-smoothstep(edge,edge+patch.w*.45,distance_m));
        }
    }
    return false;
}

float fragment_damage(vec3 model_point){
        // Detached mask at (48..61,60), matching Rig.FRAGMENT_MASK.
        vec4 h=texelFetch(skeleton,ivec2(49,60),0);
        if(h.w>.5){
            vec4 origin=texelFetch(skeleton,ivec2(48,60),0);
            vec3 f=clamp(.5+.5*(model_point-origin.xyz)/max(h.xyz,vec3(.001)),vec3(0.),vec3(.99999));
            vec3 cell=origin.w<.5?f:(origin.w<1.5?f.yzx:f.zxy);
            ivec3 coord=ivec3(cell*vec3(12.,4.,4.));
            vec4 bits=texelFetch(skeleton,ivec2(50+coord.x,60),0);
            int damage=(int(bits[coord.y])>>(coord.z*4))&15;
            return float(damage)/15.;
        }
    return 0.;
}
