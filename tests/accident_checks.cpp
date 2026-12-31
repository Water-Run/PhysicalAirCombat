// SPDX-License-Identifier: GPL-3.0-or-later
// Recorded in-flight failures against the model. Recorded loads, masses and
// the measured missing piece are inputs. Everything after that is solver
// output. A disagreement is printed as such and never tuned away here;
// the process fails only on broken invariants of the comparison itself.
// Sources and unresolved differences: data/validation/accidents.json.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <numbers>
#include <string>
#include "wing_response.hpp"

using namespace aircombat;
using wing_response::check;
namespace {
void verdict(const char* what,double model,double low,double high,const char* unit){
    std::cout<<"  "<<what<<": model "<<model<<' '<<unit<<", record "<<low<<" to "<<high<<' '<<unit
             <<(model>=low && model<=high?"  [within]":"  [OUTSIDE]")<<'\n';
}

// China Airlines 006, 19 February 1985, Boeing 747SP. NTSB AAR-86/03.
struct Upset {double utilisation=0.,strain=0.;bool lost=false;int broken=0;};
Upset upset(double fuel,double scale,int hz){
    // The fleet has no 747SP. Use the 747-400 wing sized for the certified
    // masses of the SP. Empty mass is an estimate, varied through the fuel.
    Airframe sp=airframe("B747-400");
    sp.design_mass_kg=315700.;sp.zero_fuel_kg=192776.;sp.dry_mass=147400.;
    set_physics_hz(hz);
    Structure frame(sp);
    ElasticAirframe flex(sp);
    FlightState f{};
    f.mass_kg=199580.;f.fuel_kg=fuel;
    f.tanks_kg={.225*fuel,.225*fuel,.55*fuel};
    Actuators controls;SystemsState sys;
    Upset out;
    // The report gives the two peaks. The shape between them is assumed.
    const double peaks[]={4.8,5.1};
    for(int i=0;i<hz*16;++i){
        const double t=double(i)/hz,phase=std::fmod(t,8.);
        const double wave=phase<6.?.5-.5*std::cos(2.*std::numbers::pi*phase/6.):0.;
        f.nz=scale*(1.+(peaks[t>=8.]-1.)*wave);
        f.aero_normal_n=f.mass_kg*gravity*f.nz;
        controls.aero.pod_first_kg_m={};
        for(int e=0;e<sp.engine_count;++e){
            const auto& motor=frame.part(engine_part(e));
            if(!motor.detached)controls.aero.pod_first_kg_m[motor.center.x>0.]+=
                motor.mass*(std::abs(motor.center.x)-sp.plan.ribs[0].span);
        }
        flex.step(f,controls);
        frame.update(f,sys,flex.state());
        for(int id:{RootL,RootR}){
            const auto& root=frame.part(id);
            out.utilisation=std::max(out.utilisation,
                flex.state().wing[id-RootL].root_moment_nm/ElasticAirframe::design_moment(sp));
            out.strain=std::max(out.strain,root.residual_strain);
            out.lost|=root.detached;
        }
        if(out.lost)break;
    }
    out.broken=frame.broken_links();
    return out;
}
void flight006(){
    std::cout<<"747SP upset, 4.8 g and 5.1 g at 199580 kg\n";
    for(double fuel:{8000.,22000.,36000.}){
        const auto r=upset(fuel,1.,240);
        std::cout<<"  fuel "<<fuel<<" kg: "<<r.utilisation<<" x limit moment, root plastic strain "
                 <<r.strain<<", broken ties "<<r.broken<<(r.lost?", WING LOST":", wing retained")<<'\n';
        // A few inches over a 28 m panel needs a root strain near 0.001.
        std::cout<<"    record: wing retained, permanent set 2 to 3 in at the tips"
                 <<(r.lost?"  [OUTSIDE: lost]":r.strain>.002?"  [OUTSIDE: retained, set far too large]":"  [within]")<<'\n';
    }
    const auto coarse=upset(22000.,1.,120),fine=upset(22000.,1.,360),mild=upset(22000.,.6,240);
    check(std::abs(coarse.utilisation-fine.utilisation)<.01 && coarse.lost==fine.lost,"rate changed the upset");
    check(mild.strain==0. && !mild.lost,"a 3 g pull at the same mass left permanent damage");
}

// Tu-154M 101, 10 April 2010. Interstate Aviation Committee final report.
struct Roll {double to_ninety=-1.,at_ground=0.,time=0.,height=0.,nz=0.,rate=0.,alpha=0.,speed=0.;};
enum class Crew {neutral,column,opposed};
// Takeoff thrust gains speed during the pull-up. Start slower so that the
// panel is lost near the recorded 270 km/h. Only the entry is adjusted.
constexpr double entry=6.5;
Roll departure(Terrain& terrain,double station,Crew crew,int hz,double tas,bool log=false){
    Mission m;
    m.aircraft="Tu-154";m.weather=Weather::clear;m.assist=false;m.assist_level=0;
    m.pilot_tolerance=0.;m.physics_hz=hz;
    // Empty mass plus this fuel gives the reported 78.6 t. It puts 11.5 t in
    // the wings and 14.1 t in the body, like 11 t of fuel and the cabin load.
    m.fuel=25600./airframe("Tu-154").fuel_capacity_kg;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.gear=true;t.flaps=36./45.;
    // Free air. Ground effect, trees and the later stabiliser loss are absent.
    t.height=400.;t.speed=crew==Crew::neutral?tas:tas-entry;t.sink=crew==Crew::neutral?0.:7.;t.pitch=crew==Crew::neutral?8.5:3.5;t.power=.7;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);const auto& f=a.flight;
    // This type has no player seat and would otherwise be flown by the AI.
    a.control=Control::pilot;
    a.input.touch.throttle=crew==Crew::neutral?t.power:1.;
    Roll out;
    const int side=station<0.;
    // The column was aft before the birch and the aircraft had just begun
    // to climb out of a descent of 7 to 8 m/s when it lost the panel.
    if(crew!=Crew::neutral){
        a.input.touch.pitch=1.;
        for(int k=0;k<hz*5 && f.climb_mps<.5;++k)w.step();
        check(f.climb_mps>=.5,"pull-up did not arrest the descent");
    }
    out.alpha=f.alpha_deg;out.speed=f.tas_mps;
    if(station!=0.)wing_response::prepare(a.structure,side,std::abs(station));
    const double begin=f.altitude_m;
    const double sign=side?-1.:1.;
    double bank=0.,last=f.roll_deg,path=0.;
    for(int k=0;k<hz*8;++k){
        const double time=double(k+1)/hz;
        // The column stays at its aft stop. Right pedal opposes the roll.
        if(crew==Crew::opposed && time>.5){a.input.touch.roll=sign;a.input.touch.yaw=sign;}
        w.step();
        if(k==0)out.nz=f.nz;
        double change=f.roll_deg-last;last=f.roll_deg;
        change-=360.*std::round(change/360.);
        bank+=change;
        path+=std::hypot(f.east_mps,f.north_mps)/hz;
        out.rate=std::max(out.rate,-sign*f.p_rad_s/radians);
        if(log && (k+1)%(hz/4)==0)std::cout<<"    "<<time<<" s, "<<path<<" m, bank "<<bank<<", pitch "<<f.pitch_deg
            <<", height "<<f.altitude_m-begin<<", nz "<<f.nz<<", alpha "<<f.alpha_deg<<", tas "<<f.tas_mps<<", p "<<f.p_rad_s/radians<<'\n';
        if(out.to_ninety<0. && -sign*bank>=90.)out.to_ninety=path;
        if(path>=336.){out.time=time;out.at_ground=-sign*bank;out.height=f.altitude_m-begin;break;}
    }
    return out;
}
void smolensk(Terrain& terrain){
    std::cout<<"Tu-154M left wing loss, 78.6 t, 272 km/h, flaps 36, gear down\n";
    // 6.5 m of panel, read along the span or along the 35 degree sweep.
    for(double station:{12.28,13.45})for(auto crew:{Crew::neutral,Crew::column,Crew::opposed}){
        const auto r=departure(terrain,station,crew,360,75.6);
        std::cout<<"  cut at "<<station<<" m, "<<(crew==Crew::opposed?"column aft, opposite roll and pedal after 0.5 s":crew==Crew::column?"column aft, takeoff thrust":"controls neutral")
                 <<", at the cut "<<r.speed*3.6<<" km/h, alpha "<<r.alpha<<" deg, nz "<<r.nz<<", peak roll rate "<<r.rate<<" deg/s, height change "<<r.height<<" m\n";
        verdict("distance from the cut to 90 deg of bank",r.to_ninety,0.,221.,"m");
        verdict("bank after 336 m",r.at_ground,200.,210.,"deg");
        verdict("time over 336 m",r.time,3.,6.,"s");
    }
    const auto whole=departure(terrain,0.,Crew::column,360,75.6);
    const auto left=departure(terrain,12.28,Crew::column,360,75.6),right=departure(terrain,-12.28,Crew::column,360,75.6);
    const auto coarse=departure(terrain,12.28,Crew::column,120,75.6);
    check(std::abs(whole.at_ground)<5.,"intact aircraft rolled by itself");
    check(left.at_ground>10. && std::abs(left.at_ground-right.at_ground)<3.,"mirrored loss rolled differently");
    check(std::abs(left.at_ground-coarse.at_ground)<6.,"integration rate changed the roll");
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        std::cout<<std::setprecision(4);
        const std::string only=argc>2?argv[2]:"";
        if(only.empty() || only=="747")flight006();
        if(only.empty() || only=="tu154" || only=="trace"){
            Terrain terrain("data/terrain/strait.acd");
            if(only=="trace")departure(terrain,argc>3?std::stod(argv[3]):12.28,argc>4?Crew(std::stoi(argv[4])):Crew::column,360,75.6,true);
            else smolensk(terrain);
        }
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
