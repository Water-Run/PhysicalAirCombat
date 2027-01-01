// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform bool runway_surface=false;
uniform float darkness=0.;
uniform float threshold=0.;
uniform float extinction;
uniform float cloud_base;
uniform float cloud_top;
uniform float cloudiness;
uniform float eye_height;
varying float fade;
varying vec3 led;
void vertex(){
    vec3 centre=MODELVIEW_MATRIX[3].xyz;
    if(runway_surface){
        // Match the curvature already applied to the rack's instanced
        // structure even when a remote replay camera is near the lamp.
        vec3 site=MODEL_MATRIX[3].xyz;
        site.y-=dot(site.xz,site.xz)/12742000.;
        centre=(VIEW_MATRIX*vec4(site,1.)).xyz;
    }
    float d=length(centre);
    float diameter=INSTANCE_CUSTOM.x;
    float growth=min(d*.00119,6.7);
    // Resolve subpixel runway lights in wide shots and conserve their
    // integrated intensity when expanding a billboard.
    float aperture=diameter+growth*(1.+darkness*.811);
    float resolved=runway_surface?max(aperture,3.5*d/(VIEWPORT_SIZE.y*PROJECTION_MATRIX[1].y)):aperture;
    vec3 p=centre+vec3(VERTEX.xy*resolved,0.);
    POSITION=PROJECTION_MATRIX*vec4(p,1.);
    led=COLOR.rgb;
    if(INSTANCE_CUSTOM.y>0.5) {
        float glide=atan(CAMERA_POSITION_WORLD.y-MODEL_MATRIX[3].y,d);
        led=mix(vec3(1.0,.009,.004),vec3(1.,.911,.732),smoothstep(INSTANCE_CUSTOM.z-.00071,INSTANCE_CUSTOM.z+.00071,glide));
    }
    float coverage=aperture/max(.001,resolved);
    fade=(1.-smoothstep(3100.,runway_surface?22400.:12100.,d))*(.39+.9*darkness)*INSTANCE_CUSTOM.w*coverage*coverage;
    float observer=eye_height+CAMERA_POSITION_WORLD.y;
    float lamp=eye_height+MODEL_MATRIX[3].y;
    float overlap=max(0.,min(cloud_top,max(observer,lamp))-max(cloud_base,min(observer,lamp)));
    float length_cloud=d*clamp(overlap/max(.1,abs(observer-lamp)),0.,1.);
    fade*=exp(-d*extinction-length_cloud*.006*smoothstep(.59,.94,cloudiness));
}
void fragment(){
    float r=length(UV*2.-1.);
    float radial=exp(-r*r*31.)+.084*exp(-r*r*5.);
    ALBEDO=led*fade*(4.7*radial+pow(max(.0,1.-r),29.)*3.);
    ALPHA=1.;
}
