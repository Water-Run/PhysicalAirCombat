// SPDX-License-Identifier: GPL-3.0-or-later
// Isolated controlled-condition checks for the AI freight aircraft. The
// bench can isolate a gearbox without inventing a player-controlled seat.
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/motion.hpp>
#include "../src/aircraft/av90.inc"
#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <numbers>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool condition,const char* text){
    if(!condition)throw std::runtime_error(text);
}
Mission mission(int hz){
    Mission m;
    m.aircraft="An-22";m.physics_hz=hz;m.fuel=.75;m.seed=9307;
    m.scenario=Scenario::free;m.weather=Weather::clear;m.assist=false;m.loadout=3;
    m.test.kind=TestConditions::Kind::flight;
    m.test.height=6300.;m.test.speed=161.1111;m.test.sink=m.test.bank=0.;
    m.test.pitch=4.34;m.test.power=.695;
    return m;
}

struct FreeShaft {
    double rpm=0.,pitch=0.,fuel=0.,shaft_work=0.,air_work=0.,thrust_impulse=0.;
};

FreeShaft free_shaft(Terrain& terrain,int hz,bool cutoff,bool dry=false){
    auto m=mission(hz);
    m.test.height=3300.;m.test.speed=135.;m.test.pitch=4.;
    if(dry)m.fuel=0.;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    const auto& f=a.flight;
    const auto before=f;
    a.enter_wreck(End::wreck);
    for(int i=0;i<a.spec.engine_count;++i)a.commands.run[i]=!cutoff;
    FreeShaft r;
    double kinetic=0.;
    for(int k=0;k<hz/4;++k){
        const auto body=Motion::flight(f);
        const auto previous=f.engines;
        w.step();
        for(int i=0;i<a.spec.engine_count;++i){
            const auto& drive=f.engines[i];
            const auto& fit=a.spec.units[i];
            const auto air=body.basis.body(body.point_velocity(a.structure.part(engine_part(i)).center));
            r.thrust_impulse+=drive.thrust_n*fixed_dt;
            r.air_work-=air.z*drive.thrust_n*fixed_dt;
            r.shaft_work+=drive.shaft_kw*1000.*fixed_dt;
            r.fuel+=drive.fuel_kg_h*fixed_dt/3600.;
            const double phase=std::remainder(previous[i].prop_angle+
                fit.sense*drive.shaft_rpm*fixed_dt*std::numbers::pi/30.,2.*std::numbers::pi);
            check(std::abs(phase-drive.prop_angle)<1.e-8,"rotor gained a turn at handover");
            check(std::abs(drive.torque_nm)<.001,"paired shaft left a spurious roll couple");
        }
        check(std::abs(before.mass_kg-f.mass_kg-r.fuel)<1.e-6 &&
              std::abs(before.fuel_kg-f.fuel_kg-r.fuel)<1.e-6,"free shaft fuel or mass charged twice");
    }
    for(int i=0;i<a.spec.engine_count;++i){
        const double omega=std::numbers::pi/30.;
        const double start=before.engines[i].shaft_rpm*omega;
        const double end=f.engines[i].shaft_rpm*omega;
        kinetic+=.5*av90::inertia*(start*start-end*end);
    }
    r.rpm=f.engines[0].shaft_rpm;r.pitch=f.engines[0].blade_deg;
    std::cout<<hz<<" Hz residual cutoff "<<cutoff<<" dry "<<dry<<" rpm "<<r.rpm
             <<" pitch "<<r.pitch<<" used "<<r.fuel<<" thrust Ns "<<r.thrust_impulse
             <<" shaft J "<<r.shaft_work<<" kinetic J "<<kinetic<<" air J "<<r.air_work<<'\n';
    check(f.engines[0].running==(!cutoff && !dry),"wrong engine state after handover");
    check(r.air_work<=r.shaft_work+kinetic+1.,"propeller delivered more than shaft and rotational work");
    if(cutoff || dry)check(!r.fuel,"closed or empty source still feeds shaft");
    if(dry)check(std::abs(r.thrust_impulse)<.01,"empty stationary propeller produced thrust");
    else if(cutoff)check(kinetic>0. && r.air_work>0. && r.shaft_work<=0.,"spinning rotor stopped with its engine");
    else check(r.fuel>0. && r.thrust_impulse>0. && r.shaft_work>0.,"connected propeller suddenly lost drive");
    return r;
}

