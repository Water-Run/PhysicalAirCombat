// SPDX-License-Identifier: GPL-3.0-or-later
// The flight control laws and their pitch trim start and stop with the weight
// switches of the landing gear, at any airspeed. Slow aircraft come in below
// 48 m/s, where a fixed speed once took the trim away in the air.
// On the water no wheel carries load. There the trim must not wind up.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
int failures=0;
void check(bool ok,const std::string& why){if(!ok){++failures;std::cout<<"FAILED "<<why<<'\n';}}

struct Rig {
    Dynamics fdm;
    Systems systems;
    Commands cmd;
    DamageEffects fault{};
    const FlightState& s;
    const SystemsState& bus;
    explicit Rig(const Start& start):fdm("data/fdm",start),systems(start),cmd(Systems::initial(start)),s(fdm.state()),bus(systems.state()){}
    void tick(double ground){fdm.step(systems.update(s,cmd,fault),ground);}
};

void slow_flight(const char* id,double speed){
    Start start;start.aircraft=id;start.altitude_m=300.;start.tas_mps=speed;start.fuel=.35;
    const auto trimmed=Dynamics::trim("data/fdm",start);
    if(!trimmed)throw std::runtime_error(std::string(id)+" has no trim");
    Rig r(*trimmed);
    const double before=r.bus.trim;
    double lost=0.,least=9.;
    for(int i=0;i<8*120;++i){
        r.tick(0.);
        lost=std::max(lost,std::abs(r.bus.trim-before));
        least=std::min(least,r.s.nz);
    }
    std::printf("%-9s %5.1f m/s in the air: trim %.3f, largest change %.3f, least load %.2f g, height %+.1f m\n",
        id,speed,before,lost,least,r.s.altitude_m-start.altitude_m);
    check(std::abs(before)<.02 || lost<.6*std::abs(before),std::string(id)+" lost its trim in the air");
    check(least>.9,std::string(id)+" dropped its nose");
}

// One run along the runway. The stick is held back from half the lift-off
// speed on. A rejected run closes the throttles there.
void ground_run(const char* id,bool rejected,double pull){
    Start start;start.aircraft=id;start.airborne=false;start.fuel=.35;start.altitude_m=start.ground_m=35.;start.tas_mps=0.;
    const auto& spec=airframe(id);
    Rig r(start);
    r.cmd.parking=false;
    const double mass=r.s.mass_kg;
    const double off=std::sqrt(2.*mass*gravity/(1.22*spec.area_m2*1.1));
    // The trim of a short hop fades on the wheels. It must never grow there.
    double least=std::abs(r.bus.trim),wound=0.,top=0.,lift_off=0.,climbing=0.;
    bool cut=false;
    for(int i=0;i<90*120;++i){
        top=std::max(top,r.s.tas_mps);
        if(rejected && r.s.tas_mps>.85*off)cut=true;
        r.cmd.stick.throttle=cut?0.:1.;
        r.cmd.brake=cut?1.:0.;
        r.cmd.stick.pitch=r.s.tas_mps<.5*off || (cut && !rejected)?0.:r.s.wow?pull:std::clamp(.3-.03*r.s.pitch_deg,-.2,.3);
        r.tick(35.);
        const double trim=std::abs(r.bus.trim);
        if(r.s.wow){least=std::min(least,trim);wound=std::max(wound,trim-least);}
        else{
            if(!lift_off)lift_off=r.s.tas_mps;
            least=trim;climbing=std::max(climbing,r.s.agl_m);
        }
        if(climbing>60. || (cut && r.s.tas_mps<2.))break;
    }
    std::printf("%-9s %s: top %5.1f m/s, lift-off %5.1f m/s, trim gained on the wheels %.4f, height %.0f m\n",
        id,rejected?"rejected":"take-off",top,lift_off,wound,climbing);
    check(wound<.005,std::string(id)+" winds up its trim on the wheels");
    check(rejected?r.s.tas_mps<2.:lift_off>0. && climbing>10.,std::string(id)+(rejected?" did not stop":" did not lift off"));
}

void afloat(const char* id,double stick){
    Terrain ground("data/terrain/strait.acd");
    Mission m;m.aircraft=id;m.weather=Weather::clear;m.fuel=.35;m.assist=true;m.physics_hz=120;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.sea=true;t.gear=false;t.speed=4.;t.pitch=2.;t.power=0.;
    t.height=airframe(id).gear_height_m;
    World w("data/fdm",ground,m);
    auto& a=w.at(0);
    double wet=0.,largest=0.;
    for(int i=0;i<60*120;++i){
        a.commands.stick.pitch=stick;a.commands.stick.throttle=0.;
        w.step();
        if(!a.water_contact)continue;
        wet+=1./120.;largest=std::max(largest,std::abs(a.systems.state().trim));
    }
    std::printf("%-9s afloat %4.0f s, stick %.1f: speed %.1f m/s, largest trim %.4f, at the end %.4f\n",
        id,wet,stick,a.flight.tas_mps,largest,a.systems.state().trim);
    check(wet>30.,std::string(id)+" is not on the water");
    check(largest<.005,std::string(id)+" winds up its trim on the water");
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        slow_flight("U-2S",44.);
        slow_flight("U-2S",60.);
        for(const char* id:{"U-2S","C-130H","SH-5","F-20","B737-800"})for(bool rejected:{false,true})ground_run(id,rejected,std::string(id)=="SH-5"?1.:.5);
        for(double stick:{0.,.4})afloat("SH-5",stick);
        std::cout<<failures<<" failed\n";
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
    return failures>0;
}
