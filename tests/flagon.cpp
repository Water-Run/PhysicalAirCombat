// SPDX-License-Identifier: GPL-3.0-or-later
// Controlled Su-15TM model tests. All values are simulation observables.
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <numbers>
#include <stdexcept>

namespace {
using namespace aircombat;
constexpr auto key="Su-15TM";
void check(bool test,const char* context){
    if(!test)throw std::runtime_error(context);
}
FlightState fixture(){
    FlightState f;
    f.static_air_c=15.;
    f.static_pressure_pa=101325.;
    f.tas_mps=81.;
    f.qbar_pa=.5*1.225*f.tas_mps*f.tas_mps;
    f.alpha_deg=8.;
    f.mach=f.tas_mps/340.;
    f.mass_kg=14631.5;
    for(auto& e:f.engines){
        e.running=true;
        e.n2=98.;
        e.n1=96.;
        e.thrust_n=37500.;
    }
    return f;
}
struct Flow {
    Inlet inlet;
    double loss;
};
Flow run_duct(const FlightState& f,int side,double pressure,double flap,double health=1.){
    Inlet duct;
    EngineCommand drive;
    Powerplant plant;
    for(int i=0;i<2*physics_hz;i++){
        drive.cutoff=false;
        drive.power=.84;
        duct.side_ramp(f,side,pressure,health,plant,drive);
        duct.powered_flap(f,airframe(key).units[side].core,side,pressure,health,flap,drive);
    }
    return {duct,drive.bleed_fraction};
}
void profile(){
    const auto& plane=airframe(key);
    check(plane.player && plane.engine_count==2 && !plane.twin_fin,"aircraft identity");
    check(plane.leg_count==3 && plane.service_hours==2300.,"gear or fatigue card");
    check(plane.dry_mass==10874. && plane.fuel_capacity_kg==5010.,"dry or fuel mass");
    check(plane.pressure_volume_m3>1. && plane.pressure_volume_m3<3.,"cockpit pressurisation");
    Structure frame(plane);
    double kg=0.;
    for(int i=0;i<part_count;i++)if(frame.part(i).active)kg+=frame.part(i).mass;
    check(std::abs(kg-plane.dry_mass)<.001,"dry material allocation");
    for(int i=0;i<2;i++){
        const auto& fit=plane.units[i];
        check(fit.id=="R13-300" && fit.augmented,"R-13-300 drive");
        check(std::abs(fit.casing[1]-fit.casing[0]-4.6)<.0001,"case length");
        check(std::abs(frame.part(engine_part(i)).mass-1134.6)<.001,"engine mass lost to a generic share");
        check(frame.part(engine_part(i)).parent==Keel && frame.part(engine_part(i)).internal_engine,
              "buried drive support");
        check(frame.part(gear_part(i+1)).parent==RootL+i,"wing trunnion support");
    }
    const auto* nose=gear_leg(key,0);
    const auto* rear=gear_leg(key,1);
    check(nose && rear && nose->transverse_count==2 && rear->transverse_count==1,"twin front assembly");
    // Footprint of the parked aircraft. The nose strut has less travel.
    const double rise=(rear->axle.y-rear->radius-rear->raised)-(nose->axle.y-nose->radius-nose->raised);
    const double span=rear->axle.z-nose->axle.z;
    const double slope=rise/span;
    const double datum=nose->radius-nose->axle.y+nose->raised+nose->axle.z*slope;
    check(rise>.32 && rise<.36 && std::abs(datum-plane.gear_height_m)<.0001,"ground footprint");
    const auto folded=gear_pose(plane,1,0.).point(rear->axle);
    check(std::abs(folded.x)<std::abs(rear->axle.x)-1.2 && folded.y>-.24,"main wheel stowage");
    check(gear_pose(plane,0,0.).point(nose->axle).z<nose->axle.z-1.4,"nose leg retracts forward");
    std::cout<<"Dry "<<kg<<" kg, front axle rise "<<rise<<" m over "<<span
             <<" m, unloaded stance "<<std::atan(slope)*180./std::numbers::pi<<" deg\n";
}

double bleed(int hz){
    set_physics_hz(hz);
    auto f=fixture();
    const auto closed=run_duct(f,0,1.,0.);
    const auto open=run_duct(f,0,1.,1.);
    const auto stuck=run_duct(f,0,0.,1.);
    const auto absent=run_duct(f,0,1.,1.,0.);
    check(closed.inlet.bleed_kg_s==0. && stuck.inlet.bleed_kg_s==0. &&
          absent.inlet.bleed_kg_s==0.,"bleed line supplied without valve, pressure or attached engine");
    check(open.inlet.valve>.999 && open.inlet.bleed_kg_s>1. && open.inlet.bleed_kg_s<3. &&
          open.loss>0. && open.loss<=.0461,"compressor flow budget");
    const double recovered=.5*open.inlet.jet_speed_mps*open.inlet.jet_speed_mps;
    const double t=273.15+f.static_air_c;
    const double ratio=1.+open.inlet.bleed_pa/f.static_pressure_pa;
    const double input=1004.675*t*(std::pow(ratio,2./7.)-1.)/.814;
    check(recovered>0. && recovered<input,"nozzle exceeds available enthalpy");
    auto idle=f;
    idle.engines[0].n2=61.;
    const auto low=run_duct(idle,0,1.,1.);
    check(low.inlet.bleed_kg_s<open.inlet.bleed_kg_s,"flow ignored core speed");
    auto wet=f;
    wet.engines[0].afterburner=true;
    const auto interlocked=run_duct(wet,0,1.,1.);
    check(interlocked.loss==0. && interlocked.inlet.bleed_kg_s==0.,"dry power interlock");
    auto thin=f;
    thin.static_pressure_pa*=.5;
    const auto reduced=run_duct(thin,0,1.,1.);
    // The door spring does not thin out with the air, so the recovery moves a little.
    const double share=(reduced.inlet.bleed_kg_s/reduced.inlet.recovery)/(open.inlet.bleed_kg_s/open.inlet.recovery);
    check(std::abs(share-.5)<.01 && std::abs(reduced.inlet.recovery-open.inlet.recovery)<.01,
          "flow not proportional to total pressure at fixed temperature and pressure ratio");
    auto supersonic=f;
    supersonic.tas_mps=556.;supersonic.mach=1.74;supersonic.qbar_pa=43200.;
    const auto scheduled=run_duct(supersonic,0,1.,0.);
    const auto jammed=run_duct(supersonic,0,0.,0.);
    check(scheduled.inlet.ramp>.6 && jammed.inlet.ramp==0. && jammed.inlet.delivery<scheduled.inlet.delivery,
          "powered ramp lost pressure dependence");
    supersonic.beta_deg=14.;
    const auto left=run_duct(supersonic,0,1.,0.),right=run_duct(supersonic,1,1.,0.);
    supersonic.beta_deg=-14.;
    check(left.inlet.delivery<right.inlet.delivery &&
          std::abs(left.inlet.delivery-run_duct(supersonic,1,1.,0.).inlet.delivery)<1.e-7,"side-flow symmetry");
    auto slow=f;
    slow.qbar_pa=0.;slow.tas_mps=0.;slow.mach=0.;
    const auto taxied=run_duct(slow,0,1.,0.);
    auto quick=f;
    quick.tas_mps=205.;quick.mach=.6;quick.qbar_pa=.7*quick.static_pressure_pa*.36;
    const auto shut=run_duct(quick,0,1.,0.);
    check(taxied.inlet.angle[0]>.15 && closed.inlet.angle[0]<taxied.inlet.angle[0] && shut.inlet.angle[0]==0.,"passive blow-in door");
    std::cout<<hz<<" Hz dry flow "<<open.inlet.bleed_kg_s<<" kg/s, jet speed "<<open.inlet.jet_speed_mps
             <<" m/s, thrust fraction "<<open.loss<<", jet/work "<<recovered/input
             <<", low speed door "<<taxied.inlet.angle[0]<<", ramp "<<scheduled.inlet.ramp<<'\n';
    return open.inlet.bleed_kg_s;
}
void wing(){
    const auto& plane=airframe(key);
    auto f=fixture();
    const auto initial=run_duct(f,0,1.,1.);
    struct Observation {double lift,port,starboard,roll,pitch,flap,torque;};
    auto measure=[&](bool left,bool right){
        Structure model(plane);
        SystemsState sys;
        sys.hydraulic={1.,1.};
        if(left)sys.intake[0]=initial.inlet;
        if(right)sys.intake[1]=initial.inlet;
        Actuators a;
        for(int i=0;i<6*physics_hz;++i){
            a={};a.flaps=1.;
            model.aerodynamics(f,sys,{},a,{},0.);
        }
        return Observation{a.aero.lift_delta,model.wing_state(0).normal,model.wing_state(1).normal,
                           a.aero.roll_delta,a.aero.pitch_bias,a.flaps,a.aero.twist_torque_nm[0]};
    };
    const auto dry=measure(false,false),port=measure(true,false),starboard=measure(false,true),both=measure(true,true);
    check(dry.flap>.6 && std::abs(dry.flap-both.flap)<1.e-7,"held flap setting varied between trials");
    check(port.port>dry.port && std::abs(port.starboard-dry.starboard)<.01 &&
          starboard.starboard>dry.starboard && std::abs(starboard.port-dry.port)<.01,"wrong wing supplied");
    check(port.roll*starboard.roll<0. && std::abs(port.roll+starboard.roll)<1.e-7 &&
          std::abs(both.roll)<1.e-6,"blowing roll moment");
    check(both.lift>port.lift && port.lift>dry.lift && both.pitch<dry.pitch && both.torque<dry.torque,
          "blowing did not act on a trailing surface");
    std::cout<<"81 m/s at alpha 8 deg, port normal "<<dry.port<<" -> "<<port.port<<" N, opposite "
             <<dry.starboard<<" -> "<<port.starboard<<" N, symmetric dCL "<<(both.lift-dry.lift)
             <<", roll pair "<<port.roll<<" / "<<starboard.roll<<", flap "<<dry.flap<<'\n';
}
void power(){
    set_physics_hz(480);
    Start start;
    start.aircraft=key;start.starting_power=1.;start.tas_mps=.1;start.altitude_m=5.;start.pitch_deg=0.;
    Dynamics baseline("data/fdm",start),bled("data/fdm",start);
    const auto clean=baseline.state();
    check(clean.engines[0].thrust_n>39100. && clean.engines[0].thrust_n<41000.,"military power fit");
    const auto source=run_duct(clean,0,1.,1.);
    Actuators dry;
    for(auto& engine:dry.engines){engine.cutoff=false;engine.power=1.;}
    Actuators tapped=dry;tapped.engines[0].bleed_fraction=source.loss;
    const auto& free=baseline.step(dry,0.);
    const auto& diverted=bled.step(tapped,0.);
    const double delta=1.-diverted.engines[0].thrust_n/free.engines[0].thrust_n;
    std::cout<<"Static pair "<<free.engines[0].thrust_n<<" -> "<<diverted.engines[0].thrust_n
             <<" N, actual loss "<<delta<<", requested "<<source.loss<<"\n";
    check(delta>0. && std::abs(delta-source.loss)<.0005 &&
          std::abs(free.engines[1].thrust_n-diverted.engines[1].thrust_n)<.05,
          "compressor debit not local to the supplying engine");
}
struct Tip {double height,load;};
Tip airborne(Terrain& terrain,int hz,double speed){
    Mission m;
    m.aircraft=key;m.weather=Weather::clear;m.loadout=3;m.fuel=.75;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;m.physics_hz=hz;
    m.test.kind=TestConditions::Kind::flight;
    m.test.height=1250.;m.test.speed=speed;m.test.pitch=1.;m.test.sink=0.;
    World world("data/fdm",terrain,m);
    const auto& a=world.at(0);
    double worst=0.;
    for(int k=0;k<4*hz/5;++k){
        world.step();
        for(int leg=0;leg<a.spec.leg_count;++leg)
            check(a.leg_travel[leg]==0. && a.flight.leg_fraction[leg]==0. &&
                  !a.flight.wheels[leg].down,"stowed strut emerged in flight");
        const auto& plan=a.spec.plan;
        const double span=plan.ribs[plan.count-1].span-plan.ribs[0].span;
        for(int side=0;side<2;++side){
            const auto& edge=a.structure.wing_state(side).edge.back();
            const auto y=std::lerp(edge.front.y,edge.rear.y,.383);
            worst=std::max(worst,std::abs(y)/span);
        }
        check(a.alive() && !a.structure.broken_links(),"uncommanded airframe failure");
    }
    const auto& mode=a.elastic.state().wing[1];
    // Slender-beam small-deflection consistency check, not a model of
    // the maximum possible travel or a clamp in the flight solver.
    check(worst<.10,"large rotation in moderate flight");
    std::cout<<hz<<" Hz "<<speed<<" m/s, t=0.8 s, q="<<a.flight.qbar_pa<<" Pa, nz="<<a.flight.nz
             <<", moment "<<mode.root_moment_nm<<" N m, tip "<<mode.bend_m<<" m\n";
    return {mode.bend_m,mode.root_moment_nm};
}
struct Static {double load,travel,pitch;};
Static park(Terrain& terrain,int frequency,double fraction){
    Mission mission;
    mission.aircraft=key;mission.physics_hz=frequency;mission.fuel=fraction;
    mission.scenario=Scenario::cold;mission.weather=Weather::clear;mission.seed=1516;mission.loadout=3;
    mission.test.kind=TestConditions::Kind::flight;
    mission.test.cold=true;mission.test.gear=true;
    mission.test.speed=mission.test.sink=mission.test.height=mission.test.pitch=0.;
    mission.test.bank=mission.test.power=0.;
    World world("data/fdm",terrain,mission);
    auto& plane=world.at(0);
    const double pitch=plane.flight.pitch_deg;
    check(plane.crew_count==1 && plane.escape.fitted && plane.modes.has_value(),"single pilot and seat");
    check(plane.avionics.gun_rounds==0,"unexpected fixed armament");
    world.advance(5*frequency);
    const auto& f=plane.flight;
    double sum=0.;
    Vec couple{};
    for(int i=0;i<3;i++){
        const auto& wheel=f.wheels[i];
        check(wheel.down && wheel.count==(i?1:2) && wheel.compression_m>0.,"unloaded tyre");
        double reaction=0.;
        for(int j=0;j<wheel.count;j++){
            const auto& tire=wheel.tyres[j];
            check(tire.load_n>0.,"missing tyre force");
            couple+=(tire.point-f.mass_center).cross(tire.force);
            reaction+=tire.load_n;
        }
        check(std::abs(reaction-wheel.load_n)<.001,"wheel contribution counted twice");
        sum+=reaction;
    }
    const double residual=sum/(f.mass_kg*gravity)-1.;
    const double arm=std::hypot(couple.x,couple.z)/sum;
    std::cout<<frequency<<" Hz parked fuel "<<fraction<<", pitch "<<pitch<<" -> "<<f.pitch_deg
             <<" deg, compression "<<f.wheels[1].compression_m<<", load "<<sum
             <<" N, residual "<<residual<<", moment arm "<<arm<<" m\n";
    check(std::abs(pitch-3.3206)<.03 && std::abs(pitch-f.pitch_deg)<.67 &&
          std::abs(residual)<.01 && arm<.009,"inclined static equilibrium");
    return {sum,f.wheels[1].compression_m,f.pitch_deg};
}
} // namespace
int main(int argc,char** argv){
    if(argc!=2)return 2;
    try{
        std::filesystem::current_path(argv[1]);
        profile();
        const auto slow=bleed(240),fast=bleed(480);
        check(std::abs(slow-fast)<.00001,"bleed depends on step size");
        wing();power();
        Terrain terrain("data/terrain/strait.acd");
        for(int hz:{360,live_physics_hz,720}){
            const auto medium=airborne(terrain,hz,180.),fast=airborne(terrain,hz,280.);
            check(fast.load>medium.load && fast.height>medium.height && medium.height>0.,
                  "airborne flex did not follow measured loading");
        }
        const auto light=park(terrain,480,.15),full=park(terrain,480,1.),repeat=park(terrain,240,1.);
        check(full.load>light.load && full.travel>light.travel,"fuel mass and landing gear");
        check(std::abs(full.load/repeat.load-1.)<.004 && std::abs(full.pitch-repeat.pitch)<.05,
              "suspension time step");
    }catch(const std::exception& error){
        std::cerr<<error.what()<<'\n';
        return 1;
    }
}