void shaft_reaction(){
    const int old=physics_hz;
    set_physics_hz(540);
    for(const auto* name:{"An-22","C-130H"}){
        const auto& a=airframe(name);
        // Two signed test couples. A blade load imbalance can also
        // produce a residual torque in a contra-rotating installation.
        auto deflection=[&](bool free_body,bool telemetry){
            Structure s(a);
            FlightState f;
            f.agl_m=f.altitude_m=2600.;
            f.mass_kg=a.dry_mass+.75*a.fuel_capacity_kg;
            f.nz=0.;
            Structure::AirLoads flow;
            std::array<Vec,2> stations{};
            for(int side:{0,1}){
                const int id=MotorL+side;
                const double moment=side?15000.:-15000.;
                flow.moment[id].z=moment;
                f.engines[side].shaft_rpm=730.;
                f.engines[side].torque_nm=telemetry?-moment:0.;
                stations[side]=s.part(id).center+Vec{side?-.3:.3,0.,0.};
            }
            for(int k=0;k<36;++k){
                if(free_body)s.residual(f,{},flow);
                else s.update(f,{},{});
            }
            for(int i:{0,1})stations[i]=s.material_point(MotorL+i,stations[i])-stations[i];
            return stations;
        };
        const auto direct=deflection(false,true);
        const auto measured=deflection(true,false);
        const auto combined=deflection(true,true);
        for(int side:{0,1})
            check(measured[side].length()>1.e-8 &&
                  (direct[side]-measured[side]).length()<1.e-10 &&
                  (combined[side]-measured[side]).length()<1.e-10,
                  "shaft couple changed sign or reached a mount twice");
    }
    set_physics_hz(old);
}

void free_gearbox(Terrain& terrain,int hz){
    auto m=mission(hz);
    m.test.height=3300.;m.test.speed=135.;m.test.pitch=4.;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    a.enter_wreck(End::wreck);
    w.fault(0,MotorL,2.);
    w.advance(hz/4);
    const auto& engines=a.flight.engines;
    const auto found=std::find_if(w.debris.begin(),w.debris.end(),[](const auto& d){
        return d.part==MotorL && d.owner==0;
    });
    check(found!=w.debris.end() && found->rotor.paired && found->rotor.speed>0. &&
          !engines[0].shaft_rpm && !engines[0].thrust_n && !engines[0].fuel_kg_h &&
          engines[1].running && engines[1].shaft_rpm>0. && engines[1].thrust_n>0.,
          "drivetrain duplicated or neighbouring propeller stopped at separation");
}

