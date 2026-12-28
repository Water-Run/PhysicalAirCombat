// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/oleo.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
using namespace aircombat;

namespace {
void check(bool cond,const char* reason){
    if(!cond)throw std::runtime_error(reason);
}

void suspension(){
    const auto& spec=airframe("A340-313");
    const double rated=spec.dry_mass+.75*spec.fuel_capacity_kg;
    const double ref=spec.reference_compression_m,full=spec.static_compression(spec.dry_mass+spec.fuel_capacity_kg);
    for(int i=0;i<spec.leg_count;++i){
        const auto& leg=*gear_leg(spec.id,i);
        const double mass=rated*leg.support.spring_share/tyre_count(spec,i);
        Oleo spring(mass,ref,full,leg.stroke,leg.radius,leg.width,leg.tyre_pa);
        Oleo firmer(mass,ref,full,leg.stroke,leg.radius,leg.width,1.1*leg.tyre_pa);
        const auto settled=spring.evaluate(ref,0.);
        check(std::abs(settled.load_n/(mass*gravity)-1.)<1.e-10,"static preload");
        check(settled.tyre_m>firmer.evaluate(ref,0.).tyre_m,"pressure does not change tyre sag");
        check(spring.evaluate(-.01,10.).load_n==0.,"airborne damper force");
        const double xmax=spring.bottom()+.035;
        const double v=.75,dx=xmax/2048.;
        double push=0.,returned=0.,heat=0.,potential=0.;
        for(int k=0;k<2048;++k){
            const double x=(k+.5)*dx;
            const auto down=spring.evaluate(x,v),up=spring.evaluate(x,-v);
            const auto still=spring.evaluate(x,0.);
            check(down.dissipation_w>=0. && up.dissipation_w>=0. && up.load_n>=0.,"negative damping loss");
            check(std::abs(down.piston_m+down.tyre_m+down.buffer_m-x)<1.e-9,"stroke components do not sum");
            check(down.piston_m<=leg.stroke+1.e-9,"travel beyond gland");
            push+=dx*down.load_n;
            returned+=dx*up.load_n;
            heat+=dx/v*(down.dissipation_w+up.dissipation_w);
            potential+=dx*still.load_n;
        }
        const auto end=spring.evaluate(xmax,0.);
        check(end.buffer_n>0. && std::abs(end.buffer_m-.035)<1.e-9,"no end stop");
        check(std::abs(potential/end.elastic_j-1.)<2.e-6,"spring work does not equal stored energy");
        check(heat>0. && std::abs(push-returned-heat)<push*1.e-8,"damping work balance");
    }
}

struct Landing {
    double heat_j=0.,max_stop=0.,max_load=0.,integrity=1.;
    bool centre_detached=false;
};

Landing landing(Terrain& terrain,int hz,double sink){
    Mission m;
    m.aircraft="A340-313";m.physics_hz=hz;m.fuel=.75;
    m.scenario=Scenario::free;m.weather=Weather::clear;m.assist=false;m.loadout=3;
    m.test.kind=TestConditions::Kind::flight;m.test.gear=true;
    m.test.height=5.4;m.test.speed=50.;m.test.sink=sink;m.test.bank=m.test.pitch=0.;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    Landing result;
    for(int tick=0;tick<hz;++tick){
        w.step();
        for(int i=0;i<a.spec.leg_count;++i){
            const auto& leg=a.flight.wheels[i];
            const auto* fit=gear_leg(a.spec.id,i);
            check(leg.piston_m<=fit->stroke+1.e-8 && leg.tyre_m>=0. && leg.buffer_m>=0.,"invalid strut travel");
            check(std::abs(leg.piston_m+leg.tyre_m+leg.buffer_m-leg.compression_m)<1.e-6,"lost contact travel");
            check(leg.dissipation_w>=0. && leg.elastic_j>=0.,"negative suspension energy");
            result.heat_j+=leg.dissipation_w/hz;
            result.max_load=std::max(result.max_load,leg.load_n);
            result.max_stop=std::max(result.max_stop,leg.buffer_n);
        }
        result.integrity=std::min(result.integrity,a.structure.integrity());
        result.centre_detached|=a.structure.part(AuxGear0).detached;
    }
    std::cout<<hz<<" Hz sink "<<sink<<" m/s dissipated J "<<result.heat_j<<" buffer N "
             <<result.max_stop<<" integrity "<<result.integrity<<"\n";
    return result;
}

void arrivals(Terrain& terrain){
    const auto soft=landing(terrain,240,1.5);
    const auto hard=landing(terrain,240,7.);
    const auto fast=landing(terrain,480,7.);
    const auto overload=landing(terrain,240,16.);
    check(soft.integrity>.999 && soft.max_stop==0. && soft.heat_j>0.,"soft arrival hit end buffer");
    check(hard.max_stop>0. && hard.max_load>soft.max_load && hard.heat_j>soft.heat_j,"no progressive stop");
    check(std::abs(hard.heat_j/fast.heat_j-1.)<.05,"contact loss changes with physics clock");
    check(overload.integrity<hard.integrity && overload.centre_detached,"overload lost structural response");
}

double ground(Terrain& terrain,double fuel,int rate){
    // Use the AI laboratory controller to hold a cold aircraft on the runway.
    Mission m;
    m.aircraft="A340-313";m.fuel=fuel;m.physics_hz=rate;
    m.scenario=Scenario::cold;m.assist=false;m.loadout=3;m.weather=Weather::clear;
    m.test.kind=TestConditions::Kind::flight;
    m.test.cold=true;m.test.gear=true;m.test.speed=0.;m.test.sink=0.;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    check(a.spec.leg_count==4 && a.spec.engine_count==4,"A340 support or engine count");
    check(a.structure.part(AuxGear0).parent==Keel,"centre support detached from keel");
    check(brake_channel(a.spec,0)==-1 && brake_channel(a.spec,1)==0 &&
          brake_channel(a.spec,2)==1 && brake_channel(a.spec,3)==-1,"brake circuit layout");
    for(int n=0;n<3*rate;++n)w.step();
    const auto& f=a.flight;
    check(f.wow && a.structure.integrity()>.999,"static support caused damage");
    constexpr int tyres[]{2,4,4,2};
    double sum=0.,pitch=0.,roll=0.;
    for(int i=0;i<4;++i){
        const auto& wheel=f.wheels[i];
        const auto& part=a.structure.part(gear_part(i));
        check(wheel.count==tyres[i] && wheel.down && wheel.load_n>0.,"support not loaded");
        double patches=0.;
        for(int j=0;j<wheel.count;++j){
            const auto& patch=wheel.tyres[j];
            check(patch.load_n>0. && patch.compression_m>0.,"missing tyre reaction");
            pitch+=(patch.point.z-f.mass_center.z)*patch.load_n;
            roll+=(patch.point.x-f.mass_center.x)*patch.load_n;
            patches+=patch.load_n;
        }
        check(std::abs(patches-wheel.load_n)<.001,"tyre sum differs from leg reaction");
        check(std::abs(part.applied_load.y/patches-1.)<.002,"reaction lost on way to strut");
        sum+=patches;
    }
    const auto& centre=f.wheels[3];
    check(std::abs(sum/(f.mass_kg*gravity)-1.)<.005,"vertical force imbalance");
    check(std::hypot(pitch,roll)/sum<.005,"unbalanced resultant");
    check(std::abs(centre.load_n/f.wheels[1].load_n-41990./109460.)<.002,"centre load split");
    if(fuel==.75)check(std::abs(centre.compression_m-.282)<.002,"reference compression");
    std::cout<<rate<<" Hz fuel "<<fuel<<" centre N "<<centre.load_n
             <<" stroke m "<<centre.compression_m<<" reaction arm m "<<std::hypot(pitch,roll)/sum<<"\n";
    // A disconnection removes both patches of this support only.
    Actuators controls;
    controls.gear=1.;controls.strut_connected[3]=false;
    const auto& removed=a.dynamics.step(controls,a.initial.ground_m);
    check(!removed.wheels[3].down && removed.wheels[3].load_n==0. &&
          removed.wheels[1].load_n>0. && removed.wheels[2].load_n>0.,"disconnected leg still supported");
    // Impose the same pure roll and load. The unbraked pair must not heat or
    // wear from the pedals. This isolates the thermal law from the runway run.
    a.commands.brake=1.;
    for(int i=1;i<=3;++i){
        a.flight.wheels[i].speed_mps=25.;
        a.flight.wheels[i].load_n=f.mass_kg*gravity*.2;
        a.wheel_rate[i]=25./gear_wheel_radius(a.spec,i);
        a.tire_temperature[i]=a.ambient;
        a.tire_wear[i]=0.;
    }
    a.update_wheels();
    check(a.tire_temperature[1]>a.tire_temperature[3] && a.tire_temperature[3]==a.ambient &&
          a.tire_wear[1]>0. && a.tire_wear[3]==0.,"centre borrowed main brake heat");
    return centre.load_n;
}
}

int main(int argc,char** argv){
    if(argc!=2)return 1;
    try{
        std::filesystem::current_path(argv[1]);
        suspension();
        Terrain terrain("data/terrain/strait.acd");
        arrivals(terrain);
        const auto low=ground(terrain,.25,120);
        const auto mid=ground(terrain,.75,120);
        const auto high=ground(terrain,1.,120);
        check(low<mid && mid<high,"mass did not change centre reaction");
        check(std::abs(ground(terrain,.75,480)/mid-1.)<.005,"static load depends on tick rate");
    }catch(const std::exception& error){
        std::cerr<<error.what()<<'\n';
        return 1;
    }
}
