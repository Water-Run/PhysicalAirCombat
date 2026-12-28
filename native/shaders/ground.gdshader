// SPDX-License-Identifier: GPL-3.0-or-later
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D detailed : filter_linear,repeat_disable;
uniform sampler2D atlas : filter_linear,repeat_disable;
uniform sampler2D satellite : source_color, filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D downtown : source_color, filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D towns : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D district_mask : filter_linear_mipmap,repeat_disable;
uniform vec4 districts[64];
uniform int district_count=0;
uniform float town_rows=5.;
uniform vec4 burns[12];
uniform int burn_count=0;
uniform sampler2D streets : filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D local_streets : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform vec4 street_map;
uniform sampler2D night_atlas : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D rivers : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform vec4 water_map;
uniform vec4 light_map;
uniform sampler2D grain : filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D climate:filter_linear,repeat_enable;
uniform vec2 patch;
uniform vec2 coarse_offset;
uniform vec2 scales;
uniform vec2 city_origin;
uniform vec2 phase;
uniform vec2 weather_uv;
uniform float coverage_scale=1.;
uniform vec3 sunlight;
uniform float origin_height;
uniform float latitude_factor;
uniform float cloud_cover=.45;
uniform float surface_wetness=0.;
uniform float sim_clock=0.;
uniform float night=0.;
uniform float rim=80.;
uniform vec3 haze=vec3(.51,.63,.73);
uniform float extinction=.000026;
uniform float cloud_floor=2900.;
uniform vec2 runway_origin;
uniform vec2 runway_axis;
uniform vec3 runway_dims;
varying vec3 level_position;
varying vec2 real_st;
varying vec3 world_n;
varying float measured;
varying float road;

float height_at(vec2 geo,float blend) {
    vec2 f=(geo*900.+.5)/2701.;
    vec2 o=((geo+coarse_offset)*75.+.5)/vec2(751.,601.);
    vec2 bounds=abs(geo+coarse_offset-vec2(5.,4.));
    if(bounds.x>5. || bounds.y>4.)return -6.;
    float raw=textureLod(atlas,o,0.).r;
    if(blend<.999)raw=mix(textureLod(detailed,f,0.).r,raw,blend);
    return raw;
}

void vertex(){
    // Every second vertex of the outside edge maps exactly onto an inner
    // vertex of the next grid. Intermediate triangles smoothly lose area.
    float step_m=VERTEX.y;
    vec2 cell=UV;
    vec2 p=VERTEX.xz-mod(phase,vec2(step_m));
    float k=max(abs(cell.x),abs(cell.y))/rim;
    vec2 parity=mod(cell+floor(phase/step_m),vec2(2.));
    p-=parity*step_m*smoothstep(.735,1.,k);
    float distance_m=length(p);
    vec2 metric=vec2(p.x,-p.y)/scales;
    metric.x*=1.+latitude_factor*metric.y;
    vec2 geo=metric+patch;
    float reach=smoothstep(.96,1.43,max(abs(geo.x-1.5),abs(geo.y-1.5)));
    float coarse=max(reach,smoothstep(69900.,117000.,distance_m));
    float source=height_at(geo,coarse);
    float offset=max(1./900.,step_m*.0000054);
    vec2 dx=vec2(offset,0.);
    vec2 dy=vec2(0.,offset);
    float east=max(0.,height_at(geo+dx,coarse))-max(0.,height_at(geo-dx,coarse));
    float north=max(0.,height_at(geo+dy,coarse))-max(0.,height_at(geo-dy,coarse));
    vec3 n=normalize(vec3(-east/(2.*scales.x*offset),1.,north/(2.*scales.y*offset)));
    vec2 rel=p-runway_origin;
    float axial=dot(rel,runway_axis);
    float cross_m=abs(dot(rel,vec2(-runway_axis.y,runway_axis.x)));
    float corridor=1.-smoothstep(0.,90.,max(cross_m-runway_dims.y*1.45,
                                  abs(axial-runway_dims.x*.5)-runway_dims.x*.5-79.));
    float elevation=mix(max(source,0.),runway_dims.z,corridor);
    measured=mix(source,runway_dims.z,corridor);
    road=corridor;
    level_position=vec3(p.x,elevation,p.y);
    real_st=geo;
    VERTEX=vec3(p.x,elevation-origin_height-dot(p,p)/12742000.,p.y);
    world_n=normalize(mix(n,vec3(0.,1.,0.),corridor)+vec3(p.x,0.,p.y)/6371000.);
    NORMAL=world_n;
}

