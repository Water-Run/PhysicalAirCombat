// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode unshaded,cull_disabled,world_vertex_coords;
uniform float convergence;
uniform vec3 haze;
#include "res://shaders/air.gdshaderinc"
uniform float extinction;
uniform float night;
uniform float start_lod=8000.;
uniform float end_lod=61000.;
varying float beyond;
varying float width;
varying float distance_m;
uniform float filled=0.;
void vertex(){
    VERTEX.x+=VERTEX.x*VERTEX.z*convergence;
    vec3 p=VERTEX;
    float d=length(p.xz);
    distance_m=d;
    beyond=length(p-CAMERA_POSITION_WORLD);
    // Offset below the detailed deck. Preloaded distant geometry covers
    // the approach to a newly visible sector while street pages stream.
    float level=smoothstep(start_lod*.75,start_lod,d);
    VERTEX.y+=mix(-.135,1.54,level)-dot(p.xz,p.xz)/12742000.;
    width=UV.x;
}
void fragment(){
    // Under a sloping approach the rigid remote surface can intersect
    // its close terrain-conforming version. Withdraw the former only
    // when every detailed tile in the inner disk has actually arrived.
    if(distance_m<filled)discard;
    float fade=1.-smoothstep(end_lod*.77,end_lod,beyond);
    if(fade<.004)discard;
    // At a sub-pixel width the guard rail must not flash across the
    // whole bridge deck. The mean coverage of the two shoulders is .166.
    float unresolved=smoothstep(.26,1.4,fwidth(width));
    float edge=mix(smoothstep(.67,.998,abs(width)),.166,unresolved);
    vec3 base=mix(vec3(.075,.079,.084),vec3(.286,.282,.263),edge)*mix(1.,.135,night);
    // Integrate carriageway and shoulder light over the far deck.
    // Fading only the edges previously left an opaque black median.
    base+=night*vec3(.96,.584,.261)*(.106+.138*edge);
    float height=max(0.,.45*(INV_VIEW_MATRIX*vec4(VERTEX,1.)).y-MODEL_MATRIX[3].y);
    vec3 ray=normalize(mat3(INV_VIEW_MATRIX)*VERTEX);
    vec3 air=airlight(haze,ray,extinction);
    ALBEDO=mix(air,base,exp(-beyond*extinction*exp(-height*.000155))*fade);
}
