// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void test(bool yes,const char* msg) {
    if(!yes)throw std::runtime_error(msg);
}
FlightState cruise(){
    FlightState s;
    s.tas_mps=150;s.altitude_m=1200;s.mass_kg=7000;s.nz=1;s.fuel_kg=1200;
    return s;
}
void exercise(const char* id) {
    const auto& spec=airframe(id);
    FlightState state=cruise();
    SystemsState sys;
    ElasticState flex;
    Structure s(spec);
    std::cout<<id<<": "<<s.node_count()<<" nodes, "<<s.link_count()<<" links\n";
    for(int k=0;k<1800;k++)s.update(state,sys,flex);
    test(!s.lost() && s.effects().aero.lift==1 && s.broken_links()==0,"spurious damage");
    const auto& panel=s.part(WingL);
    const Vec impact=panel.center+panel.half;
    s.hit(WingL,{impact,{0,1,.26},.91});
    for(int k=0;k<164;k++)s.update(state,sys,flex);
    double permanent=0;
    for(auto d:panel.delta) {
        test(d.finite(),"non-finite skin");permanent=std::max(permanent,d.length());
    }
    std::cout<<"residual deflection="<<permanent<<" broken="<<s.broken_links()<<'\n';
    test(permanent>.002 && permanent<1 && panel.bent && !panel.detached,"plastic response");
    test(s.effects().aero.roll<1 && s.effects().aero.roll_bias<0,"asymmetric aero coupling");
    s.hit(RootL,{s.part(RootL).center,{.5,-.3,.1},2.});
    test(!s.part(RootL).detached,"exercise bypassed solver");
    for(int k=0;k<32;k++)s.update(state,sys,flex);
    test(s.part(RootL).detached && panel.detached && !s.part(RootR).detached,"hierarchical failure");
    test(s.take_detached().size()==2 && s.take_detached().empty(),"single separation notification");
    test(s.effects().leak_kg_s[0]>1 && s.effects().hydro_health[0]<.1,"hydraulics and fuel");
    // Apply a couple without changing measured normal acceleration. A
    // normal operating cycle and an extreme off-axis impulse must diverge.
    Structure spar(spec);
    ElasticState bend{};
    const double rated=(spec.dry_mass+.75*spec.fuel_capacity_kg)*9.80665*spec.limit_g*spec.span_m*.074;
    bend.wing[0].root_moment_nm=rated;
    for(int i=0;i<48;i++)spar.update(state,sys,bend);
    test(spar.broken_links()==0,"rated bending broke undamaged structure");
    bend.wing[0].root_moment_nm=1.95*rated;
    for(int i=0;i<22;i++)spar.update(state,sys,bend);
    test(spar.part(RootL).detached && !spar.part(RootR).detached,"overloaded cap retained a wing");
    Structure hot(spec);
    sys.controls.engines[0].cutoff=false;
    state.engines[0].running=true;
    state.engines[0].egt_c=550.;
    sys.feed[0]=1.;
    hot.hit(MotorL,{hot.part(MotorL).center,{.22,.2,-.66},.62,true});
    for(int k=0;k<180;k++)hot.update(state,sys,flex);
    std::cout<<"hot compartment "<<hot.part(MotorL).fire<<" drive "<<hot.effects().engine_health[0]<<'\n';
    test(hot.effects().engine_health[0]<.62 && hot.part(MotorL).fire>.45,"fire");
    test(hot.effects().engine_health[1]==1,"cross shaft contamination");
    hot.suppress(0);test(hot.part(MotorL).fire==0,"extinguishing");
    Structure miss(spec);
    miss.nearby({100.,-.5,.7},.74);
    test(miss.effects().aero.lift==1.,"distant effect");
    miss.nearby(miss.part(WingL).center+Vec{-.65,.86,-.4},.85);
    for(int k=0;k<32;k++)miss.update(state,sys,flex);
    test(miss.part(WingL).integrity()<miss.part(WingR).integrity(),"nearby exposure");
    test(!miss.lost(),"near miss total loss");
    Structure wear(spec);
    state.nz=spec.limit_g*1.47;
    for(int k=0;k<4*120;++k)wear.update(state,sys,flex);
    test(wear.pilot().incapacitated && wear.pilot().blackout>.9,"G exposure");
    test(wear.effects().hydro_health[0]<.65 && wear.effects().engine_health[0]<.94,
         "systems overload");
    state.nz=1;
    for(int k=0;k<8*120;++k)wear.update(state,sys,flex);
    test(!wear.pilot().incapacitated && wear.pilot().blackout<.09,"vision recovery");
    test(wear.effects().hydro_health[0]<.65,"permanent system damage");
    Structure neg(spec);
    state.nz=-3;
    for(int k=0;k<7*120;++k)neg.update(state,sys,flex);
    test(neg.pilot().redout>.28 && neg.effects().engine_health[0]>.95,"negative g must not destroy the engine on a timer");
    Structure gearFault(spec);
    gearFault.hit(NoseGear,{gearFault.part(NoseGear).center,{0,1,0},1.91});
    for(int k=0;k<32;k++)gearFault.update(cruise(),sys,flex);
    test(gearFault.effects().gear_fault && gearFault.effects().aero.roll==1.,"gear isolated");
}
}
int main() {
    try {for(auto id:{"F-20","MiG-29A","F-5E"})exercise(id);}
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
