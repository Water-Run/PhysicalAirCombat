// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/interface.h>
#include <aircombat/atmosphere.hpp>
#include <aircombat/rain.hpp>
#include <aircombat/flight.hpp>
#include <aircombat/water.hpp>
#include <aircombat/wind_cone.hpp>
#include <aircombat/housing.hpp>
#include <aircombat/street_pages.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <aircombat/peripherals.hpp>
#include <aircombat/acoustics.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback_resampled.hpp>
#include <atomic>
#include <chrono>
#include <godot_cpp/variant/vector3.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/core/class_db.hpp>
#include "clipboard_files.hpp"
#include "window_frame.hpp"
#include "receiver_display.hpp"
#include "store_section.hpp"
#include "magazine_display.hpp"
#include <godot_cpp/classes/ref_counted.hpp>

namespace godot {
// A persistent native instance for each independent world. No file server,
// networking, HTML, JavaScript or browser process participates in simulation.
class FlightRuntime final : public RefCounted {
    GDCLASS(FlightRuntime, RefCounted)
public:
    bool clipboard_has_bitmap() const {return pac_clipboard::has_bitmap();}
    Ref<Image> clipboard_bitmap() const {return pac_clipboard::bitmap();}
    PackedStringArray clipboard_files() const { return pac_clipboard::files(); }
private:
    void* session = nullptr;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("open","data_root","terrain_file"), &FlightRuntime::open,DEFVAL(String()));
        ClassDB::bind_method(D_METHOD("clipboard_has_bitmap"), &FlightRuntime::clipboard_has_bitmap);
        ClassDB::bind_method(D_METHOD("clipboard_bitmap"), &FlightRuntime::clipboard_bitmap);
        ClassDB::bind_method(D_METHOD("clipboard_files"), &FlightRuntime::clipboard_files);
        ClassDB::bind_method(D_METHOD("exchange","payload"), &FlightRuntime::exchange);
        ClassDB::bind_method(D_METHOD("recorded_frame","payload"),&FlightRuntime::recorded_frame);
        ClassDB::bind_method(D_METHOD("fragments","slot"),&FlightRuntime::fragments);
        ClassDB::bind_method(D_METHOD("burn_sites"),&FlightRuntime::burn_sites);
        ClassDB::bind_method(D_METHOD("skin_field","slot"),&FlightRuntime::skin_field);
        ClassDB::bind_method(D_METHOD("weather_grid","preset","seed","runway"),&FlightRuntime::weather_grid);
        ClassDB::bind_static_method("FlightRuntime",D_METHOD("fitting_shape","kind","half","level","ground"),&FlightRuntime::fitting_shape);
        ClassDB::bind_method(D_METHOD("wind_cones","plan","places","seconds"),&FlightRuntime::wind_cones);
        ClassDB::bind_method(D_METHOD("column_rain","base","top","cover","activity","height","deficit"),&FlightRuntime::column_rain);
        ClassDB::bind_method(D_METHOD("drops","rate","density"),&FlightRuntime::drops);
        ClassDB::bind_method(D_METHOD("close"), &FlightRuntime::close);
    }