void material(){
    const auto& a=airframe("An-22");
    check(a.engine_count==4 && a.leg_count==7 && a.crew_stations==5 && !a.player,"freight card");
    Structure s(a);
    std::array<bool,64> rows{};
    double mass=0.;
    for(int id=0;id<part_count;++id)if(s.part(id).active){
        const auto row=material_row(id);
        check(row>=0 && row<64 && !rows[row],"two live parts on a material row");
        rows[row]=true;
        mass+=s.part(id).mass;
    }
    check(std::abs(mass-a.dry_mass)<.001,"dry mass balance");
    for(int side=0;side<2;++side){
        check(s.part(FinL+side).parent==StabL+side && s.part(StabL+side).parent==Tail,"twin fin load path");
        check(s.part(engine_part(side)).parent==RootL+side &&
              s.part(engine_part(side+2)).parent==RootL+side,"engine attachment");
    }
    bool collision=false;
    try{s.station(7,24.,{.1,.1,.6},.01);}
    catch(const std::invalid_argument&){collision=true;}
    check(collision,"overlapping gear and hardpoint allowed");
    FlightState f;
    for(int i=0;i<4;++i)f.engines[i].blade_deg=31.;
    const auto flat=collision_skin(s,f,0.);
    f.engines[3].prop_angle=.351;
    const auto turned=collision_skin(s,f,0.);
    check(flat.size()==turned.size(),"rotor motion altered skin topology");
    int front=0,aft=0;
    const auto origin=a.units[3].point;
    for(size_t k=0;k<turned.size();++k){
        const auto delta=turned[k].point[0]-flat[k].point[0];
        if(delta.length()<1.e-8)continue;
        check(flat[k].bounds.part==engine_part(3),"unrelated surface followed a propeller");
        const auto u=flat[k].point[0]-origin,v=turned[k].point[0]-origin;
        const auto angle=std::atan2(u.x*v.y-u.y*v.x,u.x*v.x+u.y*v.y);
        check(std::abs(std::abs(angle)-.351)<1.e-8,"blade cell lost its hub angle");
        if(angle>0.)++front;else ++aft;
    }
    check(front==16 && aft==16,"each gearbox requires two rows of four four-segment blades");
    f.engines[3].blade_deg=63.;
    const auto coarse=collision_skin(s,f,0.);
    int changes=0;
    for(size_t k=0;k<coarse.size();++k)if((coarse[k].point[0]-turned[k].point[0]).length()>.001)++changes;
    check(changes==32,"collision geometry insensitive to governor pitch");
    std::cout<<"dry mass "<<mass<<" kg, single gearbox "<<front<<" + "<<aft<<" contact segments\n";
}

double blade_test(int hz){
    set_physics_hz(hz);
    const auto& a=airframe("An-22");
    Structure rig(a);
    FlightState f;
    f.engines[0].prop_angle=.485;f.engines[0].blade_deg=31.;
    const auto cells=collision_skin(rig,f,0.);
    const auto it=std::find_if(cells.begin(),cells.end(),[](const auto& c){
        return c.rotor==0 && c.blade==3 && c.segment==3;
    });
    check(it!=cells.end(),"missing propeller tip");
    Vec point{};
    for(int i:{1,3,5,7})point+=it->point[i]*.25;
    Motion body;
    body.mass=a.dry_mass;body.inertia={a.inertia[1],a.inertia[2],a.inertia[0]};
    body.pos.alt=.008-point.y;
    const Floor ground{0.,{0.,1.,0.},false};
    MountReactions loads{};
    const auto near=ground_contact(body,ground,rig,*it,point,fixed_dt,loads,&f);
    check(near.dissipated==0. && rig.blade_tip(0,3)==1.,"stationary tip above terrain contacted");
    f.engines[0].shaft_rpm=730.;
    auto stored=[&](){
        const double w=f.engines[0].shaft_rpm*std::numbers::pi/30.;
        return .5*av90::inertia*w*w+body.kinetic_energy();
    };
    const auto initial=stored(),kg=rig.part(MotorL).mass;
    // Impose a held station in a bench fixture. A small elastic stroke
    // must not be assumed to cut a whole blade on the first sample.
    double contact_work=0.,plastic=0.,normal_impulse=0.;
    for(int n=0;n<16 && rig.blade_tip(0,3)==1.;++n){
        const auto hit=ground_contact(body,ground,rig,*it,point,fixed_dt,loads,&f);
        contact_work+=hit.dissipated;
        plastic+=hit.blade_work;
        normal_impulse+=hit.impulse.y;
    }
    const auto chips=rig.take_skin();
    double released=0.,carried=0.;
    for(const auto& loss:chips){
        released+=loss.mass;carried+=.5*loss.impulse.squared()/loss.mass;
    }
    const auto balance=initial-stored()-carried-contact_work;
    const auto rows=rig.propeller_load(0);
    std::cout<<hz<<" Hz rotating tip, retained r/R "<<rig.blade_tip(0,3)<<" impulse "<<normal_impulse
             <<" Ns work "<<contact_work<<" J, transfer "<<carried<<" J, released "<<released
             <<" kg, residual "<<balance<<" J\n";
    check(normal_impulse>0. && plastic>0. && plastic<=contact_work &&
          std::abs(balance)<.002,"ground / rotor / fragment energy balance");
    check(chips.size()==1 && std::abs(released+rig.part(MotorL).mass-kg)<.001,
          "rotor stock did not leave the nacelle");
    check(rows[0]<1. && std::abs(rows[1]-1.)<1.e-9 && rig.blade_tip(1,3)==1. && rig.blade_tip(0,2)==1.,
          "loss crossed to another propeller, row or blade");
    check(ground_contact(body,ground,rig,*it,point,fixed_dt,loads,&f).impulse.squared()==0.,
          "severed rotating strip applied another impulse");
    return contact_work;
}

