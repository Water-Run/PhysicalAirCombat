// SPDX-License-Identifier: GPL-3.0-or-later
// Recorded ditchings, undershoots and overruns against the model, together
// with landings that must leave the aircraft whole. Attitude, speed and sink
// come from the reports. Where and whether the airframe parts is solver
// output. Differences are printed and never tuned away here.
// Sources, assumptions and gaps: data/validation/accidents.json.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <json.hpp>
#include <stdexcept>
#include <string>
#include <vector>

using namespace aircombat;
using json=nlohmann::json;
namespace {
void check(bool ok,const std::string& why){if(!ok)throw std::runtime_error(why);}

struct Entry {
    std::string aircraft;
    bool sea=false,gear=false;
    double speed=0.,sink=0.,pitch=0.,bank=0.,flaps=0.,fuel=.3,power=0.;
    int hz=360;
    double seconds=6.;
};
struct Outcome {
    bool nose=false,tail=false,wing[2]{},engine[2]{},stab[2]{},leg[3]{},shattered=false;
    double integrity=1.,peak_g=0.,peak_pa=0.,speed=0.,sections[3]{},missing[3]{},touch=0.,sink=0.,set=0.;
    double energy=0.,crush=0.,low_pitch=90.;
    std::string order; // what came off, and when after first contact
    // Largest section load while the hull was whole: at the two seams of the
    // model and wherever along the hull it peaked. MN and MN m, sag positive.
    struct Peak {double value=0.,station=0.,at=0.;
        void see(double v,double z,double t){if(std::abs(v)>std::abs(value))*this={v,z,t};}};
    Peak seam_shear[2],seam_bend[2],shear,sag,hog,sway,twist;
    std::array<double,part_count> pushed{};
    double unexplained=0.,recoil=0.;
    int pieces()const{return shattered?9:1+nose+tail;}
};

// Lowest point of the skin, or of the free wheels, below the reference point.
double depth(const Airframe& type,const Entry& e){
    const Frame pose(0.,e.pitch,e.bank);
    double low=0.;
    FlightState frame;
    if(e.gear)frame.leg_fraction.fill(1.);
    const Structure whole(type);
    for(const auto& cell:collision_skin(whole,frame,e.gear?1.:0.))if(!gear_part_id(cell.bounds.part) && cell.rotor<0)
        for(const auto& p:cell.point)low=std::max(low,-pose.world(p).y);
    if(e.gear)for(int i:{0,1,2}){
        const double side=i?(i==1?-1.:1.)*type.main_y_m:0.;
        low=std::max(low,-pose.world({side,-type.gear_height_m,i?type.main_x_m:type.nose_x_m}).y);
    }
    return low;
}

Mission entering(const Entry& e,double sink){
    const auto& type=airframe(e.aircraft);
    Mission m;
    m.aircraft=e.aircraft;m.weather=Weather::clear;m.physics_hz=e.hz;m.fuel=e.fuel;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;
    t.sea=e.sea;t.gear=e.gear;t.flaps=e.flaps;t.power=e.power;
    t.speed=std::hypot(e.speed,sink);t.sink=sink;t.pitch=e.pitch;t.bank=e.bank;
    t.height=depth(type,e)+.03;
    return m;
}
bool touched(const AircraftSlot& a){return a.water_contact || a.wheels || a.last_scrape>=0;}
// Lift and weight do not balance on the way down, so the sink rate at contact is
// not the one set at the start. Start with the difference taken off.
double starting_sink(Terrain& atlas,const Entry& e){
    double set=e.sink;
    for(int trial=0;trial<4;++trial){
        World w("data/fdm",atlas,entering(e,set));
        auto& a=w.at(0);
        a.control=Control::pilot;
        a.input.touch.throttle=e.power;
        double sink=set;
        for(int k=0;k<4*w.hz && !touched(a);++k){sink=-a.flight.climb_mps;w.step();}
        const double excess=sink-e.sink;
        if(std::abs(excess)<.02)break;
        set-=excess;
    }
    return set;
}

Outcome land(Terrain& atlas,const Entry& e){
    const double set=starting_sink(atlas,e);
    World w("data/fdm",atlas,entering(e,set));
    auto& a=w.at(0);
    a.control=Control::pilot;
    a.input.touch.throttle=e.power;
    Outcome out;
    out.set=set;
    const auto& body=a.structure;
    const auto parted=[&](int id){return body.part(id).detached;};
    bool down=false;
    const std::pair<int,const char*> watched[]={{Nose,"nose"},{Tail,"tail"},{RootL,"wing L"},{RootR,"wing R"},
        {engine_part(0),"engine L"},{engine_part(1),"engine R"},{StabL,"stabiliser L"},{StabR,"stabiliser R"},
        {gear_part(0),"nose leg"},{gear_part(1),"leg L"},{gear_part(2),"leg R"}};
    std::array<bool,std::size(watched)> gone{};
    const double mass=a.flight.mass_kg;
    for(int k=0;k<int(e.seconds*w.hz) && a.end!=End::shattered;++k){
        const double sink=-a.flight.climb_mps;
        w.step();
        if(!down && touched(a)){down=true;out.touch=double(k)/w.hz;out.sink=sink;}
        out.peak_g=std::max(out.peak_g,a.structure.pilot().peak_positive);
        const double now=double(k)/w.hz-(down?out.touch:0.);
        if(!parted(Nose) && !parted(Tail)){
            const auto& cuts=body.hull_sections();
            for(size_t i=0;i<cuts.size();++i){
                const auto& c=cuts[i];
                out.shear.see(c.force.y/1.e6,c.station,now);
                (c.moment.x>0.?out.sag:out.hog).see(c.moment.x/1.e6,c.station,now);
                out.sway.see(c.moment.y/1.e6,c.station,now);
                out.twist.see(c.moment.z/1.e6,c.station,now);
            }
            for(int s:{0,1}){
                const auto& c=cuts[(s+1)*cuts.size()/3];
                out.seam_shear[s].see(c.force.y/1.e6,c.station,now);
                out.seam_bend[s].see(c.moment.x/1.e6,c.station,now);
            }
        }
        for(int id=0;id<part_count;++id)out.pushed[id]+=body.contact_impulses()[id].length();
        if(down)out.low_pitch=std::min(out.low_pitch,a.flight.pitch_deg);
        for(size_t i=0;i<gone.size();++i)if(!gone[i] && parted(watched[i].first)){
            gone[i]=true;
            char at[16];std::snprintf(at,sizeof at," %.3f",double(k)/w.hz-out.touch);
            out.order+=(out.order.empty()?"":", ")+std::string(watched[i].second)+at;
        }
    }
    check(down,e.aircraft+" never touched");
    check(std::abs(out.sink-e.sink)<.1,e.aircraft+" met the surface at another sink rate");
    check(std::isfinite(a.flight.mass_kg) && a.flight.mass_kg<=mass*1.001+a.water.flooded+a.water.displaced,"mass appeared");
    out.shattered=a.end==End::shattered;
    out.nose=parted(Nose);out.tail=parted(Tail);
    for(int s:{0,1}){
        out.wing[s]=parted(RootL+s);out.engine[s]=parted(engine_part(s));out.stab[s]=parted(StabL+s);
    }
    for(int i:{0,1,2})out.leg[i]=parted(gear_part(i));
    const auto& audit=body.momentum_audit();
    const double total=audit.exchanged+audit.contact;
    out.unexplained=audit.missing.length()/total;out.recoil=audit.released.length()/total;
    check(out.unexplained<.01,e.aircraft+" has a contact that the hull does not record");
    out.integrity=body.integrity();
    out.peak_pa=a.water.peak_pa;out.crush=a.water.crush_work;
    out.energy=.5*mass*(e.speed*e.speed+e.sink*e.sink);
    out.speed=a.flight.tas_mps;
    int n=0;
    for(int id:{Nose,Keel,Tail}){out.sections[n]=body.section_health(id);out.missing[n++]=body.missing(id);}
    return out;
}

std::string text(const Outcome& r){
    std::string s=r.shattered?"shattered":"sections "+std::to_string(r.pieces());
    if(r.nose)s+=", nose off";
    if(r.tail)s+=", tail off";
    for(int i:{0,1}){
        const std::string side=i?"R":"L";
        if(r.wing[i])s+=", wing "+side+" off";
        if(r.engine[i])s+=", engine "+side+" off";
        if(r.stab[i])s+=", stabiliser "+side+" off";
    }
    const char* legs[]={"nose leg","leg L","leg R"};
    for(int i:{0,1,2})if(r.leg[i])s+=std::string(", ")+legs[i]+" off";
    return s;
}
void print(const std::string& what,const Outcome& r){
    std::cout<<"  "<<what<<": "<<text(r)<<"\n    section health "<<r.sections[0]<<'/'<<r.sections[1]<<'/'<<r.sections[2]
             <<", missing "<<r.missing[0]<<'/'<<r.missing[1]<<'/'<<r.missing[2]
             <<", touch "<<r.touch<<" s at "<<r.sink<<" m/s, set "<<r.set<<", crew peak "<<r.peak_g<<" g, water "<<r.peak_pa/1000.
             <<" kPa, crush "<<r.crush/std::max(1.,r.energy)<<" of entry energy, end speed "<<r.speed<<" m/s, lowest pitch "<<r.low_pitch<<" deg\n";
    if(!r.order.empty())std::cout<<"    seconds after contact: "<<r.order<<'\n';
    const auto peak=[](const char* name,const Outcome::Peak& p,const char* unit){
        std::cout<<name<<' '<<p.value<<unit<<" at z "<<p.station<<" m, "<<p.at<<" s";
    };
    std::cout<<"    hull while whole:";
    peak(" shear",r.shear," MN");peak("; bending",r.sag," MN m");peak(" and",r.hog," MN m");
    peak("; side bending",r.sway," MN m");peak("; torsion",r.twist," MN m");
    std::cout<<"\n    seams:";
    for(int s:{0,1}){peak(s?"; aft shear":" fore shear",r.seam_shear[s]," MN");peak(", bending",r.seam_bend[s]," MN m");}
    std::cout<<"\n    contact impulse, kN s:";
    const char* names[]={"keel","nose","tail","wing L","wing R","outer wing L","outer wing R","engine L","engine R",
                         "stabiliser L","stabiliser R","fin L","fin R","nose leg","leg L","leg R"};
    for(size_t id=0;id<std::size(names);++id)if(r.pushed[id]>=500.)std::cout<<' '<<names[id]<<' '<<r.pushed[id]/1000.<<',';
    std::cout<<" unexplained "<<100.*r.unexplained<<" %, recoil of lost parts "<<100.*r.recoil<<" %\n";
}
Entry entry(const json& c){
    const auto& in=c.at("input");
    Entry e;
    e.aircraft=c.at("model");
    e.sea=in.at("surface")=="water";e.gear=in.at("gear_down");
    e.speed=in.at("speed_mps");e.sink=in.at("sink_mps");e.pitch=in.at("pitch_deg");e.bank=in.value("bank_deg",0.);
    e.flaps=in.at("flap_deg").get<double>()/45.;
    const auto& type=airframe(e.aircraft);
    // The model has no cabin load. Fuel fills the gap as far as it can and
    // the remaining difference is printed with the case.
    e.fuel=std::clamp((in.at("mass_kg").get<double>()-type.dry_mass)/type.fuel_capacity_kg,.02,1.);
    return e;
}
int compare(const std::string& what,bool model,const json& record,const char* key){
    if(!record.contains(key))return 0;
    const bool real=record.at(key);
    if(real==model)return 0;
    std::cout<<"    DIFFERS "<<what<<": model "<<(model?"yes":"no")<<", report "<<(real?"yes":"no")<<'\n';
    return 1;
}
void accidents(Terrain& atlas,const std::string& only,int hz){
    json all;
    std::ifstream("data/validation/accidents.json")>>all;
    int differences=0,cases=0;
    for(const auto& [id,c]:all.at("cases").items()){
        if(!c.at("input").contains("surface") || (!only.empty() && only!=id))continue;
        auto e=entry(c);e.hz=hz;
        const auto& type=airframe(e.aircraft);
        const auto r=land(atlas,e);
        std::cout<<id<<" ("<<e.aircraft<<")\n  report mass "<<c.at("input").at("mass_kg")<<" kg, model "
                 <<type.dry_mass+e.fuel*type.fuel_capacity_kg<<" kg\n";
        print("result",r);
        const auto& rec=c.at("record");
        differences+=compare("break ahead of the wing",r.shattered||r.nose,rec,"parted_ahead_of_wing");
        differences+=compare("break behind the wing",r.shattered||r.tail,rec,"parted_behind_wing");
        differences+=compare("left wing lost",r.shattered||r.wing[0],rec,"left_wing_lost");
        differences+=compare("right wing lost",r.shattered||r.wing[1],rec,"right_wing_lost");
        differences+=compare("left engine lost",r.shattered||r.engine[0],rec,"left_engine_lost");
        differences+=compare("right engine lost",r.shattered||r.engine[1],rec,"right_engine_lost");
        differences+=compare("stabilisers lost",r.shattered||(r.stab[0]&&r.stab[1]),rec,"stabilisers_lost");
        differences+=compare("nose leg lost",r.shattered||r.leg[0],rec,"nose_leg_lost");
        differences+=compare("left main leg lost",r.shattered||r.leg[1],rec,"left_leg_lost");
        differences+=compare("right main leg lost",r.shattered||r.leg[2],rec,"right_leg_lost");
        ++cases;
    }
    std::cout<<cases<<" cases, "<<differences<<" differences from the reports\n";
}
// 14 CFR 25.473 lands at 10 ft/s and 25.723(b) reserves 12 ft/s. Neither may
// part the airframe. The harder drops only show where the model gives way.
void landings(Terrain& atlas,const char* id,bool sea,int hz){
    std::cout<<id<<(sea?", water, gear up, sink rate alone\n":", runway, gear down, sink rate alone\n");
    const std::vector<double> rates=sea?std::vector<double>{1.07,3.8,6.,9.,14.,22.}:std::vector<double>{1.,3.05,3.66,5.,7.,10.,14.};
    for(double sink:rates){
        Entry e;e.aircraft=id;e.sea=sea;e.gear=!sea;e.speed=sea?62.:70.;e.sink=sink;
        e.hz=hz;e.pitch=sea?10.:4.;e.flaps=30./45.;e.seconds=sea?4.:3.;
        const auto r=land(atlas,e);
        print(std::to_string(sink).substr(0,4)+" m/s",r);
        const bool whole=r.pieces()==1 && !r.wing[0] && !r.wing[1] && !r.engine[0] && !r.engine[1] && !r.stab[0] && !r.stab[1]
            && !r.leg[0] && !r.leg[1] && !r.leg[2] && std::max({r.missing[0],r.missing[1],r.missing[2]})<.02;
        // The A320 was certified to ditch at 3.5 ft/s without opening the hull.
        if(sea && sink<1.1 && !whole)std::cout<<"    DIFFERS a certified ditching sink rate opened the hull\n";
        if(!sea && sink<3.7)check(whole,std::string(id)+" broke at a certified landing sink rate");
    }
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        std::cout<<std::setprecision(3);
        Terrain atlas("data/terrain/strait.acd");
        const std::string only=argc>2?argv[2]:"";
        // Each group is its own process in the test list, so they run together.
        const std::string type=argc>3?argv[3]:"B737-800";
        const int hz=argc>4?std::stoi(argv[4]):360;
        if(only=="runway" || only=="water")landings(atlas,type.c_str(),only=="water",hz);
        else accidents(atlas,only,argc>3?std::stoi(type):hz);
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
