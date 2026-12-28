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
    test(permanent>.001 && permanent<1 && panel.bent && !panel.detached,"plastic response");
    test(s.effects().aero.roll<1 && s.effects().aero.roll_bias<0,"asymmetric aero coupling");
    s.hit(RootL,{s.part(RootL).center,{.5,-.3,.1},2.});
    test(!s.part(RootL).detached,"exercise bypassed solver");
    for(int k=0;k<32;k++)s.update(state,sys,flex);
    test(s.section_health(RootL)<.99 && !s.part(RootR).detached,"local root damage");
    // A hole halfway along a thick root need not break the fuselage ties.
    // Exercise loss of all remaining supports with a measured root couple.
    ElasticState rupture{};
    rupture.wing[0].root_moment_nm=2.*(spec.dry_mass+.75*spec.fuel_capacity_kg)*
        gravity*spec.limit_g*spec.span_m*.074;
    for(int k=0;k<32;k++)s.update(state,sys,rupture);
    test(s.part(RootL).detached && panel.detached && !s.part(RootR).detached,"hierarchical failure");
    test(s.take_detached().size()==2 && s.take_detached().empty(),"single separation notification");
    test(s.effects().fuel_path[0]==0. && s.effects().leak_kg_s[0]==0. &&
         s.effects().hydro_health[0]<.1,"detached tank pumping or bleeding from parent");
    // Apply a couple without changing measured normal acceleration. A
    // normal operating cycle and an extreme off-axis impulse must diverge.
    Structure spar(spec);
    ElasticState bend{};
    const double rated=ElasticAirframe::design_moment(spec);
    bend.wing[0].root_moment_nm=rated;
    for(int i=0;i<48;i++)spar.update(state,sys,bend);
    test(spar.broken_links()==0,"rated bending broke undamaged structure");
    bend.wing[0].root_moment_nm=1.95*rated;
    for(int i=0;i<22;i++)spar.update(state,sys,bend);
    test(spar.part(RootL).detached && !spar.part(RootR).detached,"overloaded cap retained a wing");
    Structure station_case(spec);
    station_case.station(0,110.);
    const auto intact=station_case.integrity();
    station_case.station(0,0.);
    test(std::abs(station_case.integrity()-intact)<1.e-10,"release counted as structural loss");
    auto lateral=cruise();
    lateral.p_rad_s=4.;
    Structure roll(spec),reverse(spec),level(spec);
    roll.update(lateral,sys,flex);
    lateral.p_rad_s=-4.;
    reverse.update(lateral,sys,flex);
    level.update(state,sys,flex);
    const auto left=roll.part(WingL).applied_load;
    const auto right=roll.part(WingR).applied_load;
    test(left.x<0. && right.x>0. && std::abs(left.x+right.x)<1.e-5,"roll tension symmetry");
    test(std::abs(left.x-reverse.part(WingL).applied_load.x)<1.e-5 &&
         std::abs(level.part(WingL).applied_load.x)<1.e-5,"centrifugal term at fixed nz");
    lateral.p_rad_s=0.;lateral.angular_accel={0.,0.,7.};
    Structure accelerated(spec);
    accelerated.update(lateral,sys,flex);
    test(accelerated.part(WingL).applied_load.y>0. && accelerated.part(WingR).applied_load.y<0.,
         "angular acceleration did not oppose wing motion");
    Structure hot(spec);
    sys.controls.engines[0].cutoff=false;
    state.engines[0].running=true;
    state.engines[0].egt_c=550.;
    sys.feed[0]=1.;
    hot.hit(MotorL,{hot.part(MotorL).center,{.22,.2,-.66},.62,true});
    state.tanks_kg={270.,270.,660.};
    const double fuel_before=state.fuel_kg;
    for(int k=0;k<180;k++){
        // A bare Structure has no pump or mass integrator. Deliver the
        // requested line flow just as Systems and Dynamics do in flight.
        sys.controls.leak_kg_s=hot.effects().leak_kg_s;
        for(int i=0;i<3;++i){
            const double m=std::min(state.tanks_kg[i],fixed_dt*sys.controls.leak_kg_s[i]);
            state.tanks_kg[i]-=m;
            state.fuel_kg-=m;
        }
        hot.update(state,sys,flex);
    }
    const auto& gas=hot.part(MotorL);
    test(gas.burned_kg>0. && gas.burned_kg+gas.vented_kg+gas.mist_kg<=fuel_before-state.fuel_kg+.0001,
         "engine fire exceeded supplied mass");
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
    ElasticState proof{};
    proof.wing[0].root_moment_nm=1.65*ElasticAirframe::design_moment(spec);
    for(int k=0;k<4*120;++k)wear.update(state,sys,proof);
    test(wear.effects().hydro_health[1]>.95,"unloaded hydraulic circuit failed with the loaded one");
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

    // Verify mirrored aerodynamic coupling from identical left/right damage.
    Structure dmgL(spec),dmgR(spec);
    Actuators actL{},actR{};
    dmgL.hit(WingL,{dmgL.part(WingL).center,{0.,1.,0.},.95});
    dmgR.hit(WingR,{dmgR.part(WingR).center,{0.,1.,0.},.95});
    for(int k=0;k<20;++k){dmgL.update(state,sys,flex);dmgR.update(state,sys,flex);}
    dmgL.aerodynamics(state,sys,flex,actL,{},0.);
    dmgR.aerodynamics(state,sys,flex,actR,{},0.);
    test(actL.aero.roll_bias<0. && actR.aero.roll_bias>0.,"damaged aero roll sign");
    test(std::abs(actL.aero.roll_bias+actR.aero.roll_bias)<.02,"damaged aero mirror mismatch");
    test(std::abs(actL.aero.yaw_bias+actR.aero.yaw_bias)<.02,"damaged yaw mirror mismatch");

    // Verify isolated/damaged non-wing nodes do not explode strain or skin field.
    Structure noseHit(spec);
    const Vec noseAt=noseHit.part(Nose).center;
    noseHit.crush(Nose,noseAt,{0.,15000.,-9000.},.65,noseHit.part(Nose).mass*900.);
    for(int k=0;k<48;++k)noseHit.update(state,sys,flex);
    std::vector<float> tex(Structure::surface_width*Structure::surface_height*4);
    noseHit.field(tex.data(),state);
    for(int id:{Nose,Tail,MotorL,StabL}){
        const auto& member=noseHit.part(id);
        if(!member.active || member.detached)continue;
        test(std::isfinite(noseHit.max_strain(id)) && noseHit.max_strain(id)<1.5,"tetrahedral volume exploded");
        const auto shifted=noseHit.material_point(id,member.center)-member.center;
        test(shifted.finite() && shifted.length()<std::max(1.,member.half.length()),"material drift exceeded bounds");
        for(int j=0;j<24;++j){
            const float* disp=tex.data()+(id*Structure::surface_width+3+j)*4;
            const float* cont=tex.data()+(id*Structure::surface_width+28+j)*4;
            if(cont[3]<=0.f)test(disp[0]==0.f && disp[1]==0.f && disp[2]==0.f,"disconnected node leaked into skin field");
        }
    }

    // Verify bending rupture inboard of a pylon severs the unsupported rack (U250).
    Structure rackCut(spec);
    rackCut.station(2,120.);
    const auto& rack=rackCut.part(Pylon2);
    if(rack.active){
        const int carrier=rack.parent;
        const auto& bay=rackCut.part(carrier);
        const Vec cutPt=Vec{bay.center.x*.5+rack.center.x*.5,bay.center.y,bay.center.z};
        rackCut.crush(carrier,cutPt,{0.,8000.,0.},.95,bay.mass*2800.);
        for(int k=0;k<12;++k)rackCut.update(state,sys,flex);
        if(bay.detached || rackCut.wing_state(0).area_loss[2]>.5)
            test(rack.detached,"unsupported pylon survived severed wing section");
    }

    // High-G overload calibration (U265): design strength must not grow with fuel load.
    // 1.0x rated stays intact; 1.08x tolerates a brief spike; 1.6x ultimate load ruptures rapidly regardless of mass.
    FlightState heavy=state;heavy.mass_kg=spec.dry_mass+spec.fuel_capacity_kg;
    Structure capFresh(spec),capHeavy(spec),capSpike(spec);
    ElasticState spike{};
    const double nominal=ElasticAirframe::design_moment(spec);
    spike.wing[0].root_moment_nm=spike.wing[1].root_moment_nm=1.08*nominal;
    for(int k=0;k<6;++k)capSpike.update(state,sys,spike);
    test(!capSpike.part(RootL).detached,"brief 1.08x transient sheared intact wing root");
    spike.wing[0].root_moment_nm=spike.wing[1].root_moment_nm=1.6*nominal;
    for(int k=0;k<12;++k){capFresh.update(state,sys,spike);capHeavy.update(heavy,sys,spike);}
    test(capFresh.part(RootL).detached && capHeavy.part(RootL).detached,
         "ultimate 1.6x wing root moment did not separate consistently across masses");
}
}
int main() {
    try {for(auto id:{"F-20","MiG-29A","F-5E"})exercise(id);}
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
