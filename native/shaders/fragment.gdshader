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
    float heat=clamp(shard.y,0.,1.);
    float grain=hash(floor(metal*26.)+seed*71.);
    // Heat is the retained value on this shard. Seed changes the finish,
    // never whether a piece of cold metal looks charred or glows.
    float hot=smoothstep(.12,.83,heat);
    float scorch=hot*(.76+.24*grain);
    vec3 base=mix(vec3(.111,.128,.137),vec3(.33,.352,.36),fract(seed*3.7));
    base=mix(base,vec3(.028,.024,.020),scorch);
    float torn=smoothstep(.06,.16,lip);
    ALBEDO=mix(base,vec3(.62,.60,.55),torn*.82)*(.755+.31*grain);
    if(focus_part>=0){
        bool chosen=int(round(shard.z))==focus_part;
        ALBEDO=chosen?mix(ALBEDO,vec3(.15,.71,.92),.77):ALBEDO*.27;
    }
    ROUGHNESS=mix(.79,.43,torn)+.078*(grain-.5)+.12*scorch;
    METALLIC=(.32+.53*torn)*(1.-.79*scorch);
    vec3 gn=cross(dFdy(VERTEX),dFdx(VERTEX));
    if(length(gn)>.000001)NORMAL=normalize(gn)*(dot(gn,NORMAL)<0.?-1.:1.);
    EMISSION=vec3(3.4,.412,.008)*hot*heat*heat*(.176+torn*1.151+grain*.5);
}