void fragment(){
    vec2 xz=level_position.xz;
    vec2 tile=xz+phase;
    float d=length(VERTEX);
    float horizontal=length(xz);
    vec2 f=vec2(real_st.x,3.-real_st.y)/3.;
    vec3 albedo=texture(satellite,f).rgb;
    vec2 uv=(real_st-city_origin)*2.9296875;
    float city=1.-smoothstep(.424,.499,max(abs(uv.x-.5),abs(uv.y-.5)));
    albedo=mix(albedo,texture(downtown,vec2(uv.x,1.-uv.y)).rgb,city);
    vec2 district_cover=vec2(0.);
    float urban=0.;
    vec2 a=dFdx(real_st);
    vec2 b=dFdy(real_st);
    vec2 ratio=vec2(.25,1./max(1.,town_rows));
    for(int i=0;i<district_count;i++){
        vec4 cell=districts[i];
        vec2 q=(real_st-cell.xy)*cell.zw;
        float edge=max(abs(q.x),abs(q.y));
        if(edge>=.5 || cell.z<.001)continue;
        vec2 city_pos=(q+.5+vec2(float(i%4),float(i/4)))*ratio;
        vec2 du=a*cell.zw*ratio;
        vec2 dv=b*cell.zw*ratio;
        vec3 zone=textureGrad(towns,city_pos,du,dv).rgb;
        float factor=(1.-smoothstep(.429,.499,edge))*(1.-city);
        albedo=mix(albedo,zone,factor);
        vec2 mask=textureGrad(district_mask,city_pos,du,dv).rg;
        district_cover=max(district_cover,mask*factor);
        urban=max(urban,factor);
    }
    vec4 variation=texture(grain,tile/4096.);
    vec4 detail=texture(grain,tile/128.);
    vec4 grit=texture(grain,tile/8.);
    float small=1.-smoothstep(150.,2048.,d);
    float near=1.-smoothstep(240.,1150.,d);
    vec3 ground=vec3(.084,.121,.066);
    float available=smoothstep(.0004,.016,dot(albedo,vec3(.2,.65,.15)));
    albedo=mix(ground,albedo,available);
    float vegetation=smoothstep(-.009,.049,albedo.g-albedo.r);
    vec3 rock=vec3(.169,.159,.131)*(variation.r*.62+.77);
    albedo=mix(albedo,rock,smoothstep(.25,.63,1.-world_n.y)*.7);
    // Three scales of relief modulate the satellite base. Keep the runway
    // shoulders in close-cut grass so the historical strip remains visible.
    float grass=road*near;
    vec2 r=xz-runway_origin;
    float ax=dot(r,runway_axis), ay=abs(dot(r,vec2(-runway_axis.y,runway_axis.x)));
    float apron=1.-smoothstep(24.,217.,max(ay-runway_dims.y*1.1,abs(ax-runway_dims.x*.5)-runway_dims.x*.5));
    vec3 greens=mix(vec3(.108,.136,.052),vec3(.18,.198,.104),detail.r*.58+variation.r*.41);
    greens*=.92+.13*sin(ay*.547)+.088*detail.b;
    albedo=mix(albedo,greens,max(apron,grass));
    albedo*=.89+variation.r*.237+(detail.r-.5)*.49+small*(grit.a-.5)*.24;
    albedo*=mix(1.04,1.14,vegetation);
    vec3 relief=normalize(world_n+vec3(detail.g-.5,0.,detail.b-.5)*(.104+.192*small)
                 +vec3(grit.g-.5,0.,grit.b-.5)*small*.217);
    vec2 map_delta=real_st-city_origin-vec2(.1393333333,.1423333333);
    vec2 plot=map_delta*vec2(100069.35/32000.,-110788.87/24000.)+.5;
    vec2 cover=texture(streets,plot).rg;
    cover*=1.-smoothstep(.484,.5,max(abs(plot.x-.5),abs(plot.y-.5)));
    cover=max(cover,district_cover);
    vec2 street_uv=(real_st+street_map.xy)*street_map.zw;
    float street_edge=max(abs(street_uv.x-.5),abs(street_uv.y-.5));
    vec2 local_cover=texture(local_streets,street_uv).rg;
    cover=max(cover,local_cover*(1.-smoothstep(.40,.49,street_edge)));
    vec2 river_uv=(real_st+water_map.xy)*water_map.zw;
    vec2 light_uv=(real_st+light_map.xy)*light_map.zw;
    vec2 city_energy=texture(night_atlas,light_uv).rg;
    city_energy*=1.-step(.5,max(abs(light_uv.x-.5),abs(light_uv.y-.5)));
    float basin=texture(rivers,river_uv).r;
    basin*=1.-step(.5,max(abs(river_uv.x-.5),abs(river_uv.y-.5)));
    float river=max(smoothstep(.65,.94,cover.g),smoothstep(.247,.62,basin));
    float grassland=smoothstep(.19,.45,cover.g)*(1.-smoothstep(.52,.702,cover.g));
    float lane=smoothstep(.045,.447,cover.r);
    float street=max(lane,.185*city_energy.y*smoothstep(1200.,8500.,d));
    albedo=mix(albedo,vec3(.057,.103,.033)*(.77+.48*detail.r),grassland*.6);
    albedo=mix(albedo,vec3(.141,.134,.126)*(.814+.35*grit.r),street*.879);
    float coast=1.-smoothstep(-.8,.3,measured);
    float sea=max(river,coast)*(1.-apron);
    vec2 long_wave=texture(grain,(tile+sim_clock*vec2(6.,-9.))/512.).gb*2.-1.;
    vec2 short_wave=texture(grain,(tile.yx-sim_clock*vec2(1.6,2.7))/64.).gb*2.-1.;
    // Residual capillary ripples disappear continuously at distance.
    vec2 capillary=texture(grain,(tile+sim_clock*vec2(.33,-.51))/8.).gb-.5;
    vec2 slope=(long_wave*.091+short_wave*.072+capillary*small*.089)*mix(1.,.50,river);
    vec3 water_n=normalize(vec3(slope.x,1.,slope.y));
    vec3 view_w=mat3(INV_VIEW_MATRIX)*VIEW;
    float grazing=pow(1.-max(0.,dot(water_n,view_w)),3.);
    vec3 water_color=mix(vec3(.011,.049,.071),vec3(.012,.117,.119),
                        .19+variation.r*.26+.57*smoothstep(-4.,.2,measured));
    float whitecap=smoothstep(.75,.966,long_wave.x+.49*short_wave.y);
    water_color=mix(water_color,vec3(.033,.076,.072)*(variation.r*.48+.76),river*.91);
    water_color+=vec3(.28,.34,.364)*whitecap*.19;
    water_color+=vec3(.031,.047,.066)*grazing;
    albedo=mix(albedo,water_color,sea);
    vec4 above=textureLod(climate,weather_uv+xz/640000.,0.);
    float cloud_depth=max(0.,above.r*5100.-level_position.y);
    vec2 cloud_xz=xz+sunlight.xz*cloud_depth/max(.14,sunlight.y);
    vec4 deck=textureLod(climate,weather_uv+cloud_xz/640000.,0.);
    float shadow=smoothstep(.21,.94,deck.b*coverage_scale);
    shadow*=smoothstep(0.,.06,cloud_cover)*smoothstep(0.,560.,cloud_depth);
    float wet=surface_wetness*clamp(.79+.427*(grit.r-.5)+.134*(variation.g-.5),0.,1.)*(1.-sea);
    albedo*=mix(1.,.752,wet)*(1.-.405*shadow);
    vec3 n=normalize(mix(relief,water_n,sea));
    NORMAL=normalize(mat3(VIEW_MATRIX)*n);
    float high=max(0.,.55*origin_height+.45*level_position.y);
    float transmission=exp(-d*extinction*exp(-high*.000155));
    float toward=pow(max(0.,dot(-view_w,sunlight)),6.);
    float angle=clamp(1.-abs(view_w.y)*1.25,0.,1.);
    vec3 air=haze*(.63+.365*angle)+vec3(.14,.09,.055)*toward*(1.-night);
    float embers=0.;
    for(int j=0;j<burn_count;j++){
        vec4 burn=burns[j];
        float footprint=length(xz-burn.xy)/burn.z;
        if(footprint>1.61)continue;
        float eroded=footprint+(grit.g-.51)*.68+(detail.b-.5)*.64;
        float carbon=1.-smoothstep(.43,1.36,eroded);
        vec3 soil=mix(vec3(.023,.016,.011),vec3(.143,.084,.051),grit.r);
        albedo=mix(albedo,mix(soil,vec3(.014,.011,.008),carbon),carbon);
        embers=max(embers,burn.w*carbon*max(0.,grit.b-.42)*smoothstep(.52,.7,grit.r));
    }
    ALBEDO=albedo*transmission;
    SPECULAR=mix(.238+.197*wet,.294-.038*river,sea)*transmission;
    float sky_rough=.194+.124*variation.r+.073*river+.061*(1.-small);
    ROUGHNESS=mix(.802+.134*grit.r-wet*(.168+.26*street),sky_rough,sea);
    METALLIC=.008;
    EMISSION=air*(1.-transmission);
    EMISSION+=vec3(3.26,.44,.024)*embers*transmission;
    // Integrated window and road flux replaces sub-pixel geometry. Stable
    // world-locked colour variation keeps clusters visible at altitude.
    if(night>.001){
        float land=(1.-sea)*(1.-apron);
        float range_blend=smoothstep(450.,5500.,d);
        float blocks=city_energy.x;
        float line_energy=city_energy.y;
        float windows=texture(grain,tile/12288.).a;
        float junction=smoothstep(.17,.92,blocks)*smoothstep(.14,.75,line_energy);
        vec3 amber=vec3(1.,.478,.157);
        vec3 cool=vec3(.505,.703,1.);
        vec3 window=mix(amber,cool,smoothstep(.27,.81,variation.r)*.74);
        float texture_energy=.58+.71*detail.a+.29*variation.g;
        float scatter=blocks*(.029+.076*range_blend)*texture_energy;
        float pinpoints=blocks*pow(clamp(windows,0.,1.),3.)*(.14+range_blend*.44);
        vec3 light=window*(scatter+pinpoints)+vec3(.87,.67,.404)*.113*junction;
        light+=amber*(lane*(.061+.129*grit.a)+line_energy*(.016+.126*range_blend));
        light+=vec3(.005,.007,.012)*(.39+.61*albedo.g);
        EMISSION+=night*transmission*mix(light*land,vec3(.0018,.0043,.008),sea*.83);
    }
}
