// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <limits>
#include <array>

namespace aircombat {
namespace {
bool early(Weapon w){return w==Weapon::aim9b || w==Weapon::r3s || w==Weapon::pl2;}
bool infrared(Weapon type){
    return early(type) || type==Weapon::aim9l || type==Weapon::aim9m || type==Weapon::r60 || type==Weapon::r73 || type==Weapon::pl5e || type==Weapon::pl8 || type==Weapon::r27t
        || type==Weapon::tc1 || type==Weapon::aim9p4;
}
double store_mass(Weapon w){
    if(const auto* tank=external_tank(w))return tank->dry_kg;
    switch(w){
    // Non-flying range exhibits use one fitted, heavy test-body class.
    case Weapon::hq9:case Weapon::patriot2:case Weapon::s300:return 850.;
    case Weapon::aim9b:return 70.;
    case Weapon::r3s:case Weapon::pl2:return 75.;
    case Weapon::pl5e:return 83.;
    case Weapon::pl8:return 115.;
    case Weapon::aim9l: case Weapon::aim9m:case Weapon::tc1:case Weapon::aim9p4:return 86.;
    case Weapon::r60:return 45.;
    case Weapon::r73:return 102.;
    case Weapon::aim7:return 222.;
    case Weapon::aim120:case Weapon::pl12:case Weapon::tc2:case Weapon::mica:
    case Weapon::red_top_training:return 158.; // common game training class
    case Weapon::r27:return 249.;
    case Weapon::r27t:return 245.; // fitted training article
    case Weapon::pod:return 146.;
    case Weapon::practice:return 215.;
    default:return 0;
    }
}
// Distance from each simulated suspension origin to the first point on
// its rendered mesh. Keep in persistent ID order, checked by the bake.
constexpr std::array<double,int(Weapon::count)> nose_extent{
    0.,0.,1.419,1.419,1.022,1.445,1.838,2.025,.999,1.002,1.402,1.402,1.402,1.440,1.480,1.759,1.755,
    0.,0.,0.,0.,0.,0.,0.,0.,0.,1.815,0.,0.,1.419,1.755,1.419,3.30,2.65,3.70,1.755,1.605
};
double towards(double value,double target,double rate){
    return value+std::clamp(target-value,-rate*fixed_dt,rate*fixed_dt);
}
} // namespace

const Payload* payload(Weapon model){
    // Public subtypes and complete assembly masses only. See the source
    // notes in docs/simulation/stores.md. Guidance is independent of payload.
    using K=PayloadKind;
    static constexpr Payload catalog[]={
        {Weapon::aim9l,K::fragment,"WDU-17/B 环形破片",9.4,"USAF · AIM-9 / Designation-Systems"},
        {Weapon::aim9m,K::fragment,"WDU-17/B 环形破片",9.4,"USAF · AIM-9 / Designation-Systems"},
        {Weapon::r60,K::rod,"杆式",3.5,"Р-60М · Ракетная техника / DCS MiG-29"},
        {Weapon::r73,K::rod,"杆式",8.,"Р-73Э · Рособоронэкспорт"},
        {Weapon::aim7,K::fragment,"WDU-27/B 环形破片",40.,"USAF · AIM-7M / Designation-Systems"},
        {Weapon::r27,K::rod,"连续杆",39.,"Р-27Р1 · Рособоронэкспорт"},
        {Weapon::aim9b,K::fragment,"高爆破片",4.5,"Designation-Systems · AIM-9B"},
        {Weapon::r3s,K::fragment,"高爆破片",11.3,"Weaponsystems · Р-3С / DCS MiG-19P"},
        {Weapon::pl2,K::fragment,"高爆破片",0.,"霹雳系列资料 · 总质量口径不一"},
        {Weapon::pl5e,K::fragment,"破片式",0.,"霹雳-5E · 公开图文资料，破片杀伤式"},
        {Weapon::pl8,K::fragment,"高爆破片",11.,"GlobalSecurity · PL-8"},
        {Weapon::r27t,K::rod,"连续杆",39.,"Р-27Т1 · Рособоронэкспорт"},
        {Weapon::aim120,K::fragment,"高爆破片",0.,"参照 AIM-120A 外形拟合 · US Navy / Designation-Systems（批次参数未实装）"},
        {Weapon::pl12,K::unknown,"分类待核",0.,"PL-12 · 缺少对应型号依据"},
        {Weapon::tc1,K::fragment,"高爆预成破片",0.,"中科院 · 天劍一型"},
        {Weapon::tc2,K::fragment,"高爆预成破片",0.,"中科院 · 天劍二型"},
        {Weapon::aim9p4,K::unknown,"分类待核",0.,"AIM-9P4 · 缺少对应改型依据"},
        {Weapon::hq9,K::fragment,"破片式（试验拟合）",0.,"中国军网 · HQ-9 实拍，效果为通用模拟"},
        {Weapon::patriot2,K::fragment,"爆破破片式",0.,"美国陆军 · Patriot PAC-2"},
        {Weapon::s300,K::fragment,"破片式",0.,"S-300PMU-1 · 48N6E 公开资料"},
        {Weapon::mica,K::unknown,"训练展品",0.,"M2000-5 机队资料 · 展品使用通用模拟值"}
    };
    for(const auto& row:catalog)if(row.model==model)return &row;
    return nullptr;
}

Weapon Avionics::selected_weapon() const {
    if(rack<0)return gun_rounds>0?Weapon::gun:Weapon::none;
    if (rack>=int(mounts.size()) || !mounts[rack].selectable())
        return Weapon::none;
    return mounts[rack].store;
}
const Contact* Avionics::target() const {
    for(const auto& c:contacts)if(c.id==selected)return &c;
    return nullptr;
}
void Avionics::cycle_weapon(){
    for(int i=0;i<=max_stations;++i){
        if(++rack>=max_stations)rack=-1;
        if(rack<0 || (mounts[rack].state==Rack::loaded && mounts[rack].selectable()))break;
    }
    seek_time=cooling=0;
    seeker=Seeker::standby;
}
void Avionics::cycle_track(){
    int first=-1;
    bool found=false;
    for(const auto& c:contacts) {
        if(c.friendly)continue;
        if(first<0)first=c.id;
        if(found){first=c.id;break;}
        if(c.id==selected)found=true;
    }
    selected=first;
    lock_request=first>=0;
    locked=false;quality=0;
}
double Avionics::weight_of(Weapon w){return store_mass(w);}
Vec Avionics::envelope(Weapon w){
    if(const auto* tank=external_tank(w))return {tank->radius,tank->radius,.5*tank->length};
    // Extents of the generated models, in persistent ID order. Used for
    // first contact of suspended loads, independently of their mass.
    constexpr std::array<double,int(Weapon::count)> span{
        0.,0.,.226,.226,.141,.180,.356,.343,.156,.182,.218,.218,.218,.218,.283,.343,.203,
        0.,0.,0.,0.,0.,0.,0.,0.,0.,.228,0.,0.,.226,.203,.226,.41,.46,.39,.203,.28355
    };
    const double r=span.at(int(w));
    return {r,r,nose_extent.at(int(w))};
}
// Reproducible training lots: condition and the selected reliability mode
// govern the exercise. Variants have separate sample streams, without an
// invented country multiplier or an assertion about real production quality.
int exercise_fault(const Mission& m,int serial,Weapon type,double condition){
    if(!m.reliability || type==Weapon::none || type==Weapon::gun || external_tank(type))return 0;
    unsigned state=m.seed*1664525u+unsigned(serial)*1103515245u+unsigned(type)*2246822519u;
    auto draw=[&](){state=state*1664525u+1013904223u;return double(state>>8)/16777216.;};
    const double lot=.62+draw()*.76;
    const double mode[]={0.,.022,.145,.57};
    const double risk=saturate(mode[std::clamp(m.reliability,0,3)]*lot*(early(type)?1.8:.54)*(2.-saturate(condition)));
    if(draw()>risk)return 0;
    if(type==Weapon::practice)return 3;
    return 1+int(3.*draw());
}
bool Avionics::accepts(const Airframe& a,int k,Weapon w){
    if(k<0 || k>=a.carrier_count())return false;
    if(w==Weapon::none)return true;
    if(w==Weapon::red_top_training || a.id=="Lightning-F6")
        return a.id=="Lightning-F6" && k<2 && w==Weapon::red_top_training;
    if(ground_exhibit(w))return false; // trial-only, no airborne stations
    if(const auto* tank=external_tank(w)){
        if(a.id!=tank->aircraft)return false;
        if(k==a.center_index())return tank->center;
        if(k>=a.station_count())return tank->wing;
        return k<2 && tank->paired;
    }
    if(k>=a.station_count())return false;
    if(w==Weapon::mica)return a.id=="Mirage-2000-5" && k>=2 && k<6;
    if(a.id=="Mirage-2000-5")return k<2 && (w==Weapon::pod || w==Weapon::practice);
    if(w==Weapon::aim120)return a.id=="F-15C";
    // Only game components with a matching rail are offered. Index order
    // remains compatible with old four-station scenarios and telemetry.
    const bool mig=a.id=="MiG-29A";
    if(a.id=="F-5A")return (k==2||k==3)&&w==Weapon::aim9b;
    if(a.id=="MiG-21bis")return k<2 && w==Weapon::r3s;
    if(a.id=="J-12")return k<2 && w==Weapon::pl2;
    if(a.id=="J-8I")return k<4 && w==Weapon::pl2;
    if(a.id=="Su-15TM"){
        // Existing simulator exhibits only. The original medium-range
        // store is absent, so its station accepts a training shape.
        if(k<2)return w==Weapon::r60;
        if(k<4)return w==Weapon::practice;
        return w==Weapon::pod;
    }
    if(a.id=="F-CK-1A"){
        if(k<2)return w==Weapon::practice || w==Weapon::pod;
        if(k<6)return w==Weapon::tc1 || w==Weapon::aim9p4;
        return w==Weapon::tc2;
    }
    if(a.id=="J-10A"){
        if(k<2)return w==Weapon::practice || w==Weapon::pod;
        if(k<4)return w==Weapon::pl12 || w==Weapon::pl8;
        return w==Weapon::pl8;
    }
    if(a.id=="J-7G"){
        if(w==Weapon::practice || w==Weapon::pod)return k<2;
        return k<4 && (w==Weapon::pl5e || w==Weapon::pl8);
    }
    const bool shark=a.id=="F-20";
    const bool eagle=a.id=="F-15C";
    if(!mig&&!shark&&!eagle&&a.id!="F-5E")return false;
    const bool center=k<2;
    if(w==Weapon::practice || w==Weapon::pod)return center&&!eagle;
    if(a.id=="F-5E")return w==Weapon::aim9p4;
    if(mig)return w==Weapon::r73 || w==Weapon::r60 || (center && (w==Weapon::r27 || w==Weapon::r27t));
    if(eagle && k>=4)return w==Weapon::aim7;
    // The F-20 never entered service. What it fired and what is inferred
    // from its test years is in data/traits/armament-service.csv.
    return w==Weapon::aim9m || w==Weapon::aim9l || (shark && w==Weapon::aim9p4) || (center && w==Weapon::aim7);
}
// Rounds of all forward firing guns together, data/traits/guns.csv. Types
// that are not listed have none. Turrets and tail guns are not modelled.
int Avionics::gun_capacity(const Airframe& a){
    static constexpr std::pair<std::string_view,int> guns[]{
        {"F-20",560},{"F-5E",560},{"MiG-29A",150},{"F-100D",800},{"F-104G",725},{"F-105D",1028},{"F-15C",940},
        {"F-16C",500},{"F-14B",675},{"F-4E",640},{"F-5A",560},{"A-7E",1030},{"A-4E",200},{"A-10A",1174},
        {"MiG-21bis",200},{"Su-27S",150},{"MiG-23MLD",200},{"MiG-31B",260},{"MiG-27K",300},{"MiG-35S",100},
        {"Mirage-2000C",250},{"F-CK-1A",515},{"J-7G",120},{"J-8I",200},{"J-8II-PC",200},{"J-10A",200},{"J-12",200},
        {"Q-5A",200},{"JH-7A",300},{"H-5",200},{"F-2A",500},{"Su-17M4",160},{"Su-22M4",160},{"MiG-29M",100},
        {"FA-18A",578},{"Lightning-F6",240},{"Mirage-2000-5",250}
    };
    for(const auto& [id,rounds]:guns)if(id==a.id)return rounds;
    return 0;
}

std::string_view Avionics::inhibit(bool powered,bool on_ground,bool gun_trigger) const {
    if(!powered)return "power";
    if(!armed)return "safe";
    if(on_ground)return "ground";
    if(gun_trigger && mode==Mode::navigation)return "navigation";
    const auto selected_store=gun_trigger?Weapon::gun:selected_weapon();
    if(selected_store==Weapon::none)return "empty";
    if(selected_store==Weapon::gun){
        if(gun_rounds<=0)return "empty";
        if(gun_heat>.95)return "heat";
    }else if(mounts[rack].state!=Rack::loaded)return "rack";
    if(release_wait>0.)return "wait";
    if(!gun_trigger && seeker!=Seeker::tracking)
        return seeker==Seeker::preparing?"preparing":"tracking";
    if(radio_store(selected_store) || infrared(selected_store)){
        const auto* contact=target();
        if(!contact || contact->friendly || contact->shared)return "target";
    }
    return {};
}

void Avionics::set_loadout(const Mission& m,const Airframe& a){
    const bool mig=a.id=="MiG-29A";
    const bool preset_ground=(m.scenario==Scenario::range && m.loadout==0) || m.loadout==2;
    rack=-1;
    for(int k=0;k<max_stations;++k){
        Station& slot=mounts[k];
        slot={};
        // The IDF's last two rails are fore and aft on the centreline.
        // They load the fuselage, each contributing equally to both sides.
        slot.side=k==a.center_index() || (a.body_station(k) && a.stations[k].x==0.)?2:k%2;
        slot.location=a.stations[k];
        if(k>=a.carrier_count())continue;
        Weapon w=Weapon::none;
        if(k>=a.station_count()){
            if(a.id==m.aircraft)w=k==a.center_index()?m.center_tank:m.wing_tanks[k-a.station_count()];
        }else if(m.fit && a.id==m.aircraft)w=(*m.fit)[k];
        else if(m.loadout!=3){
            if(a.id=="F-5A")w=Weapon::aim9b;
            else if(a.id=="Lightning-F6"){
                // Inert exhibits. The unused entries remain empty so old
                // six-position loadouts keep their original index order.
                if(k<2 && !preset_ground)w=Weapon::red_top_training;
            }
            else if(a.id=="MiG-21bis")w=Weapon::r3s;
            // The IR rounds use the same pair of stations as the optional
            // drop tanks. The prototype had provision for two PL-2.
            else if(a.id=="J-12")w=k<2 && !preset_ground?Weapon::pl2:Weapon::none;
            else if(a.id=="J-8I")w=Weapon::pl2;
            else if(a.id=="Su-15TM"){
                if(k<2 && !preset_ground)w=Weapon::r60;
                else if(preset_ground)w=k==2?Weapon::practice:k==5?Weapon::pod:Weapon::none;
            }
            else if(a.id=="Mirage-2000-5"){
                if(preset_ground)w=k==0?Weapon::practice:k==1?Weapon::pod:Weapon::none;
                else if(k>=2 && (m.loadout==0 || k<4))w=Weapon::mica;
            }
            else if(a.id=="F-CK-1A"){
                if(preset_ground)w=k==0?Weapon::practice:k==1?Weapon::pod:Weapon::none;
                else if(k==4 || k==5)w=Weapon::tc1;
                else if(k>=6 && m.loadout==0)w=Weapon::tc2;
                else if((k==2 || k==3) && m.loadout==1)w=Weapon::aim9p4;
            }
            else if(a.id=="J-10A"){
                if(preset_ground)w=k==0?Weapon::practice:k==1?Weapon::pod:Weapon::none;
                else if(k>=2)w=k<4 && m.loadout==0?Weapon::pl12:Weapon::pl8;
            }
            else if(a.id=="J-7G"){
                if(preset_ground)w=k<2?(k==0?Weapon::practice:Weapon::pod):Weapon::none;
                else if(m.loadout==1)w=k<4?Weapon::pl5e:Weapon::none;
                else w=k<2?Weapon::pl8:k<4?Weapon::pl5e:Weapon::none;
            }
            else if(a.id=="F-15C"){
                if(m.loadout==0 && !preset_ground)
                    w=(k==2 || k==3)?Weapon::aim9m:Weapon::aim120;
                else if(k<4)w=m.loadout==1?Weapon::aim9l:Weapon::aim9m;
                else if(m.loadout==0)w=Weapon::aim7;
            }
            else if(a.id=="F-5E"){
                if(k<2 && preset_ground)w=k==0?Weapon::practice:Weapon::pod;
                else if(k==2 || k==3)w=Weapon::aim9p4;
            }
            else if(k<2){
                if(preset_ground)w=k==0?Weapon::practice:Weapon::pod;
                else if(m.loadout==1)w=mig?Weapon::r60:Weapon::aim9l;
                else w=mig?Weapon::r27:Weapon::aim7;
            }else if(k<4 || (mig&&!preset_ground))w=mig?Weapon::r73:Weapon::aim9l;
        }
        if(w==Weapon::none || !accepts(a,k,w))continue;
        slot.store=w;
        slot.state=Rack::loaded;
        slot.weight_kg=weight_of(w);
        if(const auto* tank=external_tank(w)){
            slot.capacity_kg=tank->capacity();
            slot.fuel_kg=slot.capacity_kg*saturate(m.external_fuel);
            slot.weight_kg+=slot.fuel_kg;
        }else if(rack<0 && slot.selectable())rack=k;
    }
    gun_rounds=gun_capacity(a);
}
std::array<double,2> Avionics::weight() const {
    std::array<double,2> mass{};
    for(const auto& slot:mounts)if(slot.attached()){
        if(slot.side==2)for(auto& total:mass)total+=.5*slot.weight_kg;
        else mass[slot.side]+=slot.weight_kg;
    }
    return mass;
}
std::array<double,max_stations> Avionics::suspended()const{
    std::array<double,max_stations> result{};
    for(unsigned i=0;i<mounts.size();++i){
        const auto& m=mounts[i];
        if(m.attached())result[i]=m.weight_kg;
    }
    return result;
}
void Avionics::power_down(bool clear_visual){
    radar=locked=lock_request=trigger=armed=false;
    seeker=Seeker::safe;
    selected=track=-1;
    quality=seek_time=heat_signal=0;
    if(clear_visual){contacts.clear();return;}
    for(auto& c:contacts){c.signal=0.;c.infrared=false;c.heat=0.;c.shared=false;}
    std::erase_if(contacts,[](const Contact& c){return !c.visual;});
}

FlightSurface sweep_surface(const Structure& structure,Vec start,Vec end,double pad) {
    return sweep_skin(collision_skin(structure,{},0.),start,end,pad);
}

const char* Effector::observation() const {
    if(!infrared(type) && !radio_store(type) && !ground_exhibit(type))return nullptr;
    if(attached_to>=0)return "attached";
    if(test_body)return "test";
    if(fault==1 || charge<=0.)return "offline";
    if(distracted)return "diverted";
    if(target<0)return "lost";
    if(!tracking_sample)return "acquiring";
    return grace>0.?"interrupted":"tracking";
}

void World::avionics(AircraftSlot& a) {
    auto& v=a.avionics;
    const bool bus=a.systems.state().powered;
    if(!bus){v.power_down(false);return;}
    v.gun_heat=std::max(0.,v.gun_heat-fixed_dt*.145);
    v.release_wait=std::max(0.,v.release_wait-fixed_dt);
    if(!v.target() && (v.lock_request || v.mode==Mode::vertical || v.mode==Mode::boresight ||
                       v.mode==Mode::helmet || v.mode==Mode::seeker)) v.cycle_track();
    const auto* contact=v.target();
    if(v.selected!=v.track){
        v.quality=0;v.track=v.selected;v.locked=false;
    }
    const Weapon w=v.selected_weapon();
    double az=0,el=0;
    if(v.mode==Mode::helmet){az=v.sight_azimuth;el=v.sight_elevation;}
    double cue=0.;
    if(contact && !contact->friendly && !contact->shared) {
        const auto d=relative(a.geo(),contact->position);
        double bearing=signed_deg(d.bearing_deg()-a.flight.heading_deg);
        const double elevation=std::atan2(d.up,d.horizontal())/radians-a.flight.pitch_deg;
        const double angle=std::hypot(signed_deg(az-bearing),el-elevation);
        const bool radar=v.radar && contact->signal>0;
        const bool visual=contact->visual;
        if(visual||radar){az=bearing;el=elevation;}
        const double sky=mission.hour>6 && mission.hour<19?.153:.062;
        const double background=elevation<0 ? .17 : sky;
        // Dimensionless contrast curves for the game's thermal display.
        // These are relative play profiles, not measured detector data.
        const double contrast=saturate(contact->heat-background);
        // First-generation exhibition profiles share a low contrast
        // sensitivity in the game's synthetic temperature display.
        const double heat=early(w)?saturate(contrast-.15)*.68:w==Weapon::r60?contrast*.81:w==Weapon::aim9l?contrast*.92:contrast;
        v.heat_signal=towards(v.heat_signal,heat,1.92);
        const double look=v.mode==Mode::boresight?20.:v.mode==Mode::vertical?27.:v.mode==Mode::helmet?63.:58.;
        const double ray=saturate(1.-angle/(look*1.3));
        const bool fresh=contact->age<.41;
        if(fresh && v.lock_request && angle<look) {
            if(infrared(w) && visual) cue=saturate(v.heat_signal*2.45)*(.7+.3*ray);
            if(radio_store(w) && radar) cue=1.;
            if(w==Weapon::gun && (visual||radar))cue=.92;
        }
    } else v.heat_signal=towards(v.heat_signal,0.,1.7);
    if(!v.armed)v.cooling=std::max(0.,v.cooling-fixed_dt*.094);
    else v.cooling=std::min(1.,v.cooling+fixed_dt*(infrared(w)?.436:1.65));
    v.seeker_azimuth=towards(v.seeker_azimuth,std::clamp(az,-78.,78.),116.);
    v.seeker_elevation=towards(v.seeker_elevation,std::clamp(el,-55.,55.),101.);
    v.quality=towards(v.quality,cue,cue>v.quality?.82:1.39);
    const bool previous=v.locked;
    v.locked=v.lock_request && v.quality>(v.locked?.295:.621);
    if(v.locked!=previous)record(v.locked?"track":"lost",a,v.selected,-1,v.quality,w);
    if(!v.armed)v.seeker=Seeker::safe;
    else if(w==Weapon::none)v.seeker=Seeker::standby;
    else if(v.cooling<1)v.seeker=Seeker::preparing;
    else if(v.locked || w==Weapon::gun || w==Weapon::practice || w==Weapon::pod) {
        v.seeker=Seeker::tracking;v.seek_time=.91;
    } else if(v.seek_time>0) {v.seek_time-=fixed_dt;v.seeker=Seeker::lost;}
    else v.seeker=v.quality>.04?Seeker::acquiring:Seeker::searching;
    if(v.cannon && v.inhibit(bus,a.flight.wow,true).empty()){
        // The separate trigger is momentary and never changes the selected store.
        const auto prior=v.rack;
        v.rack=-1;
        fire(a);
        v.rack=prior;
    }
    if(v.trigger && v.inhibit(bus,a.flight.wow,false).empty())
        fire(a);
    for(int i=0;i<max_stations;++i){
        auto& station=v.mounts[i];
        if (station.state==Rack::opening) {
            if(!v.armed){station.phase=0;station.state=Rack::loaded;continue;}
            station.phase+=fixed_dt*7.;
            if(station.phase>=1.){
                station.phase=0;station.state=Rack::departing;
                const auto type=station.store;
                const auto frame=a.frame();
                const auto pos=frame.world(station.location).added_to(a.geo());
                const Vec separation=type==Weapon::practice?Vec{0,-3.,0.}:Vec{0,-1.4,-6.};
                const int target=(type==Weapon::practice||type==Weapon::pod)?-1:v.selected;
                objects.push_back({++serial,a.id,target,type,pos,a.velocity()+frame.world(separation)});
                auto& token=objects.back();
                token.fault=exercise_fault(mission,token.serial,type,a.structure.section_health(Pylon0+i));
                if(token.fault==1){token.target=-1;token.charge=0.;}
                record("release",a,target,i,0.,type,pos);
                if(token.fault==1||token.fault==2)record(token.fault==1?"power_loss":"motor_loss",a,target,i,0.,type,pos);
                if(i==v.rack)v.cycle_weapon();
            }
        } else if(station.state==Rack::departing) {
            station.phase+=fixed_dt*4.;
            if(station.phase>=1.){station.phase=0;station.state=Rack::empty;}
        }
    }
}

void World::fire(AircraftSlot& a){
    auto& v=a.avionics;
    const Weapon type=v.selected_weapon();
    if(type==Weapon::gun) {
        if(v.gun_heat>.95 || v.gun_rounds<=0)return;
        const auto ori=a.frame();
        const auto start=ori.world({.193,.099,-a.spec.length_m*.396}).added_to(a.geo());
        objects.push_back({++serial,a.id,-1,type,start,a.velocity()-ori.back*641.});
        v.gun_rounds=std::max(0,v.gun_rounds-3);
        v.gun_heat+=.036;
        v.release_wait=.085;
        v.last_shot=time();
        record("gun",a,v.selected,-1,v.gun_heat,type,start);
        return;
    }
    if(type==Weapon::none || v.rack<0 || v.rack>=max_stations || v.mounts[v.rack].state!=Rack::loaded)return;
    if ((radio_store(type)||infrared(type)) && (!v.target() || v.target()->friendly || v.target()->shared))return;
    v.mounts[v.rack].state=Rack::opening;
    v.release_wait=.62;
    v.last_shot=time();
    record("latch",a,v.selected,v.rack,0.,type);
}

void World::update_objects(){
    for(auto& d:decoys){
        d.age+=fixed_dt;
        d.vel*=1.-fixed_dt*(d.hot?.69:1.72);
        d.vel.y-=fixed_dt*gravity;
        d.pos=(d.vel*fixed_dt).added_to(d.pos);
    }
    std::erase_if(decoys,[](const Decoy& d){return d.age>(d.hot?3.1:5.5);});
    for(auto& shot:objects) {
        auto& source=at(shot.owner);
        if(shot.attached_to>=0){
            const auto& carrier=at(shot.attached_to);
            if(carrier.end==End::shattered || carrier.structure.part(shot.attachment).detached){
                if(shot.retained_kg>0.){
                    Debris loose{shot.owner,-1,shot.pos,shot.vel,{},{}};
                    loose.mass=shot.retained_kg;loose.serial=++serial;
                    debris.push_back(loose);
                    auto& airframe=at(shot.attached_to);
                    if(airframe.end!=End::shattered){
                        const double r=std::clamp(.23*std::cbrt(loose.mass/80.),.11,.32);
                        airframe.dynamics.shed(loose.mass,shot.local,{r,r,nose_extent.at(int(shot.type))});
                        airframe.flight.mass_kg=std::max(1.,airframe.flight.mass_kg-loose.mass);
                    }
                }
                shot.age=-1.;continue;
            }
            shot.pos=carrier.frame().world(carrier.structure.material_point(shot.attachment,shot.local)).added_to(carrier.geo());
            shot.vel=carrier.velocity();
            continue;
        }
        const Geo prior=shot.pos;
        const Vec previous_velocity=shot.vel;
        const Vec prior_heading=shot.vel.normalized();
        const bool range_body=shot.test_body && ground_exhibit(shot.type);
        const bool seek=infrared(shot.type)||radio_store(shot.type)||range_body;
        shot.age+=fixed_dt;
        // Game projectiles use a stylized attraction to a visible marker;
        // they do not implement a real guidance or fuze control system.
        // Fictional exercise profiles: motor, coast and residual trail are
        // separate. Spent stores keep momentum but no permanent thrust.
        const double t=shot.age;
        if(!shot.test_body && (seek||shot.type==Weapon::pod)){
            const bool long_body=radio_store(shot.type);
            const double length=long_body?6.7:shot.type==Weapon::pod?1.12:3.28;
            const double fade=saturate((length-t)/.25);
            shot.motor=shot.fault==2?0.:fade*(long_body && t>2.2?.48:1.);
            shot.plume=shot.motor*(shot.type==Weapon::aim9m?.076:shot.type==Weapon::r73?.48:.87);
        }
        if(!shot.test_body && (seek || shot.type==Weapon::pod)){
            shot.reserve=saturate(shot.reserve-fixed_dt*shot.motor/(early(shot.type)?2.89:radio_store(shot.type)?5.94:3.22));
            shot.charge=saturate(shot.charge-fixed_dt*(early(shot.type)?.098:.027));
            if(shot.charge<=0.)shot.target=-1;
            if(shot.reserve<=0. || shot.fault==2)shot.plume=shot.motor=0.;
        }
        if(seek && !shot.test_body && shot.age>.19) {
            shot.tracking_sample=true;
            Vec line=shot.vel.normalized();
            if(shot.target>=0 && !shot.distracted) {
                auto& subject=at(shot.target);
                const Vec relative=Vec::between(shot.pos,subject.geo());
                const bool beam=radio_store(shot.type);
                const bool visible=beam ? source.avionics.locked && source.avionics.track==subject.id :
                  transmission(mission,shot.pos,subject.geo(),time()).infrared>.11;
                if(!subject.alive() || !visible)shot.grace+=fixed_dt;
                else shot.grace=0;
                if(shot.grace>.7) {
                    record("break_lock",source,subject.id,-1,shot.age,shot.type,shot.pos);
                    shot.target=-1;
                } else if(visible) {
                    for(const auto& lure:decoys) {
                        if(lure.owner!=subject.id || lure.hot==beam || lure.age>1.32)continue;
                        const unsigned lottery=(unsigned(shot.serial)*37u+mission.seed*59u+
                           unsigned((time()-lure.age)*10+.5)*53u)%100;
                        const unsigned tolerance=shot.type==Weapon::r60?74u:shot.type==Weapon::aim9m?33u:48u;
                        if(lottery<tolerance) {
                            shot.distracted=true;
                            line=Vec::between(shot.pos,lure.pos).normalized();
                            record("decoy",source,subject.id,-1,shot.age,shot.type,lure.pos);
                            break;
                        }
                    }
                    if(!shot.distracted){
                        // True 3D Proportional Navigation (N=3.5) with weapon-authentic
                        // lateral G limits, replacing unbounded 44 rad/s pure pursuit.
                        const double r_len=std::max(1.,relative.length());
                        const Vec v_rel=subject.velocity()-shot.vel;
                        const double closing=std::max(1.,-relative.dot(v_rel)/r_len);
                        const Vec los_rate=relative.cross(v_rel)/(r_len*r_len);
                        const double max_g=early(shot.type)?14.:shot.type==Weapon::r60?26.:
                            radio_store(shot.type)?28.:(shot.type==Weapon::r73||shot.type==Weapon::pl8)?38.:32.;
                        const double speed_m=std::max(120.,shot.vel.length());
                        Vec a_lat=los_rate.cross(line)*(3.5*closing);
                        // Gentle pure-pursuit term only at low closing speed (tail chase).
                        if(closing<80.){
                            const Vec aim_err=relative*(1./r_len)-line;
                            a_lat+=aim_err*(std::min(12.,max_g*.35)*gravity);
                        }
                        const double a_lim=max_g*gravity;
                        const double a_mag=a_lat.length();
                        if(a_mag>a_lim) a_lat=a_lat*(a_lim/a_mag);
                        line=(line+a_lat*(fixed_dt/speed_m)).normalized();
                    }
                }
            }
            const double run=radio_store(shot.type)?840.:581.;
            const double drift=std::exp(-fixed_dt*(.036+.081*(1.-shot.motor)));
            shot.vel=line*std::lerp(shot.vel.length()*drift,run,fixed_dt*1.52*shot.motor);
            shot.vel.y-=fixed_dt*gravity*(1.-shot.motor);
        } else {
            shot.vel.y-=gravity*fixed_dt;
            if(shot.type==Weapon::pod && shot.fault!=2 && shot.age<1.12)shot.vel+=shot.vel.normalized()*(fixed_dt*318.);
        }
        // Specific force magnitude. Axes are east, up and south. A free
        // fall therefore reads zero even when a camera is following it.
        if(seek)shot.load_g=((shot.vel-previous_velocity)/fixed_dt+Vec{0.,gravity,0.}).length()/gravity;
        shot.pos=(shot.vel*fixed_dt).added_to(shot.pos);
        shot.direction_rate=(shot.vel.normalized()-prior_heading)/fixed_dt;
        bool resolved=false;
        const auto axis=(shot.vel-(shot.test_body?source.velocity():Vec{})).normalized();
        const double nose=nose_extent.at(int(shot.type));
        const Vec tip=axis*nose;
        const double armed=seek&&shot.fault!=3?(shot.test_body?0.:(.42-(shot.age-fixed_dt))/fixed_dt):2.;
        FlightSurface first;
        AircraftSlot* target=nullptr;
        bool nearby=false;
        for(const auto& candidate:slots) {
            if(!candidate->alive())continue;
            if(shot.test_body?candidate.get()!=&source:candidate->team==source.team)continue;
            const auto& plane=*candidate;
            const auto end=Vec::between(plane.geo(),shot.pos);
            const auto start=Vec::between(plane.previous_position,prior);
            // The entire relative path can cross a wing between ticks.
            const auto radius=std::max(plane.spec.span_m,plane.spec.length_m)+nose+5.;
            if(end.length()>radius+(end-start).length())continue;
            const Vec old=plane.previous_basis.body(start);
            const Vec now=plane.frame().body(end);
            const auto skin=collision_skin(plane.structure,plane.flight,plane.systems.state().controls.gear);
            auto hit=sweep_skin(skin,old+plane.previous_basis.body(tip),now+plane.frame().body(tip));
            bool proximity=false;
            if(armed<=1. && !(shot.test_body && mission.test.contact_only)){
                const double begin=std::max(0.,armed);
                // The swept body is referenced at its centre. Trigger the
                // game proximity effect just clear of the displayed nose.
                const double reach=nose+.32;
                auto field=sweep_skin(skin,old+(now-old)*begin,now,reach);
                if(field.part>=0){
                    field.fraction=begin+(1.-begin)*field.fraction;
                    if(field.fraction<hit.fraction){hit=field;proximity=true;}
                }
            }
            if(hit.part<0 || hit.fraction>=first.fraction)continue;
            first=hit;target=candidate.get();nearby=proximity;
        }
        if(target){
            const double fraction=first.fraction;
            const auto frame=target->frame();
            const Vec direction=frame.body(axis);
            const auto center=Vec::between(prior,shot.pos)*fraction;
            const auto event_pos=(center+(nearby?Vec{}:tip)).added_to(prior);
            const auto age=shot.age-(1.-fraction)*fixed_dt;
            const Vec point=first.surface;
            const int part=first.part;
            const auto& material=target->structure.part(part);
            const Vec relative=shot.vel-Motion::flight(target->flight).point_velocity(point);
            const auto incoming=frame.body(relative);
            const double incidence=saturate(-incoming.normalized().dot(first.normal));
            const double kg=shot.type==Weapon::gun?.102:std::max(1.,store_mass(shot.type));
            const double effective=kg*target->flight.mass_kg/(kg+target->flight.mass_kg);
            const double kinetic=.5*effective*relative.squared();
            const double patch=shot.type==Weapon::gun?.079:std::clamp(.23*std::cbrt(kg/80.),.11,.32);
            const double area=std::max(.01,4.*(material.half.x*material.half.y+material.half.y*material.half.z+material.half.x*material.half.z));
            const double local_budget=target->structure.residual_work(part)*std::min(1.,6.*patch*patch/area);
            const double work=nearby?0.:std::min(kinetic*(.08+.92*incidence*incidence),local_budget*2.);
            const double retained=std::sqrt(std::max(0.,1.-work/std::max(.001,kinetic)));
            const Vec impulse=incoming*(effective*(1.-retained));
            const double initial_sheet=material.opened_m2;
            if(work>0.){
                target->structure.crush(part,point,impulse,patch,work,first.interval,first.panel);
                if(target->alive())target->dynamics.impulse(point,impulse);
                auto rigid=Motion::flight(target->flight);
                rigid.apply(point,frame.world(impulse));
                auto& f=target->flight;
                f.east_mps=rigid.velocity.x;f.climb_mps=rigid.velocity.y;f.north_mps=-rigid.velocity.z;
                f.p_rad_s=-rigid.omega.z;f.q_rad_s=rigid.omega.x;f.r_rad_s=-rigid.omega.y;
                target->absorb(part,point,impulse,work);
            }
            const double initial_opening=std::max(0.,material.opened_m2-initial_sheet);
            target->enter_cabin({part,point,impulse,work,initial_opening});
            if(shot.fault==3){
                // Only a penetrated, still supported patch can retain an
                // inert object. Spent and glancing objects remain ballistic.
                const double normal_work=kinetic*incidence*incidence;
                const bool embedded=incidence>.55 && normal_work>local_budget*.20 &&
                    kinetic<=local_budget && !material.detached;
                if(embedded){
                    shot.attached_to=target->id;shot.attachment=part;shot.axis=direction;
                    const double depth=patch*saturate(normal_work/std::max(.01,local_budget));
                    shot.local=point-direction*std::max(0.,nose-depth);
                    shot.vel=target->velocity();shot.plume=shot.motor=0.;
                    shot.pos=frame.world(shot.local).added_to(target->geo());
                    shot.retained_kg=kg;
                    target->dynamics.attach(kg,shot.local,{patch,patch,nose});
                    target->flight.mass_kg+=kg;
                    record("inert_contact",source,target->id,part,age,shot.type,event_pos,fraction);
                }else{
                    auto outgoing=incoming*retained;
                    if(incidence<.45)outgoing-=first.normal*(1.12*outgoing.dot(first.normal));
                    Debris loose{source.id,-1,event_pos,target->velocity()+frame.world(outgoing),{},{}};
                    loose.mass=kg;loose.half={patch*.5,patch*.5,std::max(.05,nose)};
                    loose.serial=++serial;debris.push_back(loose);
                    record(incidence<.45?"ricochet":"inert_exit",source,target->id,part,age,shot.type,event_pos,fraction);
                    resolved=true;
                }
                auto& event=history.back();
                event.effect_axis=axis;
                event.account(part,work,initial_opening);
            }else{
                BurstWork blast;
                double reach=0.,source_energy=0.;
                if(seek){
                    // Entertainment-scale effect budgets. Ring and pressure
                    // share a single budget. Neither assigns a breakup state.
                    // The old values were local damage budgets but were
                    // divided across the entire sphere as source energy.
                    // These are game effect tiers, not ordnance data.
                    const double scale=range_body?1.75:radio_store(shot.type)?1.:shot.type==Weapon::r60?.21:.38;
                    source_energy=1.76e8*scale;
                    reach=10.*std::cbrt(scale);
                    const auto origin=nearby?first.local:point-direction*.01;
                    const auto* article=payload(shot.type);
                    const double ring=article && article->kind==PayloadKind::rod?.58:0.;
                    blast=target->structure.burst(origin,direction,reach,source_energy,ring,point-origin);
                    // The nearest surface triggers the event. Each intersected
                    // patch contributes its own moment and transmitted work.
                    auto motion=Motion::flight(target->flight);
                    for(const auto& hit:blast.samples){
                        if(target->alive())target->dynamics.impulse(hit.point,hit.impulse);
                        motion.apply(hit.point,frame.world(hit.impulse));
                        target->absorb(hit.part,hit.point,hit.impulse,hit.work);
                        target->enter_cabin(hit);
                    }
                    auto& f=target->flight;
                    f.east_mps=motion.velocity.x;f.climb_mps=motion.velocity.y;f.north_mps=-motion.velocity.z;
                    f.p_rad_s=-motion.omega.z;f.q_rad_s=motion.omega.x;f.r_rad_s=-motion.omega.y;
                }
                if(!shot.test_body && work+blast.work>0.){++source.task.hits;source.task.score+=nearby?35:65;}
                record(nearby?"proximity":"direct",source,target->id,part,age,shot.type,event_pos,fraction);
                auto& event=history.back();
                event.effect_axis=axis;event.reach=reach;event.sectors=blast.contacts;event.source_energy=source_energy;
                event.account(part,work,initial_opening);
                for(const auto& hit:blast.samples)event.account(hit.part,hit.work,hit.opening);
                event.first_axis=frame.world(blast.first_axis);event.arc=blast.arc;
                resolved=true;
            }
            separate(*target,fraction);
            if(!shot.test_body && !target->alive()){++source.task.defeats;source.task.score+=200;}
        }
        if(shot.attached_to>=0)continue;
        const double ground_alt=ground.surface(shot.pos.lat,shot.pos.lon);
        if(!resolved && (shot.pos.alt<=ground_alt || shot.pos.alt<0)){
            const double prior_gap=std::max(0.,prior.alt-ground.surface(prior.lat,prior.lon));
            const double cur_gap=std::max(0.,shot.pos.alt-ground_alt);
            const double sub_f=std::clamp(prior_gap/std::max(1.e-6,prior_gap+(ground_alt-shot.pos.alt)+cur_gap),0.,1.);
            const Geo surf_pos{std::lerp(prior.lat,shot.pos.lat,sub_f),
                               std::lerp(prior.lon,shot.pos.lon,sub_f),
                               std::max(0.,std::lerp(prior.alt,shot.pos.alt,sub_f))};
            const double miss=relative(surf_pos,practice).horizontal();
            record("surface",source,-1,-1,miss,shot.type,surf_pos,sub_f);
            if(mission.scenario==Scenario::range && miss<96.){
                practice_hit=true;source.task.score+=120;
            }
            resolved=true;
        }
        const double lifetime=shot.test_body?10.:shot.type==Weapon::gun?2.75:radio_store(shot.type)?52.:seek?17.:46.;
        if(!resolved && shot.age>lifetime) {
            if(seek)record("expired",source,shot.target,-1,shot.age,shot.type,shot.pos);
            resolved=true;
        }
        if(resolved)shot.age=-1;
    }
    std::erase_if(objects,[](const Effector& o){return o.age<0.;});
}
} // namespace aircombat