public:
    bool open(const String& root,const String& terrain) {
        close();
        session=ac_open_with(root.utf8().get_data(),terrain.utf8().get_data());
        return session!=nullptr;
    }
    String exchange(const String& message) {
        return String::utf8(ac_request(session,message.utf8().get_data()));
    }
    Array recorded_frame(const String& message) {
        const char* members=nullptr;
        const auto* view=ac_recorded_frame(session,message.utf8().get_data(),&members);
        Array result;
        result.push_back(String::utf8(view));
        result.push_back(members?String::utf8(members):String());
        // Freeze the dynamic buffers now. After the next solver step it
        // would be too late to recover the skin, debris and burn sites
        // belonging to the packet being decoded on another core.
        const int count=members?ac_recorded_slots(session,nullptr,0):0;
        std::array<int,16> local{};
        std::vector<int> extra;
        if(count>int(local.size()))extra.resize(count);
        auto* slots=extra.empty()?local.data():extra.data();
        Dictionary fields;
        if(count && ac_recorded_slots(session,slots,count)==count){
            for(int i=0;i<count;++i)fields[slots[i]]=skin_field(slots[i]);
        }
        result.push_back(fields);
        result.push_back(count?fragments(slots[0]):PackedFloat32Array());
        result.push_back(burn_sites());
        return result;
    }
    PackedFloat64Array burn_sites() const {
        PackedFloat64Array data;
        const int size=ac_burn_sites(session,nullptr,0);
        if(size>0 && data.resize(size)==OK)ac_burn_sites(session,data.ptrw(),size);
        return data;
    }
    PackedFloat32Array fragments(int slot) const {
        PackedFloat32Array instances;
        const auto count=ac_fragments(session,slot,nullptr,0);
        if(count>0 && instances.resize(count*16)==OK)
            ac_fragments(session,slot,instances.ptrw(),count);
        return instances;
    }
    PackedByteArray weather_grid(int preset,int seed,int runway)const{
        PackedByteArray result;
        try{
            const auto& pixels=aircombat::climate_grid(aircombat::Weather(preset),unsigned(seed),runway).pixels;
            if(result.resize(pixels.size())==OK)std::copy(pixels.begin(),pixels.end(),result.ptrw());
        }catch(const std::exception&){return {};}
        return result;
    }
    // The lengths that a sign (0), a row of lights (1) or a wind cone (2) parts
    // into, each as rows of six: centre about the foot and size of a box that
    // takes contact. The picture is made from these, so nothing is struck that
    // is not drawn. Level and ground belong to a row of lights alone.
    static Array fitting_shape(int kind,int half,double level,const PackedFloat64Array& ground){
        using aircombat::Fitting;
        Array result;
        if(kind<0 || kind>4 || (kind==1 && (half<1 || half>40 || ground.size()!=3)))return result;
        const auto f=kind==0?Fitting::board():kind==2?Fitting::cone():kind==3?Fitting::edge():kind==4?Fitting::slope():Fitting::rack(half,level,{ground[0],ground[1],ground[2]});
        for(const auto& p:f.pieces){
            PackedFloat64Array rows;
            for(const auto& cell:p.cells){
                const auto at=p.rest+cell.bounds.center,size=cell.bounds.half*2.;
                for(const double v:{at.x,at.y,at.z,size.x,size.y,size.z})rows.push_back(v);
            }
            result.push_back(rows);
        }
        return result;
    }
    // The cloth of wind direction indicators in the air of a flight plan, at
    // rows of latitude, longitude, altitude and ground. Needs no open world.
    // Per row: wind to the east, to the north, then droop and opening.
    PackedFloat32Array wind_cones(const Dictionary& plan,const PackedFloat64Array& places,double seconds)const{
        using aircombat::WindCone;
        PackedFloat32Array result;
        try{
            aircombat::Mission m;
            m.weather=aircombat::Weather(int(plan.get("weather",1)));
            m.seed=unsigned(int(plan.get("seed",20)));
            if(plan.has("weatherSeed"))m.weather_seed=unsigned(int(plan["weatherSeed"]));
            m.runway=int(plan.get("runway",0));
            m.cover=plan.get("cover",-1.);
            m.hour=plan.get("hour",16.5);
            if(plan.has("wind_east") && plan.has("wind_north")){
                m.measured=true;
                m.wind_east=plan["wind_east"];
                m.wind_north=plan["wind_north"];
                m.temperature=plan.get("temperature",m.temperature);
                m.pressure_msl=plan.get("pressure_msl",m.pressure_msl);
            }
            const int count=int(places.size()/4),stride=2+2*WindCone::links;
            if(result.resize(count*stride)!=OK)return {};
            auto* out=result.ptrw();
            for(int i=0;i<count;++i,out+=stride){
                const auto* p=places.ptr()+i*4;
                const auto air=aircombat::air_at(m,{p[0],p[1],p[2]},seconds,p[3]);
                const auto cone=aircombat::wind_cone(std::hypot(air.wind.x,air.wind.z),air.density);
                out[0]=float(air.wind.x);out[1]=float(-air.wind.z);
                for(int k=0;k<WindCone::links;++k){
                    out[2+k]=float(cone.droop[k]);
                    out[2+WindCone::links+k]=float(cone.filled[k]);
                }
            }
        }catch(const std::exception&){return {};}
        return result;
    }
    double column_rain(double base,double top,double cover,double activity,double height,double deficit)const{
        return aircombat::column_rain(base,top,cover,activity,height,deficit);
    }
    Dictionary drops(double rate,double density)const{
        const auto r=aircombat::rain_spectrum(rate,density);
        Dictionary out;
        out["slope"]=r.slope;out["water"]=r.water;out["number"]=r.number;
        out["fall"]=r.fall;out["median"]=r.median;out["extinction"]=r.extinction;
        return out;
    }
    PackedFloat32Array skin_field(int slot)const{
        PackedFloat32Array values;
        const auto n=ac_skin_field(session,slot,nullptr,0);
        if(n>0 && values.resize(n)==OK)ac_skin_field(session,slot,values.ptrw(),n);
        return values;
    }
    void close() {
        if (session) ac_close(session);
        session=nullptr;
    }
    ~FlightRuntime() override {close();}
};

