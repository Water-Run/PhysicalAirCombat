// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/weapon_effects.hpp>
#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>
#include <array>

namespace aircombat {
namespace {
bool early(Weapon w){return w==Weapon::aim9b || w==Weapon::r3s || w==Weapon::pl2 || w==Weapon::pl2b;}
double store_mass(Weapon w){
    if(const auto* tank=external_tank(w))return tank->dry_kg;
    switch(w){
    // Non-flying range exhibits use one fitted, heavy test-body class.
    case Weapon::hq9:case Weapon::patriot2:case Weapon::s300:return 850.;
    case Weapon::aim9b:return 70.;
    case Weapon::r3s:case Weapon::pl2:return 75.;
    case Weapon::pl5e:return 83.;
    case Weapon::pl8:return 115.;
    case Weapon::aim9l:case Weapon::aim9m:case Weapon::aim9p4:return 86.;
    case Weapon::aim9x:return 84.;
    case Weapon::r60:return 45.;
    case Weapon::r73:return 102.;
    case Weapon::aim7:return 222.;
    case Weapon::aim7f:return 231.;
    case Weapon::pl2b:return 76.;
    case Weapon::aim120:case Weapon::aim120b:case Weapon::aim120c5:return 157.;
    case Weapon::mica:case Weapon::mica_ir:return 112.;
    case Weapon::tc1:case Weapon::magic2:return 90.;
    case Weapon::pl12:return 180.;
    case Weapon::tc2:return 182.;
    case Weapon::red_top_training:return 158.; // inert training article
    case Weapon::r27:return 249.;
    case Weapon::r27t:return 245.; // fitted training article
    case Weapon::pod:return 146.;
    case Weapon::practice:return 215.;
    default:return 0;
    }
}
struct Bounds {Weapon model; double nose,aft,half_side,waist;};
constexpr std::array<Bounds,int(Weapon::count)> bounds{{
#include "aircraft/store-geometry.inc"
}};
static_assert([]{
    for(int i=0;i<int(Weapon::count);++i)if(int(bounds[i].model)!=i)return false;
    return true;
}(),"Regenerate store bounds after changing the catalogue");
double towards(double value,double target,double rate){
    return value+std::clamp(target-value,-rate*fixed_dt,rate*fixed_dt);
}
// The airframe has already crossed this interval. Locate the physical
// departure on its swept path rather than starting at the end of the tick.
Geo departure_point(const AircraftSlot& a,Vec local,double fraction){
    const auto from=a.previous_basis.world(local).added_to(a.previous_position);
    const auto to=a.frame().world(local).added_to(a.geo());
    return (Vec::between(from,to)*fraction).added_to(from);
}

// JSBSim carries an external store as a point load and the ammunition as
// part of the initial dry weight. Only the latter needs a dry-mass change.
// Publish the remaining mass and equal recoil now, not one frame later.
void transfer_round(AircraftSlot& a,Vec location,double kg,Vec departure,bool internal){
    const auto impulse=departure*(-kg);
    if(internal)a.dynamics.shed(kg,location,{});
    a.dynamics.impulse(location,impulse);
    auto body=Motion::flight(a.flight);
    body.remove_mass(kg,location,{});
    body.apply(location,body.basis.world(impulse));
    body.write_mass(a.flight);
    a.flight.mass_kg=body.mass;
}
} // namespace

const Payload* payload(Weapon model){
    // Public subtypes and complete assembly masses only. See the source
    // notes in docs/simulation/stores.md. Guidance is independent of payload.
    using K=PayloadKind;
    static constexpr Payload catalog[]={
        {Weapon::aim9l,K::fragment,"WDU-17/B 环形破片",9.4,"USAF · AIM-9 / Designation-Systems"},
        {Weapon::aim9m,K::fragment,"WDU-17/B 环形破片",9.4,"USAF · AIM-9 / Designation-Systems"},
        {Weapon::aim9x,K::fragment,"环形破片",9.36,"U.S. Navy · AIM-9X Sidewinder Missile"},
        {Weapon::r60,K::rod,"杆式",3.5,"Р-60М · Ракетная техника / DCS MiG-29"},
        {Weapon::r73,K::rod,"杆式",8.,"Р-73Э · Рособоронэкспорт"},
        {Weapon::aim7f,K::rod,"Mk 71 连续杆",39.,"Designation Systems · AIM-7F / USAF · AIM-7"},
        {Weapon::aim7,K::fragment,"WDU-27/B 环形破片",40.,"USAF · AIM-7M / Designation-Systems"},
        {Weapon::r27,K::rod,"连续杆",39.,"Р-27Р1 · Рособоронэкспорт"},
        {Weapon::aim9b,K::fragment,"高爆破片",4.5,"Designation-Systems · AIM-9B"},
        {Weapon::r3s,K::fragment,"高爆破片",11.3,"Weaponsystems · Р-3С / DCS MiG-19P"},
        {Weapon::pl2b,K::fragment,"高爆破片",11.3,"霹雳二乙 · 新浪军事型号沿革 / Jane’s Air-Launched Weapons"},
        {Weapon::pl2,K::fragment,"高爆破片",0.,"霹雳系列资料 · 总质量口径不一"},
        {Weapon::pl5e,K::fragment,"破片式",0.,"霹雳-5E · 公开图文资料，破片杀伤式"},
        {Weapon::pl8,K::fragment,"高爆破片",11.,"GlobalSecurity · PL-8"},
        {Weapon::r27t,K::rod,"连续杆",39.,"Р-27Т1 · Рособоронэкспорт"},
        {Weapon::aim120,K::fragment,"WDU-33/B 爆破破片",23.,"Designation-Systems · AIM-120A/B"},
        {Weapon::aim120b,K::fragment,"WDU-33/B 爆破破片",23.,"Designation-Systems · AIM-120A/B"},
        {Weapon::aim120c5,K::fragment,"WDU-41/B 爆破破片",18.,"Designation-Systems · AIM-120C-5"},
        {Weapon::pl12,K::unknown,"分类待核",0.,"PL-12 · 缺少对应型号依据"},
        {Weapon::tc1,K::fragment,"高爆预成破片",0.,"中科院 · 天劍一型"},
        {Weapon::tc2,K::fragment,"高爆预成破片",0.,"中科院 · 天劍二型"},
        {Weapon::aim9p4,K::unknown,"分类待核",0.,"AIM-9P4 · 缺少对应改型依据"},
        {Weapon::hq9,K::fragment,"破片式（试验拟合）",0.,"中国军网 · HQ-9 实拍，效果为通用模拟"},
        {Weapon::patriot2,K::fragment,"爆破破片式",0.,"美国陆军 · Patriot PAC-2"},
        {Weapon::s300,K::fragment,"破片式",0.,"S-300PMU-1 · 48N6E 公开资料"},
        {Weapon::mica,K::fragment,"定向破片",0.,"MBDA · MICA RF / Weaponsystems · MICA，批次质量待核"},
        {Weapon::mica_ir,K::fragment,"定向破片",0.,"MBDA · MICA IR / Weaponsystems · MICA，批次质量待核"},
        {Weapon::magic2,K::fragment,"预成破片",0.,"Matra R550 Magic 2 · Forecast International，批次质量待核"}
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
namespace {
enum Group { cannon_group, radar_group, thermal_group, other_group, group_count };
Group group(Weapon w){
    if(w==Weapon::gun)return cannon_group;
    if(radio_store(w))return radar_group;
    if(infrared(w))return thermal_group;
    return other_group;
}
bool ready_to_select(const Station& m){return m.state==Rack::loaded && m.selectable();}

// A fitted release order where no type-specific wiring diagram is available.
// Prefer the smallest remaining lateral first moment, then the outer of
// equally balanced stations. Centreline stores contribute no lateral moment.
int balanced_station(const Avionics& v,Group wanted,Weapon exact=Weapon::none){
    double moment=0.;
    for(const auto& m:v.mounts)if(m.attached())moment+=m.location.x*m.weight_kg;
    int best=-1;
    double minimum=std::numeric_limits<double>::max();
    for(int i=0;i<max_stations;++i){
        const auto& m=v.mounts[i];
        if(!ready_to_select(m) || group(m.store)!=wanted || (exact!=Weapon::none && m.store!=exact))continue;
        const double residual=std::abs(moment-m.location.x*m.weight_kg);
        if(residual<minimum-1.e-6 || (best>=0 && std::abs(residual-minimum)<=1.e-6 &&
                std::abs(m.location.x)>std::abs(v.mounts[best].location.x))){
            best=i;minimum=residual;
        }
    }
    return best;
}
}
void Avionics::select_station(int index){
    const auto before=selected_weapon();
    rack=index;
    cooling=rack>=0?mounts[rack].preparation:0.;
    if(before!=selected_weapon()){
        heat_signal=0.;seek_time=0.;quality=0.;locked=false;
    }
    seeker=armed?Seeker::standby:Seeker::safe;
}
void Avionics::cycle_weapon(){
    int next=rack;
    for(int i=0;i<=max_stations;++i){
        if(++next>=max_stations)next=-1;
        if(next<0?gun_rounds>0:ready_to_select(mounts[next])){select_station(next);return;}
    }
    select_station(-1);
}
void Avionics::cycle_type(){
    const auto current=group(selected_weapon());
    for(int i=1;i<group_count;++i){
        const auto next=Group((int(current)+i)%group_count);
        if(next==cannon_group){
            if(gun_rounds>0){select_station(-1);return;}
        }else if(const int choice=balanced_station(*this,next);choice>=0){
            select_station(choice);return;
        }
    }
}
void Avionics::default_weapon(){
    if(initial_rack>=0 && ready_to_select(mounts[initial_rack]) && mounts[initial_rack].store==initial_store){
        select_station(initial_rack);return;
    }
    if(initial_store!=Weapon::none && initial_store!=Weapon::gun){
        const int match=balanced_station(*this,group(initial_store),initial_store);
        if(match>=0){select_station(match);return;}
        const int similar=balanced_station(*this,group(initial_store));
        if(similar>=0){select_station(similar);return;}
    }
    for(int i=0;i<max_stations;++i)if(ready_to_select(mounts[i])){select_station(i);return;}
    select_station(-1);
}
void Avionics::after_release(Weapon prior){
    const int same=balanced_station(*this,group(prior),prior);
    if(same>=0){
        // The departing rack is already empty. Keep the observation of
        // the same subject when the next identical station is prepared.
        rack=same;cooling=mounts[rack].preparation;
        return;
    }
    const int next=balanced_station(*this,group(prior));
    if(next>=0)select_station(next);
    else default_weapon();
}
void Avionics::prepare_stations(bool powered){
    for(auto& station:mounts){
        if(!station.attached() || !station.selectable()){station.preparation=0.;continue;}
        const double rate=powered && armed?(infrared(station.store)?.436:1.65):-.094;
        station.preparation=saturate(station.preparation+fixed_dt*rate);
    }
    cooling=rack>=0 && rack<max_stations?mounts[rack].preparation:0.;
}
void Avionics::cycle_track(){
    int first=-1;
    bool found=false;
    for(const auto& c:contacts) {
        if(c.friendly || c.shared || c.age>=.41)continue;
        if(first<0)first=c.id;
        if(found){first=c.id;break;}
        if(c.id==selected)found=true;
    }
    selected=first;
    if(first>=0)lock_request=true;
    locked=false;quality=0;
}
double Avionics::weight_of(Weapon w){return store_mass(w);}
double Avionics::body_radius(Weapon w){
    if(const auto* tank=external_tank(w))return tank->radius;
    return bounds.at(int(w)).waist;
}
double Avionics::nose(Weapon w){
    if(const auto* tank=external_tank(w))return .5*tank->length;
    return bounds.at(int(w)).nose;
}
double Avionics::axial_offset(Weapon w){
    const auto& shape=bounds.at(int(w));
    return .5*(shape.aft-shape.nose);
}
Vec Avionics::envelope(Weapon w){
    if(const auto* tank=external_tank(w))return {tank->radius,tank->radius,.5*tank->length};
    const auto& shape=bounds.at(int(w));
    return {shape.half_side,shape.half_side,.5*(shape.nose+shape.aft)};
}
void Station::dent_store(const Airframe& spec,int number,Vec point,double work,int band){
    if(!attached() || broken() || band==-1 || tank() || !(work>0.) || !std::isfinite(work))return;
    // Tanks have their own wall. The pod and the inert training articles
    // are not assumed to contain any of the powered-store modules.
    if(!payload(store) || weight_kg<=0.)return;
    // Structure::crush allocates one fifth to motion on this path.
    damage.deform(store,section_material(spec,Pylon0+number),point-location,.8*work,band);
}

double StoreDamage::capacity(Weapon store,const SectionMaterial& shell,int band){
    const auto half=Avionics::envelope(store);
    const auto waist=Avionics::body_radius(store);
    if(!(waist>0. && half.z>waist) || band<0 || band>2)return 0.;
    const double dry=Avionics::weight_of(store)*(1.-motor_fit(store).fraction);
    const double stock=std::max(0.,dry-burst_fit(store).inventory_kg);
    // Fit the dry load along its length. Only a collar one body diameter
    // wide resists the local tear. No real casing or failure table.
    const double length=half.z*(store_stations[band+1]-store_stations[band]);
    const double kg=stock*std::min(length,2.*waist)/(2.*half.z);
    return kg*shell.specific_work();
}

void StoreDamage::deform(Weapon store,const SectionMaterial& shell,Vec r,double available,int band){
    if(broken() || !(available>0.) || !std::isfinite(available))return;
    const auto half=Avionics::envelope(store);
    const auto waist=Avionics::body_radius(store);
    if(!(half.z>waist) || !(waist>0.))return;
    const double mid=Avionics::axial_offset(store);
    const double u=(r.z-mid)/half.z;
    if(band==-2){
        // Airframe, terrain and falling-part contacts report a position.
        // Reject a strike above the visible store on the carrier alone.
        if(std::abs(u)>1.+1.e-5)return;
        band=u<store_stations[1]?0:u<store_stations[2]?1:2;
        const auto t=saturate((u-store_stations[band])/(store_stations[band+1]-store_stations[band]));
        const double extent=half.x*std::lerp(store_widths[band],store_widths[band+1],t);
        if(std::max(std::abs(r.x),std::abs(r.y))>extent+1.e-5)return;
    }
    if(band<0 || band>=int(strain.size()))return;
    const double needed=capacity(store,shell,band);
    if(!(needed>0.))return;
    work_j+=available;
    double& local=strain[band];
    const double due=needed*(1.-local);
    local=available>=due?1.:local+available/needed;
    if(local>=1.){
        // Keep both centres on opposite sides of the installed point
        // mass even for an optical nose shorter than the rear section.
        const double span=half.z-std::abs(mid)-waist;
        split_z=std::clamp(r.z,-span,span);
        separation_j=std::min(needed*.5*shell.yield/shell.young/shell.work_strain(),
                              std::max(0.,available-due));
    }
}

void World::fracture_store(AircraftSlot& a,int n,Geo center,Vec velocity,Vec attitude,double fraction){
    const auto& station=a.avionics.mounts[n];
    const auto frame=Frame{-attitude.y/radians,attitude.x/radians,-attitude.z/radians};
    const auto kg=station.weight_kg;
    const Motion body{center,frame,velocity,{},Motion::box_tensor(kg,Avionics::envelope(station.store)),kg};
    split_store(*this,body,a.id,n,station.store,station.damage,fraction);
}

void World::separate_stores(AircraftSlot& a,double fraction){
    auto& av=a.avionics;
    for(int n=0;n<a.spec.carrier_count();++n){
        auto& station=av.mounts[n];
        if(!station.attached() || !station.broken() || station.weight_kg<=0.)continue;
        // A detached pylon already owns this mass in the carrier event.
        if(a.structure.part(Pylon0+n).detached)continue;
        auto body=Motion::flight(a.flight);
        const auto model=station.store;
        const auto kg=station.weight_kg;
        fracture_store(a,n,body.basis.world(station.location).added_to(a.geo()),
                       body.point_velocity(station.location),body.attitude(),fraction);
        body.remove_mass(kg,station.location,{});
        a.flight.mass_kg=body.mass;
        body.write_mass(a.flight);
        a.structure.station(n,0.);
        station.weight_kg=station.phase=station.preparation=0.;
        station.state=Rack::empty;
        a.commands.stores_kg=av.weight();
        if(av.rack==n)av.after_release(model);
    }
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
    // The selected EI has records of Magic II and MICA EM. A photo of
    // MICA IR on a Rafale does not establish carriage on this aircraft.
    if(a.id=="Mirage-2000-5")return k<2 && (w==Weapon::magic2 || w==Weapon::pod || w==Weapon::practice);
    if(w==Weapon::aim120 || w==Weapon::aim120b || w==Weapon::aim120c5)return a.id=="F-15C";
    // Only game components with a matching rail are offered. Index order
    // remains compatible with old four-station scenarios and telemetry.
    const bool mig=a.id=="MiG-29A";
    if(a.id=="F-5A")return (k==2||k==3)&&w==Weapon::aim9b;
    if(a.id=="MiG-21bis")return k<2 && w==Weapon::r3s;
    if(a.id=="J-12")return k<2 && w==Weapon::pl2;
    if(a.id=="J-8I")return k<4 && w==Weapon::pl2b;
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
    if(w==Weapon::aim9x)return eagle && k<4;
    if(mig)return w==Weapon::r73 || w==Weapon::r60 || (center && (w==Weapon::r27 || w==Weapon::r27t));
    // The LAU-128 wing rails take Sidewinders and AMRAAMs. A Sparrow
    // needs a fuselage ejector, even with the wing tank removed.
    if(eagle)return k>=4?(w==Weapon::aim7 || w==Weapon::aim7f):(w==Weapon::aim9m || w==Weapon::aim9l);
    // The F-20 never entered service. What it fired and what is inferred
    // from its test years is in data/traits/armament-service.csv.
    return w==Weapon::aim9m || w==Weapon::aim9l || (shark && w==Weapon::aim9p4) || (center && w==Weapon::aim7);
}
int Avionics::gun_capacity(const Airframe& a){
    int total=0;
    for(const auto& feed:gun_mount(a.id).feeds)total+=feed.rounds;
    return total;
}

std::string_view Avionics::tracking_reason() const {
    if(receiver(selected_weapon())==Receiver::none)return {};
    if(!lock_request)return "request";
    const auto* c=target();
    if(!c || c->friendly || c->shared || c->age>=.41)return "target";
    if(!in_view)return "view";
    if(radio_store(selected_weapon()) && (!radar || c->signal<=0.))return "echo";
    if(infrared(selected_weapon()) && ((!c->visual && !c->infrared) || heat_signal<=.02))return "contrast";
    return {};
}

std::string_view Avionics::inhibit(bool powered,bool on_ground,bool gun_trigger) const {
    if(!powered)return "power";
    if(!armed)return "safe";
    if(on_ground)return "ground";
    const auto selected_store=gun_trigger?Weapon::gun:selected_weapon();
    if(selected_store==Weapon::none)return "empty";
    if(selected_store==Weapon::gun){
        if(gun_rounds<=0)return "empty";
        bool online=false;
        for(const auto& feed:feeds)if(feed.type && feed.connected && feed.rounds>0){
            online=true;
            if(feed.active_heat()<.95*GunFeed::scale_j)return {};
        }
        if(!online)return "feed";
        return "heat";
    }else if(mounts[rack].state!=Rack::loaded)return "rack";
    if(release_wait>0.)return "wait";
    if(seeker==Seeker::preparing)return "preparing";
    if(const auto reason=tracking_reason();!reason.empty())return reason;
    if(seeker!=Seeker::tracking)return "tracking";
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
            else if(a.id=="J-8I")w=Weapon::pl2b;
            else if(a.id=="Su-15TM"){
                if(k<2 && !preset_ground)w=Weapon::r60;
                else if(preset_ground)w=k==2?Weapon::practice:k==5?Weapon::pod:Weapon::none;
            }
            else if(a.id=="Mirage-2000-5"){
                if(preset_ground)w=k==0?Weapon::practice:k==1?Weapon::pod:Weapon::none;
                else if(k<2)w=Weapon::magic2;
                else if(m.loadout==0 || k<4)w=Weapon::mica;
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
                    w=(k==2 || k==3)?Weapon::aim9m:Weapon::aim120c5;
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
    feeds=gun_mount(a.id).feeds;
    if(a.id==m.aircraft)
        for(size_t i=0;i<feeds.size();++i)feeds[i].belt=m.gun_belts[i];
    gun_rounds=gun_capacity(a);
    gun_heat=0.;
    initial_rack=rack;
    initial_store=selected_weapon();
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
    selected=track=supported=-1;
    quality=seek_time=heat_signal=0;
    if(clear_visual){contacts.clear();return;}
    for(auto& c:contacts){c.signal=0.;c.infrared=false;c.heat=0.;c.shared=false;}
    std::erase_if(contacts,[](const Contact& c){return !c.visual;});
}

FlightSurface sweep_surface(const Structure& structure,Vec start,Vec end,double pad) {
    return sweep_skin(receiver_skin(structure,{},0.),start,end,pad);
}

const char* Effector::observation() const {
    if(!infrared(type) && !radio_store(type) && !ground_exhibit(type))return nullptr;
    if(attached_to>=0)return "attached";
    if(test_body)return "test";
    if(offline() || charge<=0.)return "offline";
    if(distracted)return "diverted";
    if(target<0)return "lost";
    if(!tracking_sample)return "acquiring";
    return grace>0.?"interrupted":"tracking";
}

namespace {
// The radar/IRST/visual contact is the only cue on the aircraft. The
// mounted receiver has no access to the observed aircraft's true pose.
void rail_sensors(AircraftSlot& aircraft,bool bus,const Contact* contact){
    auto& v=aircraft.avionics;
    DetectorField field;
    field.ambient=aircraft.flight.static_air_c;
    field.external_power=true;
    for(int index=0;index<aircraft.spec.carrier_count();++index){
        auto& station=v.mounts[index];
        const auto& layout=receiver_layout(station.store);
        if(!station.selectable() || layout.pattern==ReceiverLayout::none)continue;
        const auto& p=aircraft.structure.part(Pylon0+index);
        field.powered=bus && v.armed && p.integrity()>0.;
        field.count=0;
        if(field.powered && index==v.rack && contact && contact->age<.41 && v.in_view &&
           !contact->shared && !contact->friendly){
            // Resolve the reported point from the actual mounting datum.
            // Bearing and elevation cannot be subtracted independently
            // under bank, near the nose or across a heading wrap.
            const auto centre=station.location-Vec{0.,0.,Avionics::nose(station.store)};
            const Vec head=aircraft.structure.material_point(Pylon0+index,centre);
            const auto local=aircraft.frame().body(Vec::between(aircraft.geo(),contact->position))-head;
            const bool canted=aircraft.spec.id=="F-15C" && index>=4 && index<8;
            const Frame optical{v.seeker_azimuth,v.seeker_elevation,canted?-45.:0.};
            const auto image=optical.body(local.normalized());
            if(-image.z>receiver_edge){
                const double x=image.x/std::sqrt(receiver_scale2),y=-image.y/std::sqrt(receiver_scale2);
                if(layout.radio()){
                    if(v.radar)field.add(x,y,saturate(contact->signal));
                }else if(contact->visual || contact->infrared)field.add(x,y,v.heat_signal);
            }
        }
        // Stop the rail clock at the same instant as mass transfer. The
        // free article will integrate the remaining fraction of this step.
        const double attached=station.state==Rack::opening && v.armed?
            std::clamp((1.-station.phase)/7.,0.,fixed_dt):fixed_dt;
        station.detector.advance(layout,field,attached);
    }
}
}

void World::avionics(AircraftSlot& a) {
    auto& v=a.avionics;
    const bool bus=a.systems.state().powered;
    v.prepare_stations(bus);
    v.gun_heat=0.;
    for(auto& feed:v.feeds)if(feed.type){
        const auto& section=a.structure.part(feed.support);
        feed.connected=section.active && !section.detached && section.integrity()>0.;
        if(feed.heat_j>0. || v.cannon)feed.cool(store_air_density(a.flight),a.flight.tas_mps,fixed_dt);
        if(feed.connected)v.gun_heat=std::max(v.gun_heat,feed.level());
    }
    if(!bus){advance_feeds(v.feeds,fixed_dt);rail_sensors(a,false,nullptr);v.power_down(false);return;}
    v.release_wait=std::max(0.,v.release_wait-fixed_dt);
    if(v.lock_request && (!v.target() || v.target()->shared || v.target()->age>=.41))v.cycle_track();
    const auto* contact=v.target();
    if(v.selected!=v.track){
        v.quality=0;v.track=v.selected;v.locked=false;
    }
    const Weapon w=v.selected_weapon();
    double az=0,el=0;
    if(v.mode==Mode::helmet){az=v.sight_azimuth;el=v.sight_elevation;}
    double cue=0.;
    v.in_view=false;
    if(contact && !contact->friendly && !contact->shared) {
        const auto d=Vec::between(a.geo(),contact->position);
        const auto [bearing,elevation,angle]=sight_angles(a.frame().body(d),az,el);
        const bool radar=v.radar && contact->signal>0;
        const bool optical=contact->visual || contact->infrared;
        if(optical||radar){az=bearing;el=elevation;}
        const double sky=mission.hour>6 && mission.hour<19?.153:.062;
        const double background=d.y<0. ? .17 : sky;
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
        v.in_view=angle<look;
        if(fresh && v.lock_request && v.in_view) {
            if(infrared(w) && optical) cue=saturate(v.heat_signal*2.45)*(.7+.3*ray);
            if(radio_store(w) && radar) cue=1.;
            if(w==Weapon::gun && (contact->visual||radar))cue=.92;
        }
    } else v.heat_signal=towards(v.heat_signal,0.,1.7);
    v.seeker_azimuth=towards(v.seeker_azimuth,std::clamp(az,-78.,78.),116.);
    v.seeker_elevation=towards(v.seeker_elevation,std::clamp(el,-55.,55.),101.);
    rail_sensors(a,bus,contact);
    // The carrier may still hold its own track while the selected optical
    // receiver is dark. Brief interruptions decay in the sensor element.
    if(v.armed && infrared(w) && v.rack>=0){
        const auto& detector=v.mounts[v.rack].detector;
        if(detector.output<=1.e-5)cue=0.;
    }
    v.quality=towards(v.quality,cue,cue>v.quality?.82:1.39);
    const bool previous=v.locked;
    v.locked=v.lock_request && v.quality>(v.locked?.295:.621);
    // The carrier and the store have separate instruments. Switching
    // stores discards that seeker's quality, but an established local
    // radar observation persists only while its actual source persists.
    const bool illuminating=v.lock_request && v.radar && contact && !contact->friendly && !contact->shared &&
        contact->age<.41 && contact->signal>0. && a.scanner_drive(false)>0.;
    if(!illuminating || v.supported!=v.track)v.supported=-1;
    if(illuminating && v.locked && radio_store(w))v.supported=v.track;
    if(v.locked!=previous)record(v.locked?"track":"lost",a,v.selected,-1,v.quality,w);
    if(!v.armed)v.seeker=Seeker::safe;
    else if(w==Weapon::none || w==Weapon::gun)v.seeker=Seeker::standby;
    else if(v.cooling<1)v.seeker=Seeker::preparing;
    else if((v.locked && v.tracking_reason().empty()) || w==Weapon::practice || w==Weapon::pod) {
        v.seeker=Seeker::tracking;v.seek_time=.91;
    } else if(v.seek_time>0) {v.seek_time-=fixed_dt;v.seeker=Seeker::lost;}
    else v.seeker=v.quality>.04?Seeker::acquiring:Seeker::searching;
    const bool firing=v.cannon && v.inhibit(bus,a.flight.wow,true).empty();
    if(firing){
        // The separate trigger never changes the selected store. A second
        // binding held at the same time cannot duplicate this cycle.
        const auto prior=v.rack;
        v.rack=-1;
        fire(a);
        v.rack=prior;
    }else{
        advance_feeds(v.feeds,fixed_dt);
    }
    if(v.trigger && v.rack>=0 && v.inhibit(bus,a.flight.wow,false).empty())fire(a);
    for(int i=0;i<max_stations;++i){
        auto& station=v.mounts[i];
        if (station.state==Rack::opening) {
            if(!v.armed || station.broken()){station.phase=0;station.state=Rack::loaded;continue;}
            station.phase+=fixed_dt*7.;
            if(station.phase>=1.){
                const double birth=saturate(1.-(station.phase-1.)/(fixed_dt*7.));
                station.phase=0;station.state=Rack::departing;
                const auto type=station.store;
                const auto frame=a.frame();
                const auto position=station.location+Vec{0.,0.,-.083};
                const auto pos=departure_point(a,position,birth);
                const Vec separation=type==Weapon::practice?Vec{0,-3.,0.}:Vec{0,-1.4,-6.};
                const int target=(type==Weapon::practice||type==Weapon::pod)?-1:v.selected;
                const auto velocity=Motion::flight(a.flight).point_velocity(station.location);
                objects.push_back({++serial,a.id,target,type,pos,velocity+frame.world(separation)});
                auto& token=objects.back();
                token.born_fraction=birth;
                token.detector=station.detector;
                token.rail=i;
                token.damage=station.damage;
                token.charge=token.detector.energy/DetectorState::capacity_j;
                // The four nacelle launchers on the Eagle clock the fins
                // by 45 degrees. Carry their roll through the handover,
                // including the aircraft's own bank (modeler/eagle.ts).
                token.up=a.spec.id=="F-15C" && i>=4 && i<8?
                    (frame.up-frame.right).normalized():frame.up;
                token.fault=exercise_fault(mission,token.serial,type,a.structure.section_health(Pylon0+i));
                if(token.fault==1){token.target=-1;token.charge=0.;}
                transfer_round(a,station.location,station.weight_kg,separation,false);
                station.weight_kg=0.;
                a.structure.station(i,0.);
                a.commands.stores_kg=v.weight();
                record("release",a,target,i,0.,type,pos,birth);
                if(token.fault==1||token.fault==2)record(token.fault==1?"power_loss":"motor_loss",a,target,i,0.,type,pos,birth);
                if(i==v.rack)v.after_release(type);
            }
        } else if(station.state==Rack::departing) {
            station.phase+=fixed_dt*4.;
            if(station.phase>=1.){station.phase=0;station.state=Rack::empty;}
        }
    }
}

namespace {
Vec gun_location(const AircraftSlot& a,const GunFeed& feed){
    // The nozzle, the outgoing mass and the reaction share the same
    // point on the moving support, including a bent wing root.
    return a.structure.material_point(feed.support,feed.lip());
}
}
void World::fire(AircraftSlot& a){
    auto& v=a.avionics;
    const Weapon type=v.selected_weapon();
    if(type==Weapon::gun){
        // Advance all magazines on the same clock. Ties have stable feed
        // order. Even a coarse tick can contain several individual rounds.
        while(v.gun_rounds>0){
            const auto [next,release]=next_feed(v.feeds,fixed_dt);
            if(next<0)break;
            auto& feed=v.feeds[next];
            const auto& gun=gun_type(feed.type);
            const auto muzzle=gun_location(a,feed);
            const int fired_from=feed.barrel;
            const auto back=a.structure.material_point(feed.support,feed.lip()+Vec{0.,0.,.1});
            const auto out=(muzzle-back).normalized()*gun.speed_mps;
            if(out.squared()<1.){feed.connected=false;continue;}
            // Full magazines are included in the starting airframe mass.
            // Their structural support is a fitted fuselage lump. No casing
            // or propellant mass is inferred from the projectile weight.
            if(!a.structure.release_equipment(Keel,gun.projectile_kg))break;
            const auto rigid=Motion::flight(a.flight);
            const auto carried=rigid.point_velocity(muzzle);
            const double birth=release/fixed_dt;
            const auto start=departure_point(a,muzzle,birth);
            objects.push_back({++serial,a.id,-1,type,start,carried+rigid.basis.world(out)});
            auto& projectile=objects.back();
            projectile.gun=feed.type;
            projectile.tracer=feed.fired%5==0; // mixed exercise belt, per magazine
            projectile.ammunition=feed.round_kind();
            projectile.feed=next;projectile.barrel=fired_from;
            projectile.born_fraction=birth;
            transfer_round(a,muzzle,gun.projectile_kg,out,true);
            feed.discharge(fixed_dt,release);
            --v.gun_rounds;
            v.gun_heat=std::max(v.gun_heat,feed.level());
            v.last_shot=time()+release;
            record("gun",a,v.selected,-1,v.gun_heat,type,start,birth);
            history.back().gun=feed.type;
            history.back().ammunition=projectile.ammunition;
            history.back().feed=next;history.back().article_serial=projectile.serial;
            history.back().barrel=fired_from;
            history.back().effect_axis=rigid.basis.world(out).normalized();
            history.back().carrier=carried;
            history.back().tracer=projectile.tracer;
        }
        advance_feeds(v.feeds,fixed_dt);
        return;
    }
    if(type==Weapon::none || v.rack<0 || v.rack>=max_stations || v.mounts[v.rack].state!=Rack::loaded)return;
    if ((radio_store(type)||infrared(type)) && (!v.target() || v.target()->friendly || v.target()->shared))return;
    v.mounts[v.rack].state=Rack::opening;
    v.release_wait=.62;
    v.last_shot=time();
    record("latch",a,v.selected,v.rack,0.,type);
}

void World::fly_object(Effector& shot,double flight_dt,bool preview){
    auto& source=at(shot.owner);
    const Geo prior=shot.pos;
    const Vec previous_velocity=shot.vel;
    const Vec prior_heading=shot.vel.normalized();
    const bool range_body=shot.test_body && ground_exhibit(shot.type);
    const bool seek=infrared(shot.type)||radio_store(shot.type)||range_body;
    shot.age+=flight_dt;
    if(!shot.test_body && (seek || shot.type==Weapon::pod)){
        const auto air=air_at(mission,shot.pos,time(),ground.surface(shot.pos.lat,shot.pos.lon));
        advance_motor(shot,air,flight_dt);
        if(seek)sample_receiver(*this,shot,source,air.temperature_c,flight_dt);
    }
    shot.vane_deflection={};
    if(seek && !shot.test_body && shot.tracking_sample){
        const bool was_diverted=shot.distracted;
        shot.distracted=false;
        if(shot.target>=0){
            const auto& subject=at(shot.target);
            if(shot.sample.source==SignalSource::none){
                shot.grace+=flight_dt;
                if(shot.grace>.7){
                    if(!preview)record("break_lock",source,subject.id,-1,shot.age,shot.type,shot.pos);
                    shot.target=-1;
                }
            }else{
                shot.grace=0.;
                shot.distracted=shot.sample.source==SignalSource::decoy;
                if(!preview && shot.distracted && !was_diverted)
                    record("decoy",source,subject.id,-1,shot.age,shot.type,shot.sample.offset.added_to(shot.pos));
                // The existing game steering law consumes only the
                // observed point. A lost observation supplies no turn.
                Vec line=shot.vel.normalized();
                const auto relative=shot.sample.offset;
                const double r_len=std::max(1.,relative.length());
                const Vec v_rel=shot.sample.velocity-shot.vel;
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
                // Attribute only a bounded part of the already solved
                // lateral demand to the vanes. A ballistic arc, coasting
                // or a dead motor cannot actuate the exhaust.
                if((shot.type==Weapon::r73 || shot.type==Weapon::aim9x) && shot.thrust_n>0.)
                    shot.vane_deflection=a_lat*(.21*shot.motor/a_lim);
                line=(line+a_lat*(flight_dt/speed_m)).normalized();
                shot.vel=line*shot.vel.length();
            }
        }
    }
    // Gravity continues under power. Non-steering trial bodies keep
    // the same ballistic path as the independent editor preview.
    if(shot.type==Weapon::gun)travel_round(shot,mission,ground,time()+shot.born_fraction*fixed_dt,flight_dt);
    else shot.pos=free_fall(prior,shot.vel,flight_dt);
    // Specific force magnitude. Axes are east, up and south. A free
    // fall therefore reads zero even when a camera is following it.
    if(seek)shot.load_g=((shot.vel-previous_velocity)/flight_dt+Vec{0.,gravity,0.}).length()/gravity;
    const auto heading=shot.vel.normalized();
    shot.direction_rate=(heading-prior_heading)/flight_dt;
    if(shot.free_axis.squared()>.5)integrate_store_spin(shot,flight_dt);
    else if(shot.up.squared()>0.)shot.up=(shot.up-heading*heading.dot(shot.up)).normalized();
}

AirframeEncounter airframe_encounter(World& world,Effector& shot,Geo prior,double birth,
                                    std::vector<std::vector<SkinCell>>& posed){
    const auto& source=world.at(shot.owner);
    const bool seek=infrared(shot.type)||radio_store(shot.type)||(shot.test_body && ground_exhibit(shot.type));
    const double flight_dt=(1.-birth)*fixed_dt;
    const auto axis=shot.test_body?(shot.vel-source.velocity()).normalized():shot.forward();
    const double nose=Avionics::nose(shot.type);
    const Vec tip=axis*nose;
    const double armed=seek && !shot.isolated_load()?
        (shot.test_body?0.:(Effector::safe_seconds-(shot.age-flight_dt))/flight_dt):2.;
    FlightSurface first;
    AircraftSlot* target=nullptr;
    bool nearby=false;
    std::vector<SkinCell>* target_skin=nullptr;
    for(const auto& candidate:world.slots) {
        if(!candidate->alive())continue;
        if(shot.test_body?candidate.get()!=&source:candidate->team==source.team)continue;
        const auto& plane=*candidate;
        const auto end=Vec::between(plane.geo(),shot.pos);
        const auto start=Vec::between(plane.previous_position,prior)-
            Vec::between(plane.previous_position,plane.geo())*birth;
        // The entire relative path can cross a wing between ticks.
        const auto radius=std::max(plane.spec.span_m,plane.spec.length_m)+nose+5.;
        if(shot.crossed==plane.id){
            // The whole chord has been charged. Re-arm contact with
            // this receiver only on leaving its broad-phase volume.
            if(start.length()<=radius)continue;
            shot.crossed=-1;
        }
        if(end.length()>radius+(end-start).length())continue;
        const Vec old=plane.previous_basis.body(start);
        const Vec now=plane.frame().body(end);
        if(posed.empty())posed.resize(world.slots.size());
        auto& skin=posed.at(plane.id);
        if(skin.empty())
            skin=receiver_skin(plane.structure,plane.flight,plane.systems.state().controls.gear);
        const auto encounter=store_contact(skin,old,now,plane.previous_basis.body(tip),
            plane.frame().body(tip),armed,!(shot.test_body && world.mission.test.contact_only));
        if(encounter.surface.part<0 || encounter.surface.fraction>=first.fraction)continue;
        first=encounter.surface;target=candidate.get();nearby=encounter.proximity;target_skin=&skin;
    }
    return {axis,tip,nose,armed,first,target,nearby,target_skin};
}

void World::update_objects(){
    for(auto& d:decoys){
        d.age+=fixed_dt;
        d.vel*=1.-fixed_dt*(d.hot?.69:1.72);
        d.vel.y-=fixed_dt*gravity;
        d.pos=(d.vel*fixed_dt).added_to(d.pos);
    }
    std::erase_if(decoys,[](const Decoy& d){return d.age>(d.hot?3.1:5.5);});
    // A receiver's pose is fixed within this interval until it absorbs
    // work. Lazily share the posed geometry across all probes. This cache
    // is never retained by another interval, worker, replay or World.
    std::vector<std::vector<SkinCell>> posed;
    store_crossings(posed);
    for(auto& shot:objects) {
        if(shot.age<0.)continue;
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
                        airframe.dynamics.shed(loose.mass,shot.local,Avionics::envelope(shot.type));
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
        const bool range_body=shot.test_body && ground_exhibit(shot.type);
        const bool seek=infrared(shot.type)||radio_store(shot.type)||range_body;
        const auto birth=shot.born_fraction;
        const double flight_dt=(1.-birth)*fixed_dt;
        if(flight_dt<=0.){shot.born_fraction=0.;continue;}
        const Vec initial_velocity=shot.vel;
        const double initial_drag=shot.drag_j,initial_wind=shot.wind_j,initial_path=shot.path_m;
        fly_object(shot,flight_dt);
        shot.born_fraction=0.;
        bool resolved=false;
        const auto [axis,tip,nose,armed,first,target,nearby,target_skin]=
            airframe_encounter(*this,shot,prior,birth,posed);
        const auto motion=Vec::between(prior,shot.pos);
        const auto tip_start=tip.added_to(prior);
        auto floor=store_surface(tip_start,motion,time()+birth*fixed_dt,flight_dt);
        const double until=std::min({1.,floor.fraction,first.fraction});
        if(shot.motor>0.)
            heat_nearby(*this,shot,(motion*(.5*until)).added_to(prior),birth+.5*(1.-birth)*until,flight_dt*until,posed);
        double surface_birth=birth;
        Geo surface_start=tip_start;
        Vec surface_velocity=initial_velocity;
        if(target && first.fraction<floor.fraction){
            const double fraction=birth+(1.-birth)*first.fraction;
            const auto frame=target->frame();
            const Vec direction=frame.body(axis);
            const auto center=Vec::between(prior,shot.pos)*first.fraction;
            const auto event_pos=(center+(nearby?Vec{}:tip)).added_to(prior);
            const auto age=shot.age-(1.-fraction)*fixed_dt;
            const Vec point=first.surface;
            const int part=first.part;
            auto arrival=shot.vel+Vec{0.,(1.-first.fraction)*flight_dt*gravity,0.};
            double entry_drag=shot.drag_j,entry_wind=shot.wind_j,entry_path=shot.path_m;
            if(shot.type==Weapon::gun){
                // Only the part of the path before the skin owns this
                // air work. A continuing round starts a second interval.
                auto partial=shot;
                partial.pos=prior;partial.vel=initial_velocity;
                partial.drag_j=initial_drag;partial.wind_j=initial_wind;partial.path_m=initial_path;
                travel_round(partial,mission,ground,time()+birth*fixed_dt,flight_dt*first.fraction);
                if(!shot.test_body || mission.test.gun_air)arrival=partial.vel;
                entry_drag=partial.drag_j;entry_wind=partial.wind_j;entry_path=partial.path_m;
            }
            auto rigid=Motion::flight(target->flight);
            const Vec relative=arrival-rigid.point_velocity(point);
            const auto incoming=frame.body(relative);
            const double incidence=saturate(-incoming.normalized().dot(first.normal));
            const double kg=shot.mass_kg();
            const double effective=1./(1./kg+rigid.inverse_mass(point,relative.normalized()));
            const bool inert=shot.inert_load() || (seek && first.fraction<armed);
            auto reaction=receive_store(target->structure,target->flight,target->systems.state().controls.gear,
                *target_skin,{first,nearby},shot.type,shot.gun,direction,incoming,effective,seek && !inert,shot.damage,
                {shot.ammunition,shot.shell_work_j});
            // A following projectile in the same step must see openings,
            // flex, missing stores and freshly disconnected material.
            if(!reaction.contact.samples.empty() || !reaction.burst.samples.empty())target_skin->clear();
            const auto& path=reaction.contact;
            shot.shell_work_j+=path.shell_j;
            const auto& blast=reaction.burst;
            if(!nearby && path.samples.empty())continue;
            Vec departure=arrival;
            auto receive=[&](const ContactSample& hit){
                if(target->alive())target->dynamics.impulse(hit.point,hit.impulse);
                rigid.apply(hit.point,frame.world(hit.impulse));
                target->absorb(hit.part,hit.point,hit.impulse,hit.work,hit.store_band);
                target->enter_cabin(hit);
            };
            for(const auto& hit:path.samples){
                receive(hit);
                departure-=frame.world(hit.impulse)/kg;
            }
            const auto envelope=Avionics::envelope(shot.type);
            const bool glance=inert && incidence<.45 && path.last_m<envelope.x && path.remaining_j>0.;
            if(glance){
                const Vec n=frame.world(first.normal);
                const double closing=std::max(0.,(rigid.point_velocity(point)-departure).dot(n));
                const auto bounce=n*(2.*closing/(1./kg+rigid.inverse_mass(point,n)));
                departure+=bounce/kg;
                rigid.apply(point,-bounce);
                if(target->alive())target->dynamics.impulse(point,frame.body(-bounce));
            }
            for(const auto& hit:blast.samples)receive(hit);
            auto& f=target->flight;
            f.east_mps=rigid.velocity.x;f.climb_mps=rigid.velocity.y;f.north_mps=-rigid.velocity.z;
            f.p_rad_s=-rigid.omega.z;f.q_rad_s=rigid.omega.x;f.r_rad_s=-rigid.omega.y;

            if(inert){
                const auto path_axis=incoming.normalized();
                const int stop=path.samples.back().part;
                const bool embedded=path.remaining_j<=0. && !target->structure.part(stop).detached;
                if(embedded){
                    shot.attached_to=target->id;shot.attachment=stop;shot.axis=direction;
                    shot.up=frame.body(shot.up);
                    shot.local=point+path_axis*path.last_m-direction*nose;
                    shot.vel=target->velocity();shot.plume=shot.motor=shot.thrust_n=0.;
                    shot.sample={};
                    shot.pos=frame.world(shot.local).added_to(target->geo());
                    shot.retained_kg=kg;
                    target->dynamics.attach(kg,shot.local,envelope);
                    target->flight.mass_kg+=kg;
                    record("inert_contact",source,target->id,stop,age,shot.type,event_pos,fraction);
                }else{
                    const auto exit=frame.world(path_axis*path.last_m).added_to(event_pos);
                    Debris loose{source.id,-1,exit,departure,{},{}};
                    loose.mass=kg;loose.half=envelope;
                    loose.serial=++serial;debris.push_back(loose);
                    record(glance?"ricochet":"inert_exit",source,target->id,part,age,shot.type,event_pos,fraction);
                    resolved=true;
                }
            }else{
                if(!shot.test_body && (!path.samples.empty() || blast.work>0.)){
                    ++source.task.hits;source.task.score+=nearby?35:65;
                }
                const auto origin=reaction.source_j>0. && shot.type!=Weapon::gun?
                    frame.world(reaction.origin-(nearby?first.local:point)).added_to(event_pos):event_pos;
                record(nearby?"proximity":"direct",source,target->id,part,age,shot.type,origin,fraction);
                if(shot.type==Weapon::gun && path.remaining_j>0.){
                    // Continue from first contact with the outgoing momentum.
                    // Do not teleport the round to the far side of a large
                    // carrier or charge that carrier a second time.
                    shot.crossed=target->id;
                    shot.drag_j=entry_drag;shot.wind_j=entry_wind;shot.path_m=entry_path;
                    shot.vel=departure;
                    shot.pos=event_pos;
                    travel_round(shot,mission,ground,time()+fraction*fixed_dt,(1.-fraction)*fixed_dt);
                    surface_birth=fraction;surface_start=event_pos;surface_velocity=departure;
                    floor=store_surface(event_pos,Vec::between(event_pos,shot.pos),time()+fraction*fixed_dt,(1.-fraction)*fixed_dt);
                }else resolved=true;
            }
            auto& event=history.back();
            event.article_serial=shot.serial;
            event.gun=shot.gun;
            if(shot.type==Weapon::gun){
                event.ammunition=shot.round_kind();
                event.feed=shot.feed;event.barrel=shot.barrel;
            }
            event.kinetic_j=reaction.kinetic_j;
            event.remaining_j=path.remaining_j;
            event.burst_work_j=blast.work;
            event.transfer=blast.transfer;
            event.effect_axis=axis;event.reach=reaction.reach;event.sectors=blast.contacts;event.source_energy=reaction.source_j;
            for(const auto& hit:path.samples)event.account(hit.part,hit.work,hit.opening,hit.travel_m);
            for(const auto& hit:blast.samples)event.account(hit.part,hit.work,hit.opening,0.,hit.heat_j);
            if(shot.type==Weapon::gun && !path.samples.empty() && event.deposited>0.){
                RoundContact flash;
                flash.normal=frame.world(first.normal);
                flash.travel=relative.normalized();
                flash.carrier=arrival-relative;
                flash.near_j=path.samples.front().work;
                flash.shell_j=path.shell_j;
                if(path.fractured){
                    flash.carry_j=path.carried_j;
                    flash.recoil_j=reaction.round.recoil_j;
                    flash.reserve_j=reaction.round.reserve_j;
                    flash.thermal_j=reaction.round.medium.thermal_j;
                    flash.heat_j=blast.heat_j;
                    flash.release=frame.world(reaction.origin-point);
                    flash.release_s=path.last_s;
                    event.air_j=blast.air_work;event.escaped_j=blast.escaped;
                    event.cloud_kg=blast.mass;event.propagation_s=blast.last_s;
                    event.to_surface=-flash.release;
                }
                auto facing=[&](const ContactSample& sample){
                    RoundContact::Facing result;
                    if(sample.part<Keel || sample.part>Tail || sample.opening<=0.)return result;
                    double nearest=std::numeric_limits<double>::infinity();
                    for(const auto& hole:target->structure.openings(sample.part)){
                        const auto pose=target->structure.material_point(sample.part,hole.center);
                        const auto d=(pose-sample.point).length();
                        if(d>=nearest || d>hole.radius+.04)continue;
                        nearest=d;
                        result={sample.part,hole.center,target->structure.part(sample.part).center};
                    }
                    return result;
                };
                flash.near_sheet=facing(path.samples.front());
                if(path.fractured){
                    for(const auto& hit:blast.samples){
                        if(!(hit.opening>0.) || hit.impulse.squared()<=0.)continue;
                        const auto outward=frame.world(hit.impulse).normalized()*(hit.outward?1.:-1.);
                        flash.glints.push_back({facing(hit),frame.world(hit.point-point),outward,
                            path.last_s+hit.arrival_s,hit.work,hit.heat_j,
                            2000.*std::sqrt(hit.opening/std::numbers::pi),hit.outward});
                    }
                    // Bound display traffic only. The receipt above includes
                    // every paid contact, including internal, non-luminous ones.
                    constexpr size_t visible=8;
                    if(flash.glints.size()>visible){
                        std::stable_sort(flash.glints.begin(),flash.glints.end(),[](const auto& a,const auto& b){
                            return a.work+a.heat>b.work+b.heat;
                        });
                        flash.glints.resize(visible);
                    }
                }
                if(path.remaining_j>0. && path.last_m>0.){
                    // A single sheet can be both entry and exit. Split
                    // that one debit between the two visible faces.
                    if(path.samples.size()==1)flash.near_j*=.5;
                    flash.far_j=path.samples.size()==1?flash.near_j:path.samples.back().work;
                    flash.back=flash.travel*path.last_m;
                    flash.far_sheet=facing(path.samples.back());
                    const double closing=(departure-flash.carrier).dot(flash.travel);
                    if(closing>0.)flash.delay_s=path.last_s;
                    else flash.far_j=0.;
                }
                flash.air_j=entry_drag;flash.wind_j=entry_wind;flash.distance_m=entry_path;
                event.article_serial=shot.serial;
                event.metal=std::make_shared<const RoundContact>(std::move(flash));
            }
            event.first_axis=frame.world(blast.first_axis);event.arc=blast.arc;
            if(blast.first_axis.squared()>.5)
                event.arc_seconds=std::make_shared<const std::array<double,32>>(blast.arc_s);
            if(shot.type!=Weapon::gun && reaction.source_j>0. && reaction.casing.broken()){
                // Secondary glints are attached to the paid faces, not
                // to the centre of the explosion. Keep their arrival times.
                RoundContact flash;
                flash.carrier=target->velocity();
                event.carrier=flash.carrier;
                for(const auto& hit:blast.samples)if(hit.opening>0. && hit.impulse.squared()>0.){
                    const auto normal=frame.world(hit.impulse).normalized()*(hit.outward?1.:-1.);
                    flash.glints.push_back({{},frame.world(hit.point-reaction.origin),normal,hit.arrival_s,
                        hit.work,hit.heat_j,std::min(56.,2000.*std::sqrt(hit.opening/std::numbers::pi)),hit.outward});
                }
                if(flash.glints.size()>12){
                    std::stable_sort(flash.glints.begin(),flash.glints.end(),[](const auto& a,const auto& b){return a.work>b.work;});
                    flash.glints.resize(12);
                }
                if(!flash.glints.empty())event.metal=std::make_shared<const RoundContact>(std::move(flash));
                event.article_serial=shot.serial;event.case_j=reaction.case_j;
                event.air_j=blast.air_work;event.escaped_j=blast.escaped;
                event.cloud_kg=blast.mass;event.propagation_s=blast.last_s;
                event.to_surface=frame.world(point-reaction.origin);
                // The casing is still moving. Remove the mass assigned to
                // the angular samples at the same datum before splitting.
                auto remnant=store_motion(shot);
                remnant.pos=center.added_to(prior);
                remnant.velocity=departure;
                if(shot.test_body){
                    auto aligned=shot;
                    aligned.free_axis=axis;
                    remnant.basis=store_frame(aligned);
                }
                const auto& load=store_units[StoreDamage::load];
                const double r=Avionics::body_radius(shot.type)*load.radius;
                remnant.remove_mass(blast.mass,{0.,0.,module_station(shot.type)},
                                    {r,r,envelope.z*(load.stop-load.start)});
                split_store(*this,remnant,source.id,-1,shot.type,reaction.casing,fraction,(1.-fraction)*fixed_dt);
                history.back().article_serial=shot.serial;
            }
            separate(*target,fraction);
            if(!shot.test_body && !target->alive()){++source.task.defeats;source.task.score+=200;}
        }
        if(shot.attached_to>=0)continue;
        if(!resolved && floor.part>=0){
            const auto surf_pos=floor.surface.added_to(surface_start);
            const double fraction=surface_birth+(1.-surface_birth)*floor.fraction;
            const double miss=relative(surf_pos,practice).horizontal();
            record("surface",source,-1,-1,miss,shot.type,surf_pos,fraction);
            auto& event=history.back();
            event.gun=shot.gun;event.article_serial=shot.serial;event.effect_axis=axis;
            const double kg=shot.mass_kg();
            auto arrival=surface_velocity+(shot.vel-surface_velocity)*floor.fraction;
            if(shot.type==Weapon::gun){
                auto partial=shot;
                partial.pos=surface_start;partial.vel=surface_velocity;
                travel_round(partial,mission,ground,time()+surface_birth*fixed_dt,(fraction-surface_birth)*fixed_dt);
                arrival=partial.vel;
                event.ammunition=shot.round_kind();event.tracer=shot.tracer;
            }
            event.surface=strike_at(mission,ground,floor,surf_pos,time()+fraction*fixed_dt,arrival,kg);
            // Static scenery is a terminal receiver. Normal work drives
            // ejection, sliding work drives the tangential fan.
            event.kinetic_j=event.deposited=.5*kg*event.surface->velocity.squared();
            if(seek && floor.fraction>=armed){
                StoreReaction release;
                open_casing(release,shot.type,shot.damage,section_material(source.spec,Pylon0));
                event.case_j=release.case_j;
                if(release.source_j>0.){
                    event.source_energy=release.source_j;
                    event.to_surface=axis*(nose+module_station(shot.type));
                    // Symmetric exercise samples at a planar boundary.
                    // Only the inward hemisphere can act on the floor.
                    event.burst_work_j=event.escaped_j=.5*release.source_j;
                    event.deposited+=event.burst_work_j;
                    event.cloud_kg=burst_fit(shot.type).inventory_kg;
                    auto remnant=store_motion(shot);
                    remnant.pos=(-tip).added_to(surf_pos);
                    remnant.velocity=arrival-event.surface->velocity;
                    const auto& load=store_units[StoreDamage::load];
                    const double r=Avionics::body_radius(shot.type)*load.radius;
                    remnant.remove_mass(event.cloud_kg,{0.,0.,module_station(shot.type)},
                        {r,r,Avionics::envelope(shot.type).z*(load.stop-load.start)});
                    split_store(*this,remnant,shot.owner,-1,shot.type,release.casing,fraction,(1.-fraction)*fixed_dt);
                    history.back().article_serial=shot.serial;
                }
            }
            if(mission.scenario==Scenario::range && miss<96.){
                practice_hit=true;source.task.score+=120;
            }
            resolved=true;
        }
        const double lifetime=shot.test_body?10.:shot.type==Weapon::gun?2.75:seek?52.:46.;
        if(!resolved && shot.age>lifetime) {
            if(seek)record("expired",source,shot.target,-1,shot.age,shot.type,shot.pos);
            resolved=true;
        }
        if(resolved)shot.age=-1;
    }
    std::erase_if(objects,[](const Effector& o){return o.age<0.;});
}
} // namespace aircombat