void disk(){
    set_physics_hz(480);
    Start setup;setup.aircraft="An-22";setup.starting_power=1.;
    setup.tas_mps=.1;setup.altitude_m=5.;setup.pitch_deg=0.;
    Dynamics motor("data/fdm",setup);
    const auto& engine=motor.state().engines[0];
    std::cout<<"near static thrust "<<engine.thrust_n<<" N, shaft "<<engine.shaft_kw
             <<" kW, flow "<<engine.fuel_kg_h<<" kg/h, "<<engine.shaft_rpm<<" rpm\n";
    check(engine.shaft_kw>10980. && engine.shaft_kw<11050. &&
          engine.thrust_n>137000. && engine.thrust_n<146000.,"paired static thrust");
    check(std::abs(engine.torque_nm)<1.e-6,"balanced counter-rotation produced roll torque");
    check(std::abs(engine.shaft_rpm-730.)<1. && std::abs(engine.fuel_kg_h-3375.)<18.,"governor or PSFC");
    const auto& a=airframe(setup.aircraft);
    auto f=motor.state();f.alpha_deg=4.;f.tas_mps=76.;f.qbar_pa=.5*1.225*76.*76.;
    f.static_air_c=15.;f.static_pressure_pa=101325.;f.mach=76./340.;
    auto wake=[&](bool cut){
        Structure model(a);
        auto state=f;
        if(cut)state.engines[2].thrust_n=0.;
        Actuators actuators;actuators.flaps=.714;
        SystemsState systems;systems.hydraulic={1.,1.};
        model.aerodynamics(state,systems,{},actuators,{},0.);
        const auto& left=model.wing_state(0);
        const auto& right=model.wing_state(1);
        return std::array<double,6>{left.normal,right.normal,left.strip[2].airflow.z,left.strip[0].airflow.z,
                                     actuators.aero.roll_delta,actuators.aero.lift_delta};
    };
    const auto all=wake(false),lost=wake(true);
    std::cout<<"held-state port normal "<<all[0]<<" -> "<<lost[0]<<" N, port velocity "
             <<all[2]<<" -> "<<lost[2]<<" m/s, opposite normal "<<all[1]<<" -> "<<lost[1]<<" N\n";
    check(all[0]>lost[0] && all[2]<lost[2] && all[5]>lost[5],"downstream lift ignored local shaft");
    check(std::abs(all[1]-lost[1])<.01 && std::abs(all[3]-lost[3])<1.e-7,"propwash crossed to unrelated strip");
    check(std::abs(all[4]-lost[4])>.0001,"lost wash generated no roll increment");

    // SNTK NK-12MA card: 5,940 kW at 10 km and M 0.56. Solve for
    // throttle rather than assuming linear shaft power versus lever.
    setup.altitude_m=10000.;
    setup.tas_mps=167.712;
    EngineState reading{};
    double lo=.42,hi=.979;
    for(int k=0;k<11;++k){
        setup.starting_power=.5*(lo+hi);
        Dynamics probe("data/fdm",setup);
        const auto& state=probe.state();
        check(std::abs(state.mach-.56)<.008,"cruise calibration atmosphere");
        reading=state.engines[0];
        if(reading.shaft_kw<5940.)lo=setup.starting_power;else hi=setup.starting_power;
    }
    const auto psfc=reading.fuel_kg_h/reading.shaft_kw;
    std::cout<<"10 km, M .56 shaft "<<reading.shaft_kw<<" kW, PSFC "<<psfc
             <<" kg/kWh, propulsive efficiency "<<reading.thrust_n*setup.tas_mps/(1000.*reading.shaft_kw)<<"\n";
    check(std::abs(reading.shaft_kw-5940.)<6. && std::abs(psfc-.225)<.012,"cruise power or fuel flow");
}

