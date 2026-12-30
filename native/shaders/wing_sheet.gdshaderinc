// SPDX-License-Identifier: GPL-3.0-or-later
// Intact reference geometry and the live wing use exactly the same loss field.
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

// The strip positions and material cells are stored together. Older
// packets with just circular openings keep the legacy fallback.
bool has_wing_sheet(int id){
    if(id<3 || id>6 || rib_count<2)return false;
    return abs(texelFetch(skeleton,ivec2(0,34+(id-3)%2),0).x)>.0001;
}

float beam_height(float x){
    float span=clamp(abs(x),spar.x,spar.z);
    int r=1;
    for(int j=1;j<9;j++){
        if(j>=rib_count-1 || span<=ribs[j].x)break;
        r=j+1;
    }
    vec4 a=ribs[r-1],b=ribs[r];
    return mix(a.w,b.w,(span-a.x)/max(.0001,b.x-a.x));
}

// A shear opening describes a loss of *one* facing. Propagating its
// radius through the airfoil could erase both sheets around an intact
// load-bearing spar. Through-loss already comes from sheet_contour().
bool sheet_peeled(vec3 p,int id,int count,inout float damage,out float backing){
    backing=0.;
    float height=p.y-beam_height(p.x);
    for(int k=0;k<count;k++){
        vec4 patch=texelFetch(skeleton,ivec2(50+k,36+id),0);
        float d=length(p-patch.xyz);
        if(d>=patch.w*1.52)continue;
        float edge=patch.w*(.86+.28*tear_noise(p*39.));
        bool same=(height>=0.)==(patch.y>=beam_height(patch.x));
        if(same && d<edge)return true;
        float rim=1.-smoothstep(edge,edge+patch.w*.45,d);
        if(same)damage=max(damage,rim);
        else backing=max(backing,rim);
    }
    return false;
}
