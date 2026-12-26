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
uniform vec3 spar; // inboard, outboard, twist axis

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
varying vec3 location;
varying float cavity;

vec3 skin_displacement(vec3 p) {
    vec3 w = clamp((p-failure.xyz) / (2.0*max(extent,vec3(0.007)))+0.5,vec3(-0.2),vec3(1.2));
    vec3 front = mix(mix(c0,c1,w.x),mix(c2,c3,w.x),w.y);
    vec3 aft = mix(mix(c4,c5,w.x),mix(c6,c7,w.x),w.y);
    return mix(front,aft,w.z);
}

void vertex(){
    vec3 p = (reference * vec4(VERTEX,1.0)).xyz;
    location=p;
    vec3 offset = vec3(0.0);
    mat3 to_mesh = transpose(mat3(reference));
    if (spar.y > spar.x) {
        float length_m = spar.y-spar.x;
        float t = clamp((abs(p.x)-spar.x)/length_m,0.0,1.0);
        float b1 = 0.5*t*t*(3.0-t);
        float b2 = t*t*(5.6-6.6*t);
        float angle = t*t*modal.z;
        float slope = sign(p.x)*(1.5*t*(2.0-t)*modal.x+t*(11.2-19.8*t)*modal.y)/length_m;
        offset.y += modal.x*b1+modal.y*b2-(p.z-mix(-0.03,spar.z,t))*angle;
        vec3 n=mat3(reference)*NORMAL;
        NORMAL=normalize(NORMAL+to_mesh*vec3(-slope*n.y,slope*n.x-angle*n.z,angle*n.y));
    }
    if (failure.w>0.00001) {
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
    VERTEX+=to_mesh*offset;
    cavity=COLOR.a;
}

float hash31(vec3 p) {
    p=fract(p*0.1031);
    p+=dot(p,p.zyx+31.27);
    return fract((p.x+p.y)*p.z);
}
void fragment(){
    if(cabin_cut.w>.5 && abs(location.x-cabin_cut.x)<.69 && abs(location.z-cabin_cut.z)<2.03)discard;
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
    if(failure.w>0.001) {
        float fleck=hash31(floor(location*118.0));
        float damage=clamp(failure.w,0.0,1.0);
        soot=smoothstep(.09,.96,damage)*(.46+.37*fleck);
        albedo=mix(albedo,vec3(.019,.014,.012),soot);
    }
    AO=0.17+0.83*light;
    AO_LIGHT_AFFECT=0.43;
    ALBEDO=albedo*mix(cockpit?.63:.81,1.0,light);
    METALLIC=stencilled?.036:metal;
    ROUGHNESS=clamp(reflection+soot*.23+panel_scale*(.27-luminance)*290.0,.067,.966);
    SPECULAR=cockpit?.354:.453;
    CLEARCOAT=lacquer;
    CLEARCOAT_ROUGHNESS=clamp(rough*.78,.099,.65);
    EMISSION=lamp+hot.rgb+albedo*(backlight+hot.w);
}
