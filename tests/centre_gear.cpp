// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/oleo.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <vector>
using namespace aircombat;

namespace {
void check(bool cond,const char* reason){
    if(!cond)throw std::runtime_error(reason);
}

void suspension(){
    const auto& spec=airframe("A340-313");
    const double rated=spec.dry_mass+.75*spec.fuel_capacity_kg;
    for(int i=0;i<spec.leg_count;++i){
        const auto& leg=*gear_leg(spec.id,i);
        const double mass=rated*leg.support.spring_share/tyre_count(spec,i);
        const double tread=tyre_rate(leg.radius,leg.width,leg.tyre_pa);
        const double ref=spec.reference_compression_m-leg.raised;
        const Oleo spring=strut(spec,i),firmer(mass,ref,1.1*tread,leg.stroke);
        const auto settled=spring.rest(ref);
        check(std::abs(settled.load_n/(mass*gravity)-1.)<1.e-5,"static preload");
        check(settled.tyre_m>firmer.rest(ref).tyre_m,"pressure does not change tyre sag");
        check(spring.at(-.01,0.,10.).load_n==0.,"airborne damper force");
        for(double ratio:{.4,.8,1.15})
            check(std::abs(spring.rest(spring.settled(ratio)).load_n/(mass*gravity)-ratio)<1.e-4,"load at another weight");
        // The tyre meets the runway first. The load grows with its deflection
        // from zero, whatever the closing speed.
        const auto first=[&](double h){
            const double s=spring.follow(3.048*h,0.,h);
            return spring.at(3.048*h,s,s/h).load_n;
        };
        const double soft=first(1./360.);
        std::cout<<"leg "<<i<<" first contact "<<soft/(mass*gravity)<<" of its load, "<<first(1./720.)/soft<<" and "<<first(1./7200.)/soft<<" of that in 1/2 and 1/20 of the step\n";
        // A damper fed with the closing speed would answer both steps alike.
        check(soft<.25*mass*gravity && first(1./720.)<.6*soft && first(1./7200.)<.1*soft,"strut resisted before the tyre was pressed");
        // Press past the end stop and let go again at a steady speed. Work put
        // in, work returned, oil heat and what is still stored have to close.
        const double xmax=spring.bottom()+settled.tyre_m*4.;
        double balance[2]{};
        for(int fine:{0,1}){
            const int steps=fine?8192:4096;
            const double v=.75,h=xmax/v/steps;
            double push=0.,heat=0.,piston=0.,last=0.,stop=0.;
            for(int k=1;k<=2*steps;++k){
                const double x=xmax*(k<=steps?k:2*steps-k)/steps;
                const double s=spring.follow(x,piston,h),w=(s-piston)/h;
                const auto r=spring.at(x,s,w);
                check(r.dissipation_w>=0. && r.load_n>=0.,"negative damping loss");
                check(std::abs(r.piston_m+r.tyre_m+r.buffer_m-x)<1.e-9,"stroke components do not sum");
                check(r.piston_m<=leg.stroke+1.e-9,"travel beyond gland");
                push+=.5*(r.load_n+last)*(k<=steps?1.:-1.)*xmax/steps;
                heat+=r.dissipation_w*h;
                stop=std::max(stop,r.buffer_n);
                last=r.load_n;piston=s;
            }
            check(stop>0.,"no end stop");
            const double left=spring.at(1.e-12,piston,0.).elastic_j;
            balance[fine]=std::abs(push-heat-left)/push;
            check(heat>0.,"no oil loss");
        }
        std::cout<<"leg "<<i<<" work left unexplained "<<balance[0]<<", half the step "<<balance[1]<<"\n";
        check(std::max(balance[0],balance[1])<.001,"damping work balance");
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
    // Start with the tyres just above the runway, so that the sink rate set is
    // the one at contact, and at a speed that carries part of the weight. From
    // 5.4 m at 50 m/s a sink rate of 1.5 m/s had grown to 2.65 at contact.
    m.test.height=airframe(m.aircraft).gear_height_m+.02;
    m.test.speed=95.;m.test.sink=sink;m.test.bank=m.test.pitch=0.;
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

// Pitch and the load of the centre leg over that of one main leg. The centre
// leg stands a metre aft of the bogie pins, so a tenth of a degree moves .7%.
std::vector<std::pair<double,double>> attitude;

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
    double sum=0.;
    Vec moment{};
    for(int i=0;i<4;++i){
        const auto& wheel=f.wheels[i];
        const auto& part=a.structure.part(gear_part(i));
        check(wheel.count==tyres[i] && wheel.down && wheel.load_n>0.,"support not loaded");
        double patches=0.;
        for(int j=0;j<wheel.count;++j){
            const auto& patch=wheel.tyres[j];
            check(patch.load_n>0. && patch.compression_m>0.,"missing tyre reaction");
            // With the scrub of the braked tyres, which acts below the mass centre.
            moment+=(patch.point-f.mass_center).cross(patch.force);
            patches+=patch.load_n;
        }
        check(std::abs(patches-wheel.load_n)<.001,"tyre sum differs from leg reaction");
        check(std::abs(part.applied_load.y/patches-1.)<.002,"reaction lost on way to strut");
        sum+=patches;
    }
    const auto& centre=f.wheels[3];
    check(std::abs(sum/(f.mass_kg*gravity)-1.)<.005,"vertical force imbalance");
    check(std::hypot(moment.x,moment.z)/sum<.005,"unbalanced resultant");
    attitude.push_back({f.pitch_deg,centre.load_n/f.wheels[1].load_n});
    // The published ground clearances are checked in tests/strut_travel.cpp.
    const double ratio=centre.load_n/centre.count/(contact_share(a.spec,3)*gravity);
    check(std::abs(centre.compression_m-strut(a.spec,3).settled(ratio))<.002,"centre leg off its gas curve");
    std::cout<<rate<<" Hz fuel "<<fuel<<" centre N "<<centre.load_n
             <<" stroke m "<<centre.compression_m<<" reaction arm m "<<std::hypot(moment.x,moment.z)/sum<<"\n";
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

// Each leg stands on its own lock and position, not on those of the others.
void separate_legs(){
    for(const char* id:{"B737-800","A340-313"}){
        const int legs=airframe(id).leg_count;
        Start parked;
        parked.aircraft=id;parked.airborne=parked.hot=false;parked.gear_down=true;parked.pitch_deg=0.;
        for(int free=0;free<legs;++free)for(const bool unlocked:{true,false}){
            Dynamics model("data/fdm",parked);
            Actuators a;
            a.gear=1.;
            for(int n=0;n<20;++n)model.step(a,0.);
            // Down but not locked, or still on its way.
            if(unlocked)a.leg_locked[free]=false;else a.leg_position[free]=.6;
            const auto& f=model.step(a,0.);
            for(int i=0;i<legs;++i)
                check(f.wheels[i].down==(i!=free) && (f.wheels[i].load_n>0.)==(i!=free),"leg took the state of another one");
        }
        Dynamics model("data/fdm",parked);
        Actuators a;
        a.gear=0.;
        a.leg_position.fill(1.);
        const auto& f=model.step(a,0.);
        for(int i=0;i<legs;++i)check(f.wheels[i].down,"selector lifted a leg that is down");

        // The first leg to lock must not bring the drag of the whole gear.
        const auto drag=[&](double gear,bool locked){
            Start cruise;
            cruise.aircraft=id;cruise.gear_down=true;
            Dynamics flight("data/fdm",cruise);
            Actuators b;
            b.gear=gear;
            b.leg_position.fill(gear);
            if(locked)b.leg_position[1]=1.;
            return flight.step(b,0.).aero_drag_n;
        };
        check(drag(0.,false)<drag(.5,false) && drag(.5,false)<drag(1.,false) && drag(.5,true)==drag(.5,false),
              "drag follows the lock of one leg");
    }
}
}

int main(int argc,char** argv){
    if(argc!=2)return 1;
    try{
        std::filesystem::current_path(argv[1]);
        suspension();
        separate_legs();
        Terrain terrain("data/terrain/strait.acd");
        arrivals(terrain);
        const auto low=ground(terrain,.25,120);
        const auto mid=ground(terrain,.75,120);
        const auto high=ground(terrain,1.,120);
        check(low<mid && mid<high,"mass did not change centre reaction");
        // The published split belongs to one attitude. Compare the level aircraft.
        double x=0.,y=0.,xx=0.,xy=0.;
        for(auto [pitch,split]:attitude){x+=pitch/3.;y+=split/3.;}
        for(auto [pitch,split]:attitude){xx+=(pitch-x)*(pitch-x);xy+=(pitch-x)*(split-y);}
        const double level=y-x*xy/xx;
        std::cout<<"centre leg carries "<<level<<" of a main leg when level, published "<<41990./109460.<<"\n";
        check(attitude.size()==3 && std::abs(level-41990./109460.)<.0005,"centre load split");
        check(std::abs(ground(terrain,.75,480)/mid-1.)<.005,"static load depends on tick rate");
    }catch(const std::exception& error){
        std::cerr<<error.what()<<'\n';
        return 1;
    }
}