class FlightDevices final : public RefCounted {
    GDCLASS(FlightDevices, RefCounted)
    std::unique_ptr<aircombat::Peripherals> hardware;
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("open","window_handle"),&FlightDevices::open);
        ClassDB::bind_method(D_METHOD("refresh"),&FlightDevices::refresh);
        ClassDB::bind_method(D_METHOD("snapshot"),&FlightDevices::snapshot);
    }
public:
    void open(int64_t handle){hardware=std::make_unique<aircombat::Peripherals>(std::uintptr_t(handle));}
    void refresh(){if(hardware)hardware->refresh();}
    Array snapshot(){
        Array result;
        if(!hardware)return result;
        for(const auto& s:hardware->sample()){
            Dictionary device;
            device["name"]=String::utf8(s.name.c_str());
            device["key"]=String::utf8(s.key.c_str());
            device["ready"]=s.ready;
            device["mask"]=s.axes_mask;
            PackedFloat32Array axes;
            for(auto a:s.axes)axes.push_back(a);
            device["axes"]=axes;
            PackedInt32Array pressed;
            if(s.ready){
                for(int i=0;i<128;++i)if(s.buttons[i])pressed.push_back(i+1);
                for(int j=0;j<4;++j)if(s.hats[j]>=0)pressed.push_back(129+j*8+s.hats[j]);
            }
            device["pressed"]=pressed;
            result.push_back(device);
        }
        return result;
    }
};

class FlightAtlas final : public RefCounted {
    GDCLASS(FlightAtlas, RefCounted)
    std::unique_ptr<aircombat::Terrain> atlas;
    aircombat::housing::Index housing;
    static PackedFloat32Array pack(const std::vector<float>& v){
        PackedFloat32Array a;
        a.resize(v.size());
        std::copy(v.begin(),v.end(),a.ptrw());
        return a;
    }
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("open","data_root","terrain_file"), &FlightAtlas::open,DEFVAL(String()));
        ClassDB::bind_static_method("FlightAtlas",D_METHOD("chart_batch","cells"), &FlightAtlas::chart_batch);
        ClassDB::bind_static_method("FlightAtlas",D_METHOD("street_page","body","vertices","indices","mode"), &FlightAtlas::street_page);
        ClassDB::bind_method(D_METHOD("region","west","south","width","height"), &FlightAtlas::region);
        ClassDB::bind_method(D_METHOD("overview"), &FlightAtlas::overview);
        ClassDB::bind_method(D_METHOD("horizon"), &FlightAtlas::horizon);
        ClassDB::bind_method(D_METHOD("elevation","latitude","longitude"), &FlightAtlas::elevation);
        ClassDB::bind_method(D_METHOD("waters","west","south"), &FlightAtlas::waters);
        ClassDB::bind_method(D_METHOD("shore","heights","columns","rows","west","south"), &FlightAtlas::shore);
        ClassDB::bind_method(D_METHOD("sea_state","plan"), &FlightAtlas::sea_state);
        ClassDB::bind_method(D_METHOD("water_at","plan","latitude","longitude","seconds"), &FlightAtlas::water_at);
        ClassDB::bind_method(D_METHOD("city_batch","data","roof_units","district","first","total","skip"), &FlightAtlas::city_batch);
    }