struct State {double rpm,pitch,yaw,flow,used,side_load;};
State isolation(Terrain& terrain,int hz,int cut){
    auto m=mission(hz);
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    check(a.crew_count==6 && a.control==Control::computer && !a.modes && !a.escape.fitted,"AI crew");
    check(a.avionics.gun_rounds==0 && !a.avionics.radar,"unfitted combat equipment");
    const double fuel=a.flight.fuel_kg;
    double burned=0.;
    const char* command[]={"engine1","engine2","engine3","engine4"};
    if(cut>=0)w.command(0,command[cut],0.);
    for(int n=0;n<2*hz;++n){
        w.step();
        const auto& f=a.flight;
        check(a.alive() && a.structure.integrity()>.999,"shutting a healthy gearbox caused structural failure");
        for(int i=0;i<4;++i){
            const auto& e=f.engines[i];
            if(i!=cut){
                check(e.running && std::abs(e.shaft_rpm-730.)<12.,"unrelated gearbox stopped governing");
                check(e.thrust_n*f.tas_mps<1.02e3*e.shaft_kw,"useful output exceeded shaft power");
            }
            burned+=e.fuel_kg_h/(3600.*hz);
        }
    }
    const auto& f=a.flight;
    const auto& e=f.engines[cut<0?0:cut];
    const double used=fuel-f.fuel_kg;
    const auto load=a.structure.wing_state(0).normal-a.structure.wing_state(1).normal;
    std::cout<<hz<<" Hz cut "<<cut<<" rpm "<<e.shaft_rpm<<" pitch "<<e.blade_deg
             <<" deg yaw "<<f.r_rad_s<<" rad/s thrust "<<e.thrust_n<<" N, fuel "
             <<used<<" / "<<burned<<" kg, dF "<<load<<" N\n";
    check(std::abs(f.mass_kg-a.spec.dry_mass-f.fuel_kg)<.05,"duplicate airborne mass");
    check(std::abs(used-burned)<.021,"integrated flow differs from tank debit");
    if(cut>=0)check(!e.running && e.blade_deg>74. && e.shaft_rpm<400.,"failed to feather after isolation");
    return {e.shaft_rpm,e.blade_deg,f.r_rad_s,e.fuel_kg_h,used,load};
}

