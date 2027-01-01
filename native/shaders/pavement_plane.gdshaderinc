// SPDX-License-Identifier: GPL-3.0-or-later
// Actual triangulated ground shared by the road and the runway overlay.
float elevation(vec2 p){
    vec2 geo=metric_geo(p,scales,latitude_factor)+patch;
    float source=clip_detail(detailed,geo);
    float approach=runway_fraction(p,runway_origin,runway_axis,runway_dims);
    return mix(max(0.,source),runway_dims.z,approach)-dot(p,p)/12742000.;
}

float det2(vec2 a,vec2 b){return a.x*b.y-a.y*b.x;}

float grid_size(vec2 p){
    float radial=max(abs(p.x),abs(p.y));
    float spacing_m=stride*exp2(max(0.,ceil(log2(max(.001,radial/(stride*rim))))));
    vec2 test=abs(p+mod(phase,vec2(2.*spacing_m)));
    if(max(test.x,test.y)>spacing_m*rim)return spacing_m*2.;
    if(spacing_m>stride){
        test=abs(p+mod(phase,vec2(spacing_m)));
        if(max(test.x,test.y)<=spacing_m*rim*.5)return spacing_m*.5;
    }
    return spacing_m;
}

// Returns height at p, followed by the two slopes of that actual face.
vec3 road_plane(vec2 p,out vec2 a,out vec2 u,out vec2 v){
    float spacing_m=grid_size(p);
    vec2 uv=(p+mod(phase,vec2(spacing_m)))/spacing_m;
    vec2 cell=floor(uv);
    a=cell*spacing_m-mod(phase,vec2(spacing_m));
    vec2 axis=vec2(spacing_m,0.);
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
            vec2 e=clip_corner(k,spacing_m,phase,rim);
            vec2 f=clip_corner(k+vec2(1.,0.),spacing_m,phase,rim);
            vec2 g=clip_corner(k+vec2(0.,1.),spacing_m,phase,rim);
            vec2 h=clip_corner(k+vec2(1.),spacing_m,phase,rim);
            if(det2(g-f,p-f)<0.){e=h;}
            float area=det2(f-e,g-e);
            if(abs(area)<.0000003*spacing_m*spacing_m)continue;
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