public:
    bool open(const String& root,const String& terrain){
        try{
            housing.open(std::string(root.utf8().get_data())+"/city/housing.bin");
            atlas=std::make_unique<aircombat::Terrain>(terrain.is_empty()?
                std::string(root.utf8().get_data())+"/terrain/strait.acd":std::string(terrain.utf8().get_data()));
            return true;
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return false;}
    }
    // Vertex arrays of a street or facade page kept in columns. An empty
    // array means that the sizes in the directory do not fit the page.
    static PackedByteArray street_page(const PackedByteArray& body,int64_t vertices,int64_t indices,int64_t mode) {
        PackedByteArray raw;
        if(vertices<4 || indices<3 || vertices>2000000 || indices>6000000 || mode<0)return raw;
        raw.resize(vertices*40+indices*4);
        if(!aircombat::street_pages::weave(body.ptr(),std::size_t(body.size()),std::uint32_t(vertices),std::uint32_t(indices),std::uint32_t(mode),raw.ptrw()))raw.clear();
        return raw;
    }
    // An RLM page is already a set of projected line segments. Keep a
    // unit normal and an unscaled lengthwise axis per segment so changing
    // view, zoom or line weight never needs to tessellate the roads again.
    static PackedFloat32Array chart_batch(const Array& cells) {
        struct Chunk { PackedVector2Array ends; int level; };
        std::vector<Chunk> chunks;
        int64_t count=0;
        for(int64_t i=0;i<cells.size();++i){
            if(cells[i].get_type()!=Variant::ARRAY)return {};
            const Array cell=cells[i];
            if(cell.size()<3 || cell[2].get_type()!=Variant::PACKED_VECTOR2_ARRAY)return {};
            const PackedVector2Array ends=cell[2];
            if(ends.size()%2)return {};
            count+=ends.size()/2;
            if(count>2000000)return {};
            chunks.push_back({ends,int(cell[1])});
        }
        PackedFloat32Array data;
        if(count<=0 || data.resize(count*12)!=OK)return {};
        auto* start=data.ptrw();
        auto* dst=start;
        for(const auto& chunk:chunks) {
            const auto* p=chunk.ends.ptr();
            for(int64_t j=0;j<chunk.ends.size();j+=2){
                const auto a=p[j], b=p[j+1];
                if(!a.is_finite() || !b.is_finite())continue;
                const auto v=b-a;
                const float length=v.length();
                if(!(length>.001f) || !std::isfinite(length))continue;
                const float inv=1.f/length;
                // Godot TRANSFORM_2D stores two padded rows followed by
                // INSTANCE_CUSTOM. Projection is applied by the map.
                *dst++=v.x; *dst++=-v.y*inv; *dst++=0; *dst++=(a.x+b.x)*.5f;
                *dst++=v.y; *dst++= v.x*inv; *dst++=0; *dst++=(a.y+b.y)*.5f;
                *dst++=inv; *dst++=chunk.level==2?.62f:1.f; *dst++=0; *dst++=0;
            }
        }
        if(dst-start<data.size())data.resize(dst-start);
        return data;
    }
    PackedFloat32Array region(int left,int bottom,int width,int height){
        try{
            if(atlas)return pack(atlas->region(left,bottom,width,height));
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());}
        return {};
    }
    // Distance to the coast and width of enclosed water for a page of heights,
    // two bytes per node, see water.hpp.
    PackedByteArray shore(const PackedFloat32Array& heights,int columns,int rows,double west,double south)const{
        PackedByteArray out;
        if(!atlas || columns<2 || rows<2 || heights.size()!=int64_t(columns)*rows)return out;
        try{
            const auto off=aircombat::shore_distance(heights.ptr(),columns,rows,south);
            const auto room=aircombat::shore_room(*atlas,heights.ptr(),columns,rows,west,south);
            if(out.resize(int64_t(off.size())*2)!=OK)return {};
            auto* p=out.ptrw();
            for(size_t i=0;i<off.size();++i){p[2*i]=off[i];p[2*i+1]=room[i];}
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return {};}
        return out;
    }
    // Three by three degrees of the water table, rows from the north: current,
    // depth and room in the first image, salinity, silt and bank in the second.
    Array waters(int left,int bottom)const{
        if(!atlas || !atlas->waters())return {};
        const auto& table=*atlas->waters();
        const int n=table.edge();
        PackedByteArray flow,mixture;
        if(flow.resize(int64_t(9)*n*n*4)!=OK || mixture.resize(int64_t(9)*n*n*3)!=OK)return {};
        auto* a=flow.ptrw();
        auto* b=mixture.ptrw();
        try{
            for(int j=0;j<3;++j)for(int i=0;i<3;++i){
                const int x=left+i-table.west(),y=table.north()-(bottom+3-j);
                const bool known=x>=0 && y>=0 && x<table.columns() && y<table.rows();
                const auto* page=known?table.page(x,y).data():nullptr;
                for(int r=0;r<n;++r)for(int c=0;c<n;++c){
                    static constexpr std::uint8_t open_sea[aircombat::Waters::planes]{128,128,120,255,0,0,87};
                    const auto* p=page?page+aircombat::Waters::planes*(r*n+c):open_sea;
                    const auto at=int64_t(j*n+r)*3*n+i*n+c;
                    std::copy_n(p,4,a+4*at);
                    std::copy_n(p+4,3,b+3*at);
                }
            }
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return {};}
        Array out;
        out.push_back(flow);out.push_back(mixture);
        return out;
    }
    static aircombat::Mission weather_of(const Dictionary& plan){
        aircombat::Mission m;
        m.weather=aircombat::Weather(int(plan.get("weather",1)));
        m.seed=unsigned(int64_t(plan.get("seed",20)));
        m.weather_seed=unsigned(int64_t(plan.get("weatherSeed",plan.get("seed",20))));
        m.runway=int(plan.get("runway",0));
        m.measured=plan.has("wind_east");
        m.wind_east=double(plan.get("wind_east",0.));
        m.wind_north=double(plan.get("wind_north",0.));
        return m;
    }
    Dictionary sea_state(const Dictionary& plan)const{
        Dictionary out;
        if(!atlas)return out;
        try{
            const auto& sea=aircombat::sea_waves(weather_of(plan),*atlas);
            using W=aircombat::Waves;
            PackedFloat32Array state=pack(sea.state),share;
            PackedFloat64Array exact;
            exact.resize(W::trains*8);
            for(int i=0;i<W::trains;++i){
                const auto& t=sea.train[i];
                const double v[8]{t.east,t.south,t.omega,t.phase,t.group_east,t.group_south,t.group_omega,t.group_phase};
                std::copy_n(v,8,exact.ptrw()+8*i);
            }
            share.resize(W::trains*W::grades);
            for(int g=0;g<W::grades;++g)std::copy_n(sea.share[g].data(),int(W::trains),share.ptrw()+g*W::trains);
            out["width"]=sea.wide;out["height"]=sea.high;out["west"]=sea.west;out["south"]=sea.south;
            out["cells"]=int(W::cells);out["state"]=state;out["trains"]=exact;out["share"]=share;
            static const auto tile=aircombat::ripple_tile(256);
            PackedByteArray ripples;
            if(ripples.resize(int64_t(tile.size()))==OK)std::copy(tile.begin(),tile.end(),ripples.ptrw());
            out["ripples"]=ripples;
            out["shortest"]=W::shortest;out["longest"]=W::longest;
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return {};}
        return out;
    }
    // Wet, still level, wave height, significant height, slope east and
    // south, velocity east, up and south, depth, salinity, silt.
    PackedFloat64Array water_at(const Dictionary& plan,double lat,double lon,double seconds){
        PackedFloat64Array out;
        if(!atlas || out.resize(12)!=OK)return out;
        try{
            const auto w=aircombat::water_surface(weather_of(plan),*atlas,{lat,lon,0.},seconds);
            const double v[12]{double(w.water),w.level,w.height,w.significant,-w.normal.x/w.normal.y,-w.normal.z/w.normal.y,
                               w.velocity.x,w.velocity.y,w.velocity.z,w.body.depth_m,w.body.fresh,w.body.silt};
            std::copy_n(v,12,out.ptrw());
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return {};}
        return out;
    }
    PackedFloat32Array overview(){return atlas?pack(atlas->coarse()):PackedFloat32Array{};}
    PackedFloat32Array horizon(){return atlas?pack(atlas->coarse(true)):PackedFloat32Array{};}
    PackedFloat32Array city_batch(const PackedFloat32Array& rows,bool rooftop,const String& district,
                                  int first,int total,const PackedInt32Array& skip) const {
        // Expand only the visible page. Retain original indices until after
        // the railway and landmark exclusions, just as for scenery contacts.
        PackedFloat32Array out;
        if(rows.size()%10 || rows.size()>2000000 || first<0 || total<first || rows.size()/10>total-first)return out;
        const aircombat::housing::Lots* lots=nullptr;
        try{lots=housing.find(district.utf8().get_data(),total);}
        catch(const std::exception& e){UtilityFunctions::push_error(e.what());return out;}
        const auto* p=rows.ptr();
        int n=0;
        const auto* end=skip.ptr();
        const auto* omit=end;
        if(skip.size()){
            end+=skip.size();
            omit=std::lower_bound(omit,end,first);
        }
        std::vector<aircombat::housing::Block> houses;
        houses.reserve(rows.size()/10);
        for(int i=0;i<rows.size()/10;++i){
            const int index=first+i;
            if(omit!=end && *omit==index){++omit;continue;}
            const int type=int(p[10*i+9]);
            if(type!=1 && type!=3)continue;
            aircombat::housing::Block block;
            std::copy_n(p+10*i,10,block.begin());
            aircombat::housing::emit_at(block,lots,index,[&](const auto& item){
                houses.push_back(item);
                ++n;
                if(rooftop && type==1 && item[4]>34.f)++n;
            });
        }
        if(n<=0 || out.resize(n*20)!=OK)return out;
        float* v=out.ptrw();
        for(const auto& item:houses){
            const int type=int(item[9]);
            const auto x=item[0],z=item[1],h=item[4],w=item[3],d=item[5];
            const auto c=std::cos(item[6]),s=std::sin(item[6]),r=item[8];
            const int style=int(item[7]);
            const float below=type==1?3.2f:0.f;
            const auto emit=[&](float elevation,float width,float height,float depth,float material,float red,float green,float blue){
                const float values[]={c*width,0,s*depth,x,0,height,0,elevation,-s*width,0,c*depth,z,
                    red,green,blue,r,width,height,depth,material};
                std::copy_n(values,20,v);v+=20;
            };
            const float k=.829f+.267f*r;
            const float wall=.554f+.238f*r;
            float red=wall+.043f,green=wall+.008f,blue=wall-.038f;
            if(style==1){red=.559f*k;green=.653f*k;blue=.723f*k;}
            if(style==2){red=.486f*k;green=.546f*k;blue=.584f*k;}
            // Estimated works draw their own walls and roofs from the seed of
            // the building. Airport structures keep the plain style 2 finish.
            const float material=style==2 && type==1?2.25f:float(style);
            if(type==3){red=.58f;green=.548f;blue=.494f;}
            emit(item[2]+.5f*(h-below),w,h+below,d,material,red,green,blue);
            if(rooftop && type==1 && h>34.f){
                // The fourth custom element of a rooftop carries its host
                // mesh height, including the buried skirt. Negative values
                // below -34 cannot overlap a material or HP01 style code.
                // Keep the normal width, height and depth of the roof unit.
                emit(item[2]+h+1.13f,w*.369f,2.39f,d*.54f,-(h+below),.717f,.702f,.663f);
            }
        }
        return out;
    }
    double elevation(double lat,double lon){
        if(!atlas || !std::isfinite(lat) || !std::isfinite(lon))return 0.;
        try{return atlas->elevation(lat,lon);}
        catch(const std::exception&){return 0.;}
    }
};

