// SPDX-License-Identifier: GPL-3.0-or-later
// Quasi-static ramp on a constrained airframe. Output is model behaviour,
// never an operating limit or a manufacturer stress report.
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;

namespace {
struct Result {
    double first_set=0.,failure=0.,at_limit=0.,fracture_moment=0.;
};
Result ramp(const Airframe& spec,double fuel,int direction,int hz,bool trace=false){
    set_physics_hz(hz);
    Structure frame(spec);
    ElasticAirframe flex(spec);
    FlightState state{};
    state.mass_kg=spec.dry_mass+fuel*spec.fuel_capacity_kg;
    state.fuel_kg=state.mass_kg-spec.dry_mass;
    SystemsState sys;
    Actuators controls;
    Result out;
    const auto material=section_material(spec,RootL);
    const auto& root=frame.part(RootL);
    const int steps=hz*3;
    for(int i=0;i<=steps;++i){
        // Static fixture holds attitude and load arms even past first
        // yield. This avoids the free-flying unloading feedback.
        const double fraction=2.5*i/steps;
        state.nz=spec.limit_g*fraction*direction;
        state.aero_normal_n=state.mass_kg*gravity*state.nz;
        flex.step(state,controls);
        const auto& wing=flex.state().wing[0];
        frame.update(state,sys,flex.state());
        if(!std::isfinite(wing.bend_m+root.stress))throw std::runtime_error("invalid bench result");
        if(!out.first_set && root.residual_strain>1.e-6)out.first_set=fraction;
        if(trace)std::cout<<spec.id<<','<<hz<<','<<state.mass_kg<<','<<state.nz<<','<<wing.load_n<<','
            <<wing.root_moment_nm<<','<<wing.bend_m<<','<<material.young<<','<<material.yield<<','
            <<root.stress<<','<<root.residual_strain<<','<<frame.broken_links()<<','<<root.detached<<'\n';
        if(fraction<=1.+1.e-7)out.at_limit=wing.bend_m;
        if(root.detached){
            out.failure=fraction;
            out.fracture_moment=std::abs(wing.root_moment_nm);
            break;
        }
    }
    if(!trace)std::cout<<spec.id<<" fuel "<<fuel<<" rate "<<hz<<" sign "<<direction
        <<" set "<<out.first_set<<" break "<<out.failure<<" M "<<out.fracture_moment
        <<" bend "<<out.at_limit<<'\n';
    return out;
}
void require(bool value,const char* what){if(!value)throw std::runtime_error(what);}
void differential(const Airframe& spec){
    auto full=ramp(spec,.75,1,120);
    auto light=ramp(spec,.25,1,120);
    auto inverse=ramp(spec,.75,-1,120);
    auto fine=ramp(spec,.75,1,360);
    require(full.first_set>1. && full.failure>full.first_set,"elastic / plastic / fracture order");
    require(full.at_limit>0. && inverse.at_limit<0.,"opposite loading did not reverse deflection");
    require(light.failure>full.failure,"fixed load factor silently strengthened gross structure");
    require(std::abs(full.fracture_moment-light.fracture_moment)<.035*full.fracture_moment,
            "reference section changed with fuel");
    require(std::abs(fine.failure-full.failure)<.025,"root failed at a different moment across rates");
    // Loading the same station mass farther out must change the bending
    // moment by mass times acceleration times the change in arm.
    FlightState s{};s.nz=3.;s.aero_normal_n=gravity*(spec.dry_mass+100.)*s.nz;
    ElasticAirframe model(spec);Actuators cmd;cmd.left_store_kg=100.;
    cmd.mounts_kg[0]=100.;model.step(s,cmd);
    auto near=model.state().wing[0].root_moment_nm;
    cmd.mounts_kg[0]=0.;cmd.mounts_kg[2]=100.;model.step(s,cmd);
    auto far=model.state().wing[0].root_moment_nm;
    auto expected=s.nz*gravity*100.*(std::abs(spec.stations[2].x)-std::abs(spec.stations[0].x));
    require(std::abs(near-far-expected)<1.e-6,"station arm balance");
}
}
int main(int count,char** args){
    try{
        if(count>1){
            std::cout<<"model,hz,mass_kg,nz,load_N,root_Nm,bend_m,young_Pa,yield_Pa,utilization,plastic_strain,breaks,detached\n";
            for(int i=1;i<count;++i)for(double fuel:{.25,.75,1.})for(int sign:{1,-1})
                ramp(airframe(args[i]),fuel,sign,360,true);
        }else{
            for(auto id:{"F-20","MiG-29A","J-7G"})differential(airframe(id));
        }
    }catch(const std::exception& err){std::cerr<<err.what()<<'\n';return 1;}
}
