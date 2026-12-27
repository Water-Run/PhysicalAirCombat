// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform int focus_part=-1;
varying flat vec4 shard;
varying vec3 metal;
varying float lip;
float hash(vec3 p){
    p=fract(p*vec3(.1031,.11369,.13787));
    p+=dot(p,p.yzx+19.19);
    return fract((p.x+p.y)*p.z);
}
void vertex(){
    vec4 data=INSTANCE_CUSTOM;
    shard=data;
    vec3 p=VERTEX;
    float variation=hash(vec3(data.x*471.,4.,2.));
    float pattern=hash(vec3(data.x*724.,floor(p.x*5.),floor(p.z*5.)));
    float sheet=max(step(2.5,data.z)*(1.-step(6.5,data.z)),step(.28,variation));
    float twist=cos(3.9*p.z+data.x*5.)*.48;
    float roll=sin(4.1*p.x+data.x*7.)*.27;
    float trim=clamp(.11+pattern*.58,.06,.69);
    p.y=p.y*mix(.71,.088,sheet)+roll+twist;
    p.x*=mix(1.,1.-trim,abs(p.z)*.96);
    p.z*=mix(1.,.62+pattern*.38,abs(p.x));
    p.y+=pattern*.097;
    VERTEX=p;
    lip=max(abs(p.x),abs(p.z))-.77+pattern*.161;
    metal=p;
}
void fragment(){
    float seed=shard.x;
    float heat=shard.y;
    float grain=hash(floor(metal*26.)+seed*71.);
    float paint=hash(vec3(seed*214.,1.,22.));
    float scorch=smoothstep(.22,.95,paint+grain*.16+.18*heat);
    vec3 base=mix(vec3(.22,.26,.29),vec3(.48,.52,.55),fract(seed*3.7));
    if(shard.z>6.5&&shard.z<8.5)base=vec3(.09,.085,.08);
    else if(fract(seed*7.1)>.86)base=vec3(.56,.34,.14); // exposed primer/wiring alloy flash
    base=mix(base,vec3(.028,.024,.020),scorch*.88);
    float torn=smoothstep(.06,.16,lip);
    ALBEDO=mix(base,vec3(.62,.60,.55),torn*.82)*(.755+.31*grain);
    if(focus_part>=0){
        bool chosen=int(round(shard.z))==focus_part;
        ALBEDO=chosen?mix(ALBEDO,vec3(.15,.71,.92),.77):ALBEDO*.27;
    }
    ROUGHNESS=mix(.82,.35,torn+.11*grain);
    METALLIC=.39+.49*torn;
    vec3 gn=cross(dFdy(VERTEX),dFdx(VERTEX));
    if(length(gn)>.000001)NORMAL=normalize(gn)*(dot(gn,NORMAL)<0.?-1.:1.);
    EMISSION=vec3(3.4,.412,.008)*heat*heat*(.176+torn*1.151+grain*.5);
}