struct AudioSession {
    aircombat::audio::Scene scene;
    std::atomic<std::uint64_t> samples{0};
    std::atomic<unsigned> late_blocks{0};
    explicit AudioSession(const char* path):scene(path){}
};

class FlightPlayback final : public AudioStreamPlaybackResampled {
    GDCLASS(FlightPlayback,AudioStreamPlaybackResampled)
    std::array<aircombat::audio::Stereo,1024> scratch{};
    std::atomic<bool> active{false};
protected:
    static void _bind_methods(){}
public:
    std::shared_ptr<AudioSession> engine;
    void _start(double) override{
        if(!engine)return;
        engine->samples=0;engine->late_blocks=0;
        active.store(true,std::memory_order_release);
        begin_resample();
    }
    void _stop() override{active.store(false,std::memory_order_release);}
    bool _is_playing() const override{return active.load(std::memory_order_acquire);}
    float _get_stream_sampling_rate() const override{return float(aircombat::audio::sample_rate);}
    double _get_playback_position() const override{
        return engine?double(engine->samples.load())/aircombat::audio::sample_rate:0.;
    }
    int32_t _get_loop_count() const override{return 0;}
    void _seek(double) override{}
    void _tag_used_streams() override{}
    int32_t _mix_resampled(AudioFrame* dst,int32_t length) override{
        if(!active.load(std::memory_order_acquire) || !engine || length<=0)return 0;
        const auto begin=std::chrono::steady_clock::now();
        for(int start=0;start<length;){
            const int n=std::min(length-start,int(scratch.size()));
            engine->scene.mix(std::span(scratch.data(),std::size_t(n)));
            for(int i=0;i<n;++i){
                dst[i+start].left=scratch[i].left;
                dst[i+start].right=scratch[i].right;
            }
            start+=n;
        }
        engine->samples.fetch_add(length,std::memory_order_relaxed);
        const auto elapsed=std::chrono::duration<double>(std::chrono::steady_clock::now()-begin);
        if(elapsed.count()*aircombat::audio::sample_rate>length)
            engine->late_blocks.fetch_add(1,std::memory_order_relaxed);
        return length;
    }
};

