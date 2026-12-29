// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform float convergence;
uniform float night;
uniform float extinction;
uniform vec3 haze;
varying flat float paint;
varying float elevation;
void vertex(){
    VERTEX.x+=VERTEX.x*VERTEX.z*convergence;
    elevation=VERTEX.y-MODEL_MATRIX[3].y;
    VERTEX.y-=dot(VERTEX.xz,VERTEX.xz)/12742000.;
    paint=UV2.x;
}
void fragment(){
    float d=length(VERTEX);
    float trans=exp(-d*extinction*exp(-max(0.,elevation-.55*(INV_VIEW_MATRIX*vec4(VERTEX,1.)).y)*.000155));
    vec3 ray=normalize(mat3(INV_VIEW_MATRIX)*VERTEX);
    vec3 air=haze*(.63+.365*clamp(1.-abs(ray.y)*1.25,0.,1.));
    float seam=1.-smoothstep(.008,.029,abs(fract(elevation/3.42)-.5));
    float detail=1.-smoothstep(80.,830.,d);
    bool steel=paint>4.5;
    bool truss=paint>5.5;
    vec3 base=truss?vec3(.241,.273,.285):(steel?vec3(.579,.049,.017):vec3(.531,.553,.565));
    base*=1.-detail*(seam*.116+sin(5.71*UV.x+.77*sin(UV.y))*.023);
    float flood=.081+.072*pow(.5+.5*cos(elevation*.152),2.);
    vec3 light=truss?vec3(.252,.261,.278):(steel?vec3(1.,.121,.036):vec3(.77,.797,.904));
    ALBEDO=base*trans;
    METALLIC=steel?.39:.062;
    ROUGHNESS=steel?.569:.773;
    EMISSION=air*(1.-trans)+light*flood*trans*night;
}