struct Static {double force,travel;};
Static parking(Terrain& terrain,int hz,double fraction){
    auto m=mission(hz);
    m.scenario=Scenario::cold;m.fuel=fraction;
    m.test.cold=true;m.test.gear=true;m.test.speed=0.;m.test.height=0.;m.test.pitch=0.;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    w.advance(6*hz);
    const auto& f=a.flight;
    double force=0.,mx=0.,mz=0.;
    Vec moment{},scrub{},drag{};
    for(int i=0;i<7;++i){
        const auto& wheel=f.wheels[i];
        const auto& part=a.structure.part(gear_part(i));
        check(wheel.down && wheel.count==2 && wheel.load_n>0. && !part.detached,"unloaded support");
        check(part.parent==(i?Keel:Nose),"wrong gear carrier");
        double reactions=0.;
        for(int k=0;k<2;++k){
            const auto& tire=wheel.tyres[k];
            check(tire.load_n>0. && tire.compression_m>0.,"lost tyre contact");
            reactions+=tire.load_n;
            mx+=(tire.point.z-f.mass_center.z)*tire.load_n;
            mz+=(tire.point.x-f.mass_center.x)*tire.load_n;
            moment+=(tire.point-f.mass_center).cross(tire.force);
            // The set brakes hold the tyres while the nose settles, so a small
            // force along the ground stays locked in below the mass centre.
            const Vec along=tire.force-Vec{0.,tire.load_n,0.};
            scrub+=(tire.point-f.mass_center).cross(along);
            drag+=along;
        }
        check(std::abs(reactions-wheel.load_n)<.001,"tyre contribution counted twice");
        force+=reactions;
    }
    const double vertical_arm=std::hypot(mx,mz)/force;
    const double offset=std::hypot(moment.x,moment.z)/force;
    const double locked=std::hypot(scrub.x,scrub.z)/force,share=drag.length()/force;
    const double residual=force/(f.mass_kg*gravity)-1.;
    const auto last=f.wheels[6];
    std::cout<<hz<<" Hz static fuel "<<fraction<<" residual "<<residual
             <<" normal arm "<<vertical_arm<<" m, of which scrub "<<locked<<" m at "<<share<<" of the weight, total arm "<<offset
             <<" m, pitch "<<f.pitch_deg<<" deg, aft-right "<<last.load_n<<" N, stroke "<<last.compression_m<<" m\n";
    check(std::abs(residual)<.005 && vertical_arm<locked+.002 && share<.01 && offset<.002,"static force or moment imbalance");
    Actuators cmd;cmd.gear=1.;cmd.strut_connected[6]=false;
    const auto& next=a.dynamics.step(cmd,a.initial.ground_m);
    check(!next.wheels[6].down && next.wheels[6].load_n==0. && next.wheels[5].load_n>0. &&
          next.wheels[4].load_n>0.,"lost support kept a phantom force or disabled its neighbours");
    return {last.load_n,last.compression_m};
}
}

int main(int argc,char** argv){
    if(argc!=2)return 2;
    try{
        std::filesystem::current_path(argv[1]);
        material();disk();shaft_reaction();
        const auto work=blade_test(360);
        check(std::abs(blade_test(480)/work-1.)<.001,"blade failure work depended on physics frequency");
        Terrain terrain("data/terrain/strait.acd");
        const auto running=free_shaft(terrain,120,false);
        const auto coast=free_shaft(terrain,120,true);
        const auto fast=free_shaft(terrain,540,false);
        const auto feather=free_shaft(terrain,540,true);
        free_shaft(terrain,540,false,true);
        free_gearbox(terrain,540);
        check(feather.rpm<fast.rpm && feather.pitch>fast.pitch &&
              std::abs(fast.fuel-running.fuel)<.001 &&
              std::abs(fast.thrust_impulse/running.thrust_impulse-1.)<.005 &&
              std::abs(feather.rpm-coast.rpm)<3.,"free propeller or feathering depends on clock");
        const auto normal=isolation(terrain,480,-1);
        const auto left=isolation(terrain,480,2),right=isolation(terrain,480,3);
        const auto inboard=isolation(terrain,480,0),other=isolation(terrain,480,1);
        const auto slow=isolation(terrain,240,2);
        check(left.yaw<normal.yaw && right.yaw>normal.yaw && inboard.yaw<normal.yaw &&
              other.yaw>normal.yaw,"reverse cut did not reverse yaw");
        check(std::abs(left.yaw)>std::abs(inboard.yaw) && std::abs(right.yaw)>std::abs(other.yaw),
              "yaw response ignored engine moment arms");
        check(std::abs(left.pitch-slow.pitch)<.24 && std::abs(left.rpm-slow.rpm)<3. &&
              std::abs(left.used-slow.used)<.015,"governor depends on simulation rate");
        const auto light=parking(terrain,480,.05),heavy=parking(terrain,480,1.);
        const auto repeat=parking(terrain,240,1.);
        check(heavy.force>light.force && heavy.travel>light.travel,"static loading independent of mass");
        check(std::abs(heavy.force/repeat.force-1.)<.004,"static tyre reaction depends on clock");
    }catch(const std::exception& exception){
        std::cerr<<exception.what()<<'\n';
        return 1;
    }
}