class FlightSound final : public AudioStream {
    GDCLASS(FlightSound, AudioStream)
    std::shared_ptr<AudioSession> engine;
    static aircombat::Vec geometry(const Vector3& v){return {v.x,v.y,v.z};}
protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("open","data_root"), &FlightSound::open);
        ClassDB::bind_method(D_METHOD("submit","frame","offset","right","velocity","inside","feedback","rain_mm_h","surface_m"),
                             &FlightSound::submit,DEFVAL(false),DEFVAL(-1.),DEFVAL(-1.));
        ClassDB::bind_method(D_METHOD("metrics"), &FlightSound::metrics);
        ClassDB::bind_method(D_METHOD("clear"), &FlightSound::clear);
    }
public:
    bool open(const String& root) {
        try{
            engine=std::make_shared<AudioSession>(root.utf8().get_data());
            return true;
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return false;}
    }
    Ref<AudioStreamPlayback> _instantiate_playback() const override{
        Ref<FlightPlayback> playback;
        playback.instantiate();
        playback->engine=engine;
        return playback;
    }
    String _get_stream_name() const override {return "PhysicalAirCombat acoustics";}
    double _get_length() const override {return 0.;}
    bool _is_monophonic() const override{return true;}
    bool submit(const String& frame,Vector3 eye,Vector3 right,Vector3 velocity,bool inside,bool feedback,double rain_mm_h,double surface_m) {
        if(!engine)return false;
        try{
            engine->scene.listen(frame.utf8().get_data(),{geometry(eye),geometry(right),geometry(velocity),inside,feedback,rain_mm_h,surface_m});
            return true;
        }catch(const std::exception& e){UtilityFunctions::push_error(e.what());return false;}
    }
    Dictionary metrics() const{
        Dictionary report;
        if(!engine)return report;
        auto s=engine->scene.metrics();
        report["samples"]=static_cast<int64_t>(engine->samples.load());
        report["late"]=engine->late_blocks.load();
        report["peak"]=s.peak;report["voices"]=s.voices;report["booms"]=s.booms;
        report["rainGlass"]=s.rain_glass;report["rainSurface"]=s.rain_surface;
        report["thunderSources"]=s.thunder_sources;report["thunderArrivals"]=s.thunder_arrivals;
        return report;
    }
    void clear(){if(engine)engine->scene.clear();}
};

static void initialize(ModuleInitializationLevel level) {
    if(level==MODULE_INITIALIZATION_LEVEL_SCENE){
        GDREGISTER_CLASS(FlightRuntime);
        GDREGISTER_CLASS(WindowFrame);
        GDREGISTER_CLASS(FlightDetector);
        GDREGISTER_CLASS(FlightStoreSection);
        GDREGISTER_CLASS(FlightMagazine);
        GDREGISTER_CLASS(FlightAtlas);
        GDREGISTER_CLASS(FlightDevices);
        GDREGISTER_CLASS(FlightPlayback);
        GDREGISTER_CLASS(FlightSound);
    }
}
static void terminate(ModuleInitializationLevel) {}
}

extern "C" GDExtensionBool GDE_EXPORT aircombat_init(
    GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library,
    GDExtensionInitialization* initialization) {
    godot::GDExtensionBinding::InitObject init(get_proc,library,initialization);
    init.register_initializer(godot::initialize);
    init.register_terminator(godot::terminate);
    init.set_minimum_library_initialization_level(godot::MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
