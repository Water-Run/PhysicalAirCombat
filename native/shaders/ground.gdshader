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
uniform bool has_grounds=false;
uniform sampler2D grounds : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D littoral : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D corridors : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform vec4 corridor_map;
uniform sampler2D night_atlas : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform sampler2D landcover:hint_default_black,filter_linear_mipmap,repeat_disable;
uniform bool has_cover=false;
// First and last range at which modelled crowns sink into this surface.
uniform vec2 wood_range=vec2(2600.,3900.);
uniform vec2 wood_shade=vec2(380.,770.);
uniform vec3 canopy_tone=vec3(.0392,.075,.0273);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
// The crowns of the last mesh seen from above, from tools/canopy.py. They are
// painted here before that mesh sinks, over ground raised to their mean height.
uniform bool has_canopy=false;
uniform sampler2D crown_map:filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D tree_clearance:hint_default_white,filter_linear_mipmap,repeat_disable;
uniform float wood_paint=700.;
uniform vec2 wood_rise=vec2(290.,4300.);
uniform vec2 grid_origin;
uniform float wood_cell=8.25;
#endif
uniform vec2 breeze;
uniform sampler2D rivers : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
// Match the physical water raster in the local 3 x 3 street window.
// At long range WG02 still supplies integrated coverage at lower cost.
uniform sampler2D water_cells : hint_default_black,filter_linear_mipmap_anisotropic,repeat_disable;
uniform bool has_water_cells=false;
#include "res://shaders/water.gdshaderinc"
#endif
uniform vec4 water_map;
uniform vec4 light_map;
uniform sampler2D grain : filter_linear_mipmap_anisotropic,repeat_enable;
uniform vec2 patch;
uniform vec2 coarse_offset;
uniform vec2 scales;
uniform vec2 city_origin;
uniform vec2 phase;
uniform vec3 sunlight;
uniform float origin_height;
uniform float latitude_factor;
uniform float cloud_cover=.45;
uniform float surface_wetness=0.;
uniform float sim_clock=0.;
uniform float night=0.;
uniform vec3 room_use=vec3(1.);
uniform float rim=80.;
uniform vec3 haze=vec3(.51,.63,.73);
#include "res://shaders/air.gdshaderinc"
#define WOOD_FLOOR
#define STREET_LEVEL
#include "res://shaders/surface_light.gdshaderinc"
uniform float extinction=.000026;
uniform float cloud_floor=2900.;
uniform vec2 runway_origin;
uniform vec2 runway_axis;
uniform vec3 runway_dims;
uniform int yard_count=0;
uniform vec4 yard_axes[12];
uniform vec4 yard_bounds[12];
varying float airside;
varying vec3 level_position;
varying vec2 real_st;
varying vec3 world_n;
varying float measured;
varying float road;
varying float risen;

#include "res://shaders/road_clip.gdshaderinc"
#include "res://shaders/canopy.gdshaderinc"

float height_at(vec2 geo,float blend) {
    vec2 f=(geo*900.+.5)/2701.;
    vec2 o=((geo+coarse_offset)*75.+.5)/vec2(textureSize(atlas,0));
    vec2 grid_limit=(vec2(textureSize(atlas,0))-1.)/75.;
    vec2 ll=geo+coarse_offset;
    if(any(lessThan(ll,vec2(0.))) || any(greaterThan(ll,grid_limit)))return -6.;
    float raw=textureLod(atlas,o,0.).r;
    if(blend<.999)raw=mix(textureLod(detailed,f,0.).r,raw,blend);
    return raw;
}

void vertex(){
    // Every second vertex of the outside edge maps exactly onto an inner
    // vertex of the next grid. Intermediate triangles smoothly lose area.
    float step_m=VERTEX.y;
    vec2 cell=UV;
    vec2 p=clip_corner(cell,step_m,phase,rim);
    float distance_m=length(p);
    vec2 geo=metric_geo(p,scales,latitude_factor)+patch;
    float reach=smoothstep(.96,1.43,max(abs(geo.x-1.5),abs(geo.y-1.5)));
    float coarse=max(reach,smoothstep(69900.,117000.,distance_m));
    float source=coarse<=.0 ? clip_detail(detailed,geo) : height_at(geo,coarse);
    float offset=max(1./900.,step_m*.0000054);
    vec2 dx=vec2(offset,0.);
    vec2 dy=vec2(0.,offset);
    float east=max(0.,height_at(geo+dx,coarse))-max(0.,height_at(geo-dx,coarse));
    float north=max(0.,height_at(geo+dy,coarse))-max(0.,height_at(geo-dy,coarse));
    vec3 n=normalize(vec3(-east/(2.*scales.x*offset),1.,north/(2.*scales.y*offset)));
    float corridor=runway_fraction(p,runway_origin,runway_axis,runway_dims);
    float elevation=mix(max(source,0.),runway_dims.z,corridor);
    measured=mix(source,runway_dims.z,corridor);
    road=corridor;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    // Seen from afar a closed wood is a surface at the height of its crowns.
    float wood_range_m=length(vec3(p.x,source-origin_height,p.y));
    float far_stand=crown_lift(wood_range_m,wood_rise);
    risen=0.;
    if(has_canopy && far_stand>0.){
        vec4 land=textureLod(landcover,vec2(geo.x,3.-geo.y)/3.,0.);
        float share=wood_share(land);
        vec2 local_uv=(geo+street_map.xy)*street_map.zw;
        if(share>.45 && max(abs(local_uv.x-.5),abs(local_uv.y-.5))<.499){
            float lod=floor_lod(wood_range_m);
            risen=crown_floor(share,textureLod(tree_clearance,local_uv,lod).r,textureLod(local_streets,local_uv,lod).r,
                textureLod(rivers,(geo+water_map.xy)*water_map.zw,1.).r)*(1.-corridor);
            elevation+=risen*far_stand;
        }
    }
#endif
    // Resolve the nearest infields once per terrain vertex. The original
    // sensor mosaic predates several runway and reclamation projects.
    airside=0.;
    for(int i=0;i<yard_count;i++){
        vec4 site=yard_axes[i];
        vec4 limits=yard_bounds[i];
        vec2 delta=p-site.xy;
        float along=dot(delta,site.zw);
        float across=dot(delta,vec2(-site.w,site.z));
        float margin=max(max(limits.x-along,along-limits.y),max(limits.z-across,across-limits.w));
        airside=max(airside,1.-smoothstep(-28.,98.,margin));
    }
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    // The long waves of the sea are part of its shape near the eye. The
    // spacing follows the distance, not the ring, so neighbouring rings agree.
    if(has_waters && source<-.5 && distance_m<9000.){
        Water sea_here=water_at(geo);
        water_limit(sea_here,min(sea_here.depth,beach_depth(offshore(geo),sea_here.bank)));
        elevation+=wave_lift(p,sea_here,max(8.,distance_m/40.))*(1.-corridor)*(1.-smoothstep(5000.,9000.,distance_m));
    }
#endif
    level_position=vec3(p.x,elevation,p.y);
    real_st=geo;
    VERTEX=vec3(p.x,elevation-origin_height-dot(p,p)/12742000.,p.y);
    world_n=normalize(mix(n,vec3(0.,1.,0.),corridor)+vec3(p.x,0.,p.y)/6371000.);
    NORMAL=world_n;
}

// Cubic reconstruction on partially covered banks. Four bilinear reads
// replace the 4x4 kernel only where the mapped bend is actually visible.
float smooth_bank(sampler2D coverage,vec2 uv){
    vec2 step_m=1./vec2(textureSize(coverage,0));
    vec2 p=uv/step_m-.5;
    vec2 f=fract(p);
    vec2 q=1.-f;
    vec2 a=q*q*q/6.;
    vec2 b=(3.*f*f*f-6.*f*f+4.)/6.;
    vec2 c=(3.*q*q*q-6.*q*q+4.)/6.;
    vec2 d=f*f*f/6.;
    vec2 left=(floor(p)-.5+b/(a+b))*step_m;
    vec2 right=(floor(p)+1.5+d/(c+d))*step_m;
    vec2 upper=vec2(textureLod(coverage,left,0.).r,
                    textureLod(coverage,vec2(right.x,left.y),0.).r);
    vec2 lower=vec2(textureLod(coverage,vec2(left.x,right.y),0.).r,
                    textureLod(coverage,right,0.).r);
    vec2 value=mix(upper,lower,c.y+d.y);
    return mix(value.x,value.y,c.x+d.x);
}

void fragment(){
    vec2 xz=level_position.xz;
    vec2 tile=xz+phase;
    float d=length(VERTEX);
    float horizontal=length(xz);
    vec2 f=vec2(real_st.x,3.-real_st.y)/3.;
    vec3 albedo=texture(satellite,f).rgb;
    vec3 photo=albedo;
    vec2 uv=(real_st-city_origin)*2.9296875;
    float city=1.-smoothstep(.424,.499,max(abs(uv.x-.5),abs(uv.y-.5)));
    // Outside its own window a map contributes nothing. Its anisotropic
    // reads are skipped there, with derivatives taken before the branch.
    vec2 a=dFdx(real_st);
    vec2 b=dFdy(real_st);
    if(city>0.)albedo=mix(albedo,textureGrad(downtown,vec2(uv.x,1.-uv.y),
        a*vec2(2.9296875,-2.9296875),b*vec2(2.9296875,-2.9296875)).rgb,city);
    vec2 district_cover=vec2(0.);
    float measured_bank=0.;
    float urban=0.;
    vec2 ratio=vec2(.25,1./max(1.,town_rows));
    for(int i=0;i<district_count;i++){
        vec4 cell=districts[i];
        vec2 q=(real_st-cell.xy)*cell.zw;
        float edge=max(abs(q.x),abs(q.y));
        if(edge>=.499 || cell.z<.001 || city>=1.)continue;
        vec2 city_pos=(q+.5+vec2(float(i%4),float(i/4)))*ratio;
        vec2 du=a*cell.zw*ratio;
        vec2 dv=b*cell.zw*ratio;
        vec3 zone=textureGrad(towns,city_pos,du,dv).rgb;
        float factor=(1.-smoothstep(.429,.499,edge))*(1.-city);
        albedo=mix(albedo,zone,factor);
        vec2 mask=textureGrad(district_mask,city_pos,du,dv).rg;
        district_cover=max(district_cover,mask*factor);
        // A high local water fraction certifies a mapped shoreline.
        // The intermediate code for parks (124/255) is deliberately
        // below the gate. Preserve fine islets inside a coarser wet cell.
        if(d<9600.)measured_bank=max(measured_bank,
            smoothstep(.514,.664,textureLod(district_mask,city_pos,2.12).g)*factor);
        urban=max(urban,factor);
    }
    vec4 variation=texture(grain,tile/4096.);
    // Two nonparallel octaves prevent a 128 m checkerboard from
    // repeating over open fields. Integer scale ratios wrap on the
    // same 65536 m phase as the floating world origin.
    vec2 bend=(variation.gb-.5)*.72;
    vec2 skew=vec2(2.*tile.x-tile.y,tile.x+2.*tile.y)/512.;
    vec4 detail=mix(texture(grain,tile/128.+bend),texture(grain,skew-bend*.61),.43);
    vec4 grit=texture(grain,tile/8.);
    float small=1.-smoothstep(150.,2048.,d);
    float near=1.-smoothstep(240.,1150.,d);
    vec3 ground=vec3(.084,.121,.066);
    // Wet pixels and missing samples in the older annual mosaic can be
    // beneath a later graded surface. Separate optical confidence from
    // water, which is determined below by the contact layers.
    float brightness=dot(albedo,vec3(.2,.65,.15));
    float available=smoothstep(.006,.056,brightness);
    // At the overview scale a white roof or a bright dry crop can cover
    // a whole 70 m footprint. Bound the diffuse reflectance of those
    // mixed texels while retaining contrast in the finer urban survey.
    float neutral=1.-smoothstep(.044,.204,max(abs(albedo.r-albedo.g),abs(albedo.b-albedo.g)));
    float confidence=max(city,urban);
    float glare=smoothstep(.111,.293,brightness)*(.69+.31*neutral);
    float excess_brightness=max(0.,brightness-.115);
    float tone=min(1.,(.115+excess_brightness/(1.+7.4*excess_brightness))/max(.001,brightness));
    albedo=mix(ground,albedo,available);
    albedo*=mix(tone,1.,.51*confidence);
    albedo=mix(albedo,vec3(.116,.122,.088)*(.783+.399*variation.r),
               glare*neutral*(.66-.51*confidence));
    float vegetation=smoothstep(-.009,.049,albedo.g-albedo.r);
    vec3 rock=vec3(.169,.159,.131)*(variation.r*.62+.77);
    albedo=mix(albedo,rock,smoothstep(.25,.63,1.-world_n.y)*.7);
    // Three scales of relief modulate the satellite base. Keep the runway
    // shoulders in close-cut grass so the historical strip remains visible.
    float grass=road*near;
    vec2 r=xz-runway_origin;
    float ax=dot(r,runway_axis), ay=abs(dot(r,vec2(-runway_axis.y,runway_axis.x)));
    float apron=1.-smoothstep(24.,217.,max(ay-runway_dims.y*1.1,abs(ax-runway_dims.x*.5)-runway_dims.x*.5));
    vec3 greens=mix(vec3(.068,.107,.046),vec3(.137,.166,.076),detail.r*.58+variation.r*.41);
    float yard=airside*smoothstep(.35,2.1,measured);
    // Mowing follows the active strip. Windrows die away before they
    // become a moire pattern, leaving the same registered soil grain
    // over a neighbouring runway and both sides of a terrain rebase.
    float stripe=smoothstep(.27,.73,.5+.5*sin(ay*.445+detail.b*.35));
    float ends=smoothstep(.12,.85,variation.b+.214*(detail.a-.5));
    float cut=(1.-smoothstep(165.,1510.,d))*(stripe-.5)*.128*apron;
    float roots=smoothstep(.23,.76,detail.g*.7+grit.a*.3);
    greens=mix(greens,vec3(.153,.129,.073),.32*ends*(1.-roots));
    greens*=.756+cut+.218*detail.b+.173*roots+.14*(variation.r-.5);
    albedo=mix(albedo,greens,max(max(apron,grass),yard*.94));
    albedo*=.89+variation.r*.237+(detail.r-.5)*.49+small*(grit.a-.5)*.24;
    albedo*=mix(1.04,1.14,vegetation);
    vec3 relief=normalize(world_n+vec3(detail.g-.5,0.,detail.b-.5)*(.104+.192*small)
                 +vec3(grit.g-.5,0.,grit.b-.5)*small*.217);
    vec2 map_delta=real_st-city_origin-vec2(.1393333333,.1423333333);
    const vec2 plot_scale=vec2(100069.35/32000.,-110788.87/24000.);
    vec2 plot=map_delta*plot_scale+.5;
    float in_core=1.-smoothstep(.484,.5,max(abs(plot.x-.5),abs(plot.y-.5)));
    vec2 cover=in_core>0.?textureGrad(streets,plot,a*plot_scale,b*plot_scale).rg*in_core:vec2(0.);
    cover=max(cover,district_cover);
    vec2 street_uv=(real_st+street_map.xy)*street_map.zw;
    float street_edge=max(abs(street_uv.x-.5),abs(street_uv.y-.5));
    vec2 street_du=a*street_map.zw;
    vec2 street_dv=b*street_map.zw;
    if(street_edge<.49)cover=max(cover,textureGrad(local_streets,street_uv,street_du,street_dv).rg*
        (1.-smoothstep(.40,.49,street_edge)));
    vec2 river_uv=(real_st+water_map.xy)*water_map.zw;
    vec2 light_uv=(real_st+light_map.xy)*light_map.zw;
    vec2 city_energy=vec2(0.);
    if(max(abs(light_uv.x-.5),abs(light_uv.y-.5))<.5)
        city_energy=textureGrad(night_atlas,light_uv,a*light_map.zw,b*light_map.zw).rg;
    float basin=0.;
    if(max(abs(river_uv.x-.5),abs(river_uv.y-.5))<.5)
        basin=textureGrad(rivers,river_uv,a*water_map.zw,b*water_map.zw).r;
    // One wet sub-cell contributes 63/255 to WG02. Resolve its bank on
    // approach and integrate over the footprint of a distant pixel.
    float shelf_width=clamp(.038+.79*fwidth(basin),.038,.168);
    float threshold=.275;
    if(basin>.001 && basin<.982 && d<9600.){
        // A coarse cubic kernel is useful over long beaches but can
        // bridge two channels and paint across a narrow dry spit. Retain
        // the fully dry centre even on the lower sampler budget.
        float broad=smooth_bank(rivers,river_uv);
        float protect=1.-smoothstep(.018,.246,basin);
        basin=mix(basin,broad,.91*(1.-protect)*(1.-smoothstep(4300.,8800.,d)));
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
        // The 2 x 2 WG02 pixel above bounds four true WT02 contact cells.
        // Reconstruct the fine contour only in a mixed coastal cell.
        // Bring in the wider support near half coverage to suppress
        // stair steps along oblique channels without flooding islets.
        float reach=(1.-smoothstep(4900.,9600.,d))*(1.-smoothstep(.314,.464,street_edge));
        if(has_water_cells && reach>.001){
            float contact=smooth_bank(water_cells,street_uv);
            float edge=smoothstep(.04,.28,abs(contact-.5));
            float local=mix(broad,contact,.36+.54*edge);
            // A one-cell feeder or dry pier loses its centre if it is
            // narrower than the filter. Limit reconstruction error at
            // these extrema using the unblurred contact field.
            float linear_sample=textureLod(water_cells,street_uv,0.).r;
            local=mix(local,linear_sample,smoothstep(.015,.12,abs(linear_sample-contact)));
            // Retain the integrated water boundary wherever the fine
            // map has an isolated wet sample. In a narrow channel those
            // isolated samples would otherwise form a string of beads.
            // Compare signed offsets from the two coverage thresholds.
            float fine_offset=min(local-.5,basin-threshold);
            basin=mix(basin,max(0.,threshold+fine_offset),reach);
        }
#endif
    }
    float margin_noise=(detail.r-.5)*.043+(grit.a-.5)*small*.034;
    float water_fraction=basin+margin_noise*smoothstep(.05,.22,basin);
    float river=max(smoothstep(.65,.94,cover.g),
                    smoothstep(threshold-shelf_width,threshold+shelf_width,water_fraction));
    // A metre-scale municipal edge can resolve a long bar or causeway
    // that crosses alternate columns of the 16–18 m contact grid. Follow
    // its surveyed contour wherever neighbouring pixels confirm water.
    // In particular, never use the green parks channel as a dry override.
    if(river>.001 && d<9600.){
        if(in_core>.001)measured_bank=max(measured_bank,
            smoothstep(.514,.664,textureLod(streets,plot,2.65).g)*in_core);
        float fit=measured_bank*(1.-smoothstep(4200.,9600.,d));
        float survey=smoothstep(.58,.86,cover.g);
        river=mix(river,survey,fit);
        water_fraction=mix(water_fraction,survey,fit);
    }
    vec2 bank=street_edge<.48?textureGrad(littoral,street_uv,street_du,street_dv).rg*
        (1.-smoothstep(.34,.48,street_edge)):vec2(0.);
    float flats=min(bank.r,bank.g);
    float stone=max(0.,bank.g-bank.r);
    float strand_map=max(0.,bank.r-bank.g);
    float bank_mask=max(bank.r,bank.g);
    float brook=smoothstep(.013,.12,1.-world_n.y)*(1.-smoothstep(.27,.84,basin));
    float grassland=smoothstep(.19,.45,cover.g)*(1.-smoothstep(.52,.702,cover.g));
    float lane=smoothstep(.045,.447,cover.r);
    vec2 highway_uv=(real_st+corridor_map.xy)*corridor_map.zw;
    float border=max(abs(highway_uv.x-.5),abs(highway_uv.y-.5));
    // Integrate the same post-clearance pavement and surface railway
    // as the near meshes. No tunnel centre line is baked into the mask.
    vec2 main_routes=vec2(0.);
    if(border<.495)main_routes=textureGrad(corridors,highway_uv,a*corridor_map.zw,b*corridor_map.zw).rg*
        (1.-smoothstep(.405,.495,border));
    float trunk=smoothstep(.015,.52,main_routes.r)*smoothstep(2400.,9400.,d);
    float street=max(max(lane,trunk),.145*city_energy.y*smoothstep(1200.,8500.,d));
    albedo=mix(albedo,vec3(.057,.103,.033)*(.77+.48*detail.r),grassland*.6);
    vec3 pavement=mix(vec3(.141,.134,.126),vec3(.083,.085,.087),trunk);
    albedo=mix(albedo,pavement*(.814+.35*grit.r),street*.879);
    // Public grounds use their mapped boundaries. Physical roads, water,
    // runway and authored paving remain independent of this colour layer.
    vec4 parcel=has_grounds && street_edge<.481?textureGrad(grounds,street_uv,street_du,street_dv)*
        (1.-smoothstep(.37,.481,street_edge)):vec4(0.);
    float amenity=(1.-street)*(1.-apron)*(1.-river);
    float campus=max(parcel.g,parcel.b);
    float garden=smoothstep(.16,.62,parcel.r);
    vec3 court=mix(vec3(.143,.148,.144),vec3(.185,.182,.16),detail.r);
    court=mix(court,vec3(.089,.13,.05),.72*smoothstep(.54,.86,detail.g));
    albedo=mix(albedo,court,amenity*campus*.67);
    albedo=mix(albedo,vec3(.048,.103,.037)*(.762+.55*detail.g),.75*garden*amenity);
    vec3 turf=vec3(.053,.154,.064)*(.832+.316*detail.g);
    albedo=mix(albedo,turf,amenity*.85*smoothstep(.18,.71,parcel.a));
    float coast=1.-smoothstep(-.8,.3,measured);
    float sea=max(river,coast)*(1.-apron);
    // The scene and contacts still use the same water mask. Vegetation,
    // exposed shore and fetch are 2021 land cover fractions, not elevations.
    vec4 ecology=has_cover?texture(landcover,f):vec4(vegetation,.31,.38,0.);
    float hill=smoothstep(.016,.115,1.-world_n.y);
    float settled=max(ecology.a,city_energy.x);
    float wooded=ecology.r*(1.-street)*(1.-apron)*(1.-smoothstep(.21,.7,settled));
    float mottling=mix(detail.g,grit.r,.48*small);
    // Below the modelled crowns lies shaded litter. Where the last crowns
    // sink away, the surface itself takes the tone of a closed canopy, so
    // the stand has the same brightness on both sides of that range.
    float stand=1.-smoothstep(wood_range.x,wood_range.y,d);
    float clearing=smoothstep(.02,.07,cover.r);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    // Around a house and beside a road the trees are cut and grass is open.
    float felled=0.;
    if(street_edge<.49)felled=smoothstep(.02,.07,textureGrad(tree_clearance,street_uv,street_du,street_dv).r)*
        (1.-smoothstep(.44,.49,street_edge));
    clearing=max(clearing,felled);
#endif
    vec3 litter=mix(vec3(.017,.030,.012),vec3(.036,.055,.021),mottling);
    litter=mix(litter,vec3(.062,.101,.037)*(.77+.48*detail.r),clearing);
    vec3 canopy=canopy_tone*(.71+.58*clamp(.8*mottling+.42*variation.b-.11,0.,1.));
    // Rounded crowns still face a low sun when the slope below them does
    // not. Fitted to renders of four stands at 9, 13 and 16:30 local time.
    float low_sun=1./clamp(sunlight.y,.22,1.);
    canopy*=(.5+.3*low_sun)*(1.-.078*low_sun);
    // Beyond the range of cast shadows the floor would lie in full sun. Like a crown it
    // goes over from the shadow map to the mean of it, or it would have that shade twice
    // and show the edges of shadows that shrink with range.
    float in_shade=(1.-clearing)*clamp((d-wood_shade.x)/(wood_shade.y-wood_shade.x),0.,1.);
    litter*=1.-.66*in_shade;
    float trees=smoothstep(.21,.79,wooded);
    wood_floor=trees*in_shade;
    float crowned=0.;
    vec3 leaf=vec3(0.);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    if(has_canopy)stand=1.;
#endif
    albedo=mix(albedo,mix(canopy,litter,stand),trees*mix(.82,.93,stand));
    relief.xz+=trees*(grit.gr-.5)*.46*small;
    // Keep distant hills textured well beyond the last crowns, including
    // at lower graphics quality.
    float upper_canopy=trees*(1.-stand)*(1.-smoothstep(9000.,21000.,d));
    float crown_tone=smoothstep(.26,.73,.62*detail.g+.38*grit.a);
    albedo*=1.+upper_canopy*(crown_tone-.53)*.37;
    relief.xz+=upper_canopy*(detail.br-.5)*.58;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    if(has_canopy && d>wood_paint && ecology.r+ecology.g+garden+vegetation>.02){
        const vec2 LATTICE=vec2(100120.,-110790.);
        vec2 cell=((real_st-patch)*LATTICE+grid_origin)/wood_cell;
        vec2 du=a*LATTICE/(wood_cell*512.);
        vec2 dv=b*LATTICE/(wood_cell*512.);
        vec4 crown=textureGrad(crown_map,cell/512.,du,dv);
        // From single crowns to the average of a stand, by the footprint of
        // the pixel in texels of two metres. A crown is five of them wide.
        float footprint=sqrt(length(du)*length(dv))*2048.;
        float blur=smoothstep(.6,3.,footprint);
        float share=max(wood_share(ecology),grove_share(ecology,cover.g,parcel.r,photo,cell));
        // The refusals of the crown meshes, softened over a pixel.
        share*=(1.-smoothstep(.02,.056,cover.r))*(1.-smoothstep(.5,.72,cover.g))*(1.-smoothstep(.1,.28,basin));
        share*=(1.-smoothstep(.05,.17,bank_mask))*(1.-smoothstep(.02,.066,parcel.a))*(1.-apron)*(1.-sea);
        share*=1.-felled;
        // Low quality plants wider apart, but its trees are no larger.
        share*=68.0625/(wood_cell*wood_cell);
        // Single crowns keep their places: the map holds .7 of the least share
        // at which one covers the texel, and 1 in the gaps. The gaps seen from
        // above widen or close with the slant of the view.
        vec3 to_eye=mat3(INV_VIEW_MATRIX)*VIEW;
        vec3 flank=max(abs(real_st.x-1.5),abs(real_st.y-1.5))<1.49?hillside_at(detailed,real_st,scales):world_n;
        float girth=crown_girth(wood_share(ecology));
        float above=crowns_met(share,girth,vec3(0.,1.,0.),vec3(0.,1.,0.));
        float met=crowns_met(share,girth,to_eye,flank);
        float full=1.-exp(-above);
        float hit=mix(clamp((.7*share-crown.a)/.04+.5,0.,1.)*full/max(.01,1.-exp(-crowns_above(share))),full,blur);
        crowned=met>above?1.-(1.-hit)*exp(above-met):hit*(1.-exp(-met))/max(.01,full);
        crowned*=crown_gone(wood_share(ecology),d,wood_rise,wood_range,risen,to_eye.y)*step(.004,share);
        float tone=crown.b*.16*stand_tone(to_eye,flank);
        leaf=mix(vec3(.49,1.204,.465),vec3(.583,1.189,.355),smoothstep(.033,.104,tone))*tone;
        // Single crowns vary about the light of the stand by the tilt of their
        // faces, which averages to zero over the tile, so the mean holds at
        // every size of pixel.
        float sky_gain=stand_sky(to_eye,flank);
        float gain=stand_gain(sunlight,to_eye,flank,.45*dot(crown.rg*2.-1.,sunlight.xz));
        vec3 face=stand_face(sunlight,to_eye,flank,gain/sky_gain);
        // Each returns light by its own area and face. To mix the two faces and
        // the two colours apart would give a thin wood a light of neither.
        vec3 stand_color=leaf*sky_gain*slope_light(flank,sunlight,night);
        const vec3 LUMA=vec3(.2126,.7152,.0722);
        float woody=crowned*dot(stand_color,LUMA);
        woody/=max(1e-5,woody+(1.-crowned)*dot(albedo,LUMA));
        float lit=mix(max(0.,dot(relief,sunlight)),max(0.,dot(face,sunlight)),woody);
        vec3 both=mix(relief,face,woody);
        vec3 aside=normalize(both-dot(both,sunlight)*sunlight+vec3(1e-4,1e-4,-1e-4));
        relief=lit*sunlight+sqrt(max(0.,1.-lit*lit))*aside;
        albedo=mix(albedo,stand_color,crowned);
    }
#endif
    // Resolve the shelf from the sampled height and the local normal.
    // Bare beaches and estuarine mud flats are independent of urban quays.
    float open_water=smoothstep(.09,.8,ecology.g);
    float coast_reach=smoothstep(.08,.39,ecology.g)*(1.-smoothstep(4.,22.,measured));
    float sandy=max(strand_map,smoothstep(.39,.82,ecology.b)*(1.-bank_mask));
    float mud=max(flats,(1.-smoothstep(.05,.35,ecology.b))*(1.-bank_mask));
    float washed=measured+(.49-detail.b)*.74+(.5-grit.r)*.19;
    float beach_edge=(1.-smoothstep(.84,1.46,washed))*(1.-hill);
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    // Loose sand lies on gentle slopes only. Where the floor in front of the
    // coast falls faster than about one in ten, the waves have left rock and
    // boulders, and one in three is the wall of a quay.
    if(has_waters && coast_reach>.001 && bank_mask<.999){
        float fall=coast_fall(real_st);
        float bare=smoothstep(.05,.11,fall)*(1.-bank_mask);
        float wall=smoothstep(.24,.34,fall)*smoothstep(.02,.15,settled);
        sandy*=1.-bare;
        mud*=1.-bare;
        beach_edge*=1.-bare;
        stone=max(stone,bare*(1.-wall));
    }
#endif
    float shore_rock=max(stone,smoothstep(.019,.13,1.-world_n.y)*(1.-strand_map));
    float tidal=coast_reach*(1.-smoothstep(.13,.51,settled))*(1.-street)*(1.-apron)*(1.-yard);
    float mapped=bank_mask*(1.-street)*(1.-apron);
    tidal=max(tidal,mapped*(1.-smoothstep(3.,15.,washed)));
    float runup=max(mapped,tidal*(1.-smoothstep(.45,1.8+sandy*4.5,washed)));
    float wet_sand=(1.-smoothstep(.24,1.2,washed))*(1.-sea)*runup;
    vec3 gravel=mix(vec3(.081,.069,.056),vec3(.259,.232,.19),mottling);
    vec3 strand=mix(vec3(.348,.294,.189),vec3(.623,.533,.349),detail.g);
    strand=mix(strand,vec3(.166,.138,.089),mud);
    vec3 shore=mix(gravel,strand,clamp((.47*beach_edge+.89*sandy+.72*mud)*(1.-shore_rock),0.,1.));
    float swash=washed+.25*detail.b;
    float wrinkle=sin(swash*16.+3.1*detail.r)*.047+sin(swash*2.1-.11*detail.g)*.048;
    vec3 outcrop=mix(vec3(.038,.034,.033),vec3(.213,.202,.183),smoothstep(.33,.65,grit.g));
    shore=mix(shore,outcrop,stone*.84);
    shore*=.82+.36*grit.g+wrinkle*(1.-stone)*small;
    albedo=mix(albedo,shore,runup*(1.-.88*trees*(1.-bank_mask))*(.58+.42*max(sandy,max(shore_rock,mud))));
    relief.xz+=stone*small*(grit.ba-.5)*.57;
    albedo*=1.-.28*wet_sand;

    // The outer part of a wet texel is the gravel fringe, or a stone
    // floodbank in built-up neighbourhoods. Do not colour roads, seawalls
    // or the opposite side of a runway with this transition.
    float inland=smoothstep(1.2,7.,measured)*(1.-bank_mask)*(1.-apron);
    float verge=inland*smoothstep(.127,.229,water_fraction)*(1.-smoothstep(.25,.33,water_fraction));
    float urban_bank=smoothstep(.03,.28,settled);
    float courses=fract(water_fraction*27.+detail.a*.24);
    float joint=(1.-smoothstep(.04,.12,abs(courses-.5)))*small;
    vec3 stone_face=vec3(.121,.127,.113)*(.74+.39*grit.r+.24*detail.r-.14*joint);
    vec3 alluvium=mix(vec3(.053,.072,.029),vec3(.196,.163,.113),smoothstep(.27,.76,mottling));
    vec3 riparian=mix(alluvium,stone_face,urban_bank)*(.72+.42*grit.g);
    float damp=smoothstep(.176,.285,water_fraction);
    riparian*=1.-.43*damp;
    albedo=mix(albedo,riparian,verge*(1.-street)*.86);
    relief.xz+=verge*(grit.gb-.5)*small*.17;

    // Wave energy follows the wind and the water surface available to it.
    // Keep the long swell on the ocean, with finer ripples on the rivers.
    vec3 view_w=mat3(INV_VIEW_MATRIX)*VIEW;
    vec3 water_n=vec3(0.,1.,0.);
    float wind_strength=clamp(length(breeze)*.078,0.,1.);
    float wave_energy=.22+.39*wind_strength+.27*open_water;
    float glancing=0.;
    float froth=0.;
    float sea_rough=-1.;
    float mirror=0.;
#if CURRENT_RENDERER == RENDERER_FORWARD_PLUS
    if(sea>.0001 && has_waters){
        Water w=water_at(real_st);
        // The table has cells of 200 m. Shoal towards the bank drawn here.
        float off=offshore(real_st);
        // Salt water that the grid of heights takes for land is a flat.
        float bay=w.pond>.5?1.5:w.fresh<.5?min(w.depth,.35):w.depth;
        float depth=max(.04,mix(bay*mix(.05,1.,smoothstep(threshold,.95,water_fraction)),
            min(w.depth,beach_depth(off,w.bank)),coast));
        float offered=length(vec2(w.wind_height,w.swell));
        float breaking=1.-water_limit(w,depth);
        vec2 px=dFdx(xz),py=dFdy(xz);
        vec4 waves=wave_slope(xz,px,py,w);
        // What is shorter than the trains: ripples of the wind and the
        // boils and seams of a current. They ride on the moving water.
        // Sheltered water has little room to raise them.
        float speed=length(w.current);
        float variance=wave_variance(w.wind)*smoothstep(0.,.35,w.wind_height+.05*w.wind)*.62+.0011;
        float eddies=.007*speed*speed;
        const float beat=9.;
        float turn=fract(sim_clock/beat);
        float other=fract(turn+.5);
        float blend=abs(2.*turn-1.);
        vec2 downwind=breeze*.045;
        vec2 ride=w.current;
        vec2 p0=tile-ride*(turn-.5)*beat,p1=tile-ride*(other-.5)*beat+vec2(13.1,7.7);
        float foot=max(length(px),length(py));
        // Unit variance whatever the blend of the two phases.
        float even=1./sqrt(blend*blend+(1.-blend)*(1.-blend));
        // Gusts darken the water in patches of a hundred metres.
        float grains=float(textureSize(grain,0).x);
        // Two sizes at an odd angle, so that no pattern repeats in sight.
        vec2 blown=tile-downwind*sim_clock*6.;
        float gust=.5*textureLod(grain,blown/2711.,max(4.,log2(max(1.,foot*grains/2711.)))).r+
            .5*textureLod(grain,vec2(blown.x*.8+blown.y*.6,blown.y*.8-blown.x*.6)/997.,max(4.,log2(max(1.,foot*grains/997.)))).g;
        float lively=clamp(1.+2.6*(gust-.5),.4,1.7);
        vec3 one=vec3(0.),two=vec3(0.);
        if(foot<1.1){
            one=wind_ripples(p0,ripple_axis,sim_clock,px,py,foot);
            two=speed>.02?wind_ripples(p1,ripple_axis,sim_clock,px,py,foot):one;
        }
        vec2 slope=waves.xy+mix(one.xy,two.xy,blend)*(speed>.02?even:1.)*sqrt(variance*.5)*lively;
        float rest=waves.w+variance*lively*lively*(1.-one.z);
        // Boils of the current, never finer than a pixel or 40 cm.
        float swirl=max(0.,log2(max(.4,foot*1.5)*grains/19.));
        float held=1.-smoothstep(1.5,6.,foot);
        if(eddies>1e-5 && held>0.){
            vec2 boil=mix(textureLod(grain,p0/19.,swirl).gb,textureLod(grain,p1/19.,swirl).gb,blend)-.5;
            slope+=boil*even*held*sqrt(eddies*.5)/.12;
        }
        rest+=eddies*(1.-held*held);
        float drops=min(1.,rain_rate/16.);
        if(rain_rate>.05){
            float close=1.-smoothstep(9.,45.,d);
            if(close>0.)slope+=rain_rings(tile,sim_clock,rain_rate)*close;
            rest+=.011*drops*(1.-.7*close);
        }
        water_n=normalize(vec3(-slope.x,1.,-slope.y));
        // Facets tilted towards the eye are the ones it sees at a low angle.
        // They keep a rough sea darker than a mirror near the horizon.
        float facing=clamp(dot(water_n,view_w),0.,1.);
        mirror=.98*pow(clamp(1.-sqrt(facing*facing+.8*rest),0.,1.),5.);
        sea_rough=clamp(pow(max(0.,rest*2.+.0002),.25),.09,.62);
        vec3 bed=mix(mix(strand,gravel,.35),vec3(.115,.088,.058),clamp(w.silt*1.6+.5*w.fresh,0.,1.))*.58;
        // Clouds of silt are drawn out along the current.
        float plume=mix(textureLod(grain,p0/311.,clamp(log2(max(1.,foot*.8)),0.,7.)).r,
            textureLod(grain,p1/311.,clamp(log2(max(1.,foot*.8)),0.,7.)).r,blend);
        w.silt*=.72+.56*plume+.2*(variation.r-.5);
        // Mapped mud flats cloud the water above them.
        w.silt=max(w.silt,.16*flats*(1.-smoothstep(4.,12.,depth)));
        bed=mix(bed,vec3(.17,.145,.105),flats);
        // Broken water stirs the bed.
        w.silt=min(1.,w.silt+.10*breaking*(1.-sandy*.6));
        vec3 water_color=water_tone(w,depth,bed);
        float caps=whitecap(w.wind)*smoothstep(.1,.8,w.wind_height);
        float lump=.6*detail.b+.4*textureLod(grain,p0/23.,clamp(log2(max(1.,foot*11.)),0.,7.)).g;
        float crest=waves.z*1.4+(lump-.5)*3.;
        // The rarer the caps, the higher the crest has to be. Seen from far
        // away only their share is left.
        float bar=.55*(sqrt(max(0.,-2.*log(max(caps,1e-6))))-1.);
        float foam=mix(smoothstep(-.12,.22,crest-bar),caps,smoothstep(.6,6.,foot));
        float drift=textureLod(grain,tile/900.,max(0.,log2(max(45.,foot)*grains/900.))).g;
        float lace=textureLod(grain,p0/9.,max(0.,log2(max(.2,foot)*grains/9.))).r;
        float beat_s=w.swell>w.wind_height?9.:max(2.,w.period);
        float broken=coast*(1.-w.fresh)*surf(tile,off,offered,beat_s,sim_clock,drift,lace,foot,w.bank);
        froth=clamp(max(foam*.9,broken),0.,1.);
        water_color=mix(water_color,vec3(.62,.69,.68),froth*.8);
        sea_rough=mix(sea_rough,.8,froth);
        float margin=brook*(1.-coast);
        water_color=mix(water_color,mix(albedo,gravel,.4),.85*margin);
        water_n=normalize(mix(water_n,relief,.88*margin));
        albedo=mix(albedo,water_color,sea);
    }
#endif
    if(sea>.0001 && sea_rough<0.){
        vec2 flow=normalize(breeze+vec2(.241,-.719));
        vec2 side=vec2(-flow.y,flow.x);
        vec2 large_uv=(tile-flow*(1.86+wind_strength*2.4)*sim_clock)/256.;
        vec2 wave_uv=(tile+side*(.75+.54*wind_strength)*sim_clock-flow*sim_clock*1.2)/32.;
        vec2 long_wave=textureLod(grain,large_uv,clamp(log2(max(1.,d/2220.)),0.,6.)).gb*2.-1.;
        vec2 short_wave=textureLod(grain,wave_uv,clamp(log2(max(1.,d/214.)),0.,7.)).gb*2.-1.;
        vec2 capillary=textureLod(grain,(tile+side*sim_clock*.34)/8.,clamp(log2(max(1.,d/84.)),0.,7.)).rg-.5;
        float salt=(1.-river)*clamp((1.-smoothstep(.12,3.,measured))*(.36+.92*open_water),0.,1.);
        float chop=wave_energy*(.38+.62*salt);
        vec2 slope=(long_wave*(.079+.051*salt)+short_wave*.102+capillary*small*.092)*chop;
        slope+=flow*dot(slope,flow)*.32;
        water_n=normalize(vec3(slope.x,1.,slope.y));
        glancing=pow(1.-clamp(dot(water_n,view_w),0.,1.),4.);
        float sediment=clamp(.64*settled+.37*mud+.46*(1.-open_water)+.2*variation.r,0.,1.);
        vec3 river_color=mix(vec3(.009,.070,.076),vec3(.069,.101,.071),sediment);
        river_color*=.688+variation.r*.31+.268*detail.g;
        float shallow=inland*(1.-smoothstep(.28,.68,water_fraction));
        river_color=mix(river_color,vec3(.051,.112,.078),.48*shallow);
        river_color*=1.-.15*shallow*(.34+.66*detail.r);
        vec3 lake_color=mix(vec3(.009,.063,.066),vec3(.016,.125,.122),variation.g);
        float lake=smoothstep(36.,352.,measured)*smoothstep(.09,.51,ecology.g);
        river_color=mix(river_color,lake_color,lake);
        float shoal=(1.-open_water)*(.69+.32*variation.g)+.28*smoothstep(-6.,-.12,measured);
        vec3 blue=mix(vec3(.006,.038,.069),vec3(.01,.091,.135),variation.r);
        vec3 shelf=mix(vec3(.026,.171,.156),vec3(.116,.151,.105),sediment);
        vec3 ocean=mix(blue,shelf,clamp(shoal,0.,1.));
        vec3 water_color=mix(river_color,ocean,salt);
        float reef=1.-smoothstep(.32,2.2,abs(washed));
        float crest=sin(5.4*washed+2.1*sim_clock+4.5*detail.r+2.55*short_wave.x);
        float shore_froth=(1.-river)*reef*smoothstep(.37,.89,crest+.42*grit.r)*tidal*(.16+.67*salt);
        float whitecaps=smoothstep(.76,1.18,long_wave.x+.4*short_wave.y)*salt*wind_strength;
        froth=clamp((shore_froth+.54*whitecaps)*(1.-smoothstep(1050.,6650.,d)),0.,1.);
        water_color=mix(water_color,vec3(.66,.759,.719),froth*.74);
        water_color+=vec3(.055,.079,.103)*glancing;
        float margin=brook*(1.-coast);
        water_color=mix(water_color,mix(albedo,gravel,.4),.85*margin);
        water_n=normalize(mix(water_n,relief,.88*margin));
        albedo=mix(albedo,water_color,sea);
    }
    RECEIVE(xz,level_position.y)
    float wet=surface_wetness*clamp(.79+.427*(grit.r-.5)+.134*(variation.g-.5),0.,1.)*(1.-sea);
    albedo*=mix(1.,.752,wet);
    vec3 n=normalize(mix(relief,water_n,sea));
    NORMAL=normalize(mat3(VIEW_MATRIX)*n);
    float high=max(0.,.55*origin_height+.45*level_position.y);
    float transmission=exp(-d*extinction*exp(-high*.000155));
    float toward=pow(max(0.,dot(-view_w,sunlight)),6.);
    vec3 into_sun=vec3(.14,.09,.055)*toward*(1.-night);
    vec3 air=airlight(haze,view_w,extinction)+into_sun;
    vec3 air_here=airlight(horizon_here(sky_entry),view_w,extinction)+into_sun;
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
    // Houses too far to be drawn still cover their part of the ground.
    float town_lit=-1.;
    if(sea<.99 && d>town_low.x*.99){
        vec3 region=town_region(xz,ecology.a);
        vec3 built=albedo;
        town_lit=town_cover(xz,INV_VIEW_MATRIX[3].xz,clamp(view_w.y,0.,1.),view_w,region,town_sun(xz,-VERTEX.z),built);
        albedo=mix(built,albedo,sea);
    }
    ALBEDO=albedo*transmission;
    SPECULAR=mix(.238+.197*wet+.19*wet_sand,(sea_rough>=0.?.25:.28)-.046*froth,sea)*transmission*(1.-crowned);
    float sky_rough=.151+.123*wave_energy+.042*variation.r+.135*froth+.083*(1.-small);
    if(sea_rough>=0.){sky_rough=sea_rough;glancing=0.;}
    ROUGHNESS=mix(.802+.134*grit.r-wet*(.168+.26*street)-.28*wet_sand,sky_rough,sea);
    METALLIC=.008;
    EMISSION=air*(1.-transmission)+crowned*(leaf*.12*(1.-night)+leaf_sheen(horizon_here(sky_entry),cloud_cover))*transmission;
    EMISSION+=air_here*sea*glancing*.26*transmission;
    EMISSION+=air_here*sea*mirror*(1.-froth)*.62*transmission;
    EMISSION+=vec3(3.26,.44,.024)*embers*transmission;
    // Integrated window and road flux replaces sub-pixel geometry. Stable
    // world-locked colour variation keeps clusters visible at altitude.
    if(night>.001){
        float land=(1.-sea)*(1.-apron);
        // Night-atlas samples integrate a roughly sixty-metre footprint.
        // Near the ground the illuminated facades and road fixtures are
        // already present. Confine their spill to streets and developed
        // land so it does not wash over the neighbouring wooded ridges.
        float range_blend=smoothstep(950.,7800.,d);
        float aerial=smoothstep(2600.,15900.,d);
        float urban_fraction=smoothstep(.024,.41,ecology.a);
        float terrain_loss=(1.-.71*trees)*(1.-.41*hill);
        float occupied_land=mix(.137,1.,urban_fraction)*terrain_loss;
        float spill=mix(.13,.82,aerial)*occupied_land;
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
        float occupied=mix(room_use.x,room_use.y,.36+.26*settled);
        vec3 light=window*(scatter+pinpoints)*occupied*spill;
        light+=vec3(.87,.67,.404)*.084*junction*max(lane,spill);
        // The road channel is an optical density, not a second set of
        // lamps. Blend to the corridor average once individual lamps
        // are sub-pixel. Rail ballast is dimmer than a divided highway.
        float supply=smoothstep(.003,.116,blocks);
        float city_light=(lane*(.027+.046*grit.a)+line_energy*spill*(.026+.12*range_blend))*
                         (.14+.86*supply);
        float major_light=main_routes.g*range_blend*(.133+.232*smoothstep(.01,.28,blocks))*
                          mix(.37,1.,max(occupied_land,lane));
        vec3 lamp=mix(amber,cool,.31*range_blend*main_routes.g);
        light+=lamp*max(city_light,major_light);
        light+=night_glow(albedo);
        EMISSION+=night*transmission*mix(light*land,vec3(.0018,.0043,.008),sea*.83);
    }
    SURFACE_LIGHT;
    if(town_lit>=0.)street_sun=town_lit;
}
