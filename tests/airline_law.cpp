// SPDX-License-Identifier: GPL-3.0-or-later
// Lateral law of the airliners with flight control computers, against the
// operating manuals of the A320 and the A340.
//   airline_law ROOT table   rates and banks of every trial
//   airline_law ROOT check   the same with limits, run by CTest
#include <aircombat/flight.hpp>
#include <aircombat/flight_controls.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <optional>
#include <stdexcept>
#include <string>
using namespace aircombat;
namespace {
constexpr double knot=.514444;
bool checking=false;
int faults=0;
void expect(bool good,const std::string& what){
    if(good)return;
    std::printf("    %s %s\n",checking?"FAULT":"off:",what.c_str());++faults;
}
struct Flight {
    std::string type;
    double knots=250.,height=4000.;      // calibrated airspeed
    bool landing=false,helped=false;     // through the keyboard helper, or by stick alone
    int hz=240;
    double bank=0.;
};
struct Trace {double reach=1.,most=0.,least=0.,fastest=0.,steady=0.,settled=0.,bank=0.,nz=0.,alpha=0.;bool degraded=false;int broken=0;};
class Trial {
public:
    Trial(const std::string& root,Terrain& ground,const Flight& c):flight(c),mission(make(c)),world(root+"/data/fdm",ground,mission),a(world.at(0)){
        a.control=Control::pilot;
        a.input.source=c.helped?InputSource::keyboard:InputSource::stick;
        law=control_kit(a.spec).lateral;
    }
    // The stick for some seconds, with the pull that keeps the height as far
    // as the load limit goes. Rate of bank by the change of the bank.
    Trace hold(double seconds,double roll,std::optional<double> pull={}){
        Trace t;t.least=999.;
        int n=0;double sum=0.;
        for(int i=0;i<int(seconds*world.hz) && a.alive();++i){
            const double speed=flight.knots*knot;
            const double bank=std::abs(a.flight.roll_deg)*radians,most=flight.landing?2.:2.5;
            const double level=1./std::cos(std::min(bank,law.hold*radians));
            const double load=1./std::max(.35,std::cos(bank))-.04*a.flight.climb_mps;
            a.input.touch.roll=roll;
            a.input.touch.pitch=pull.value_or(std::clamp((load-level)/(most-level),-.3,1.));
            a.input.touch.throttle=engines?std::clamp(a.initial.starting_power*.84+.03*(speed-a.flight.cas_mps),0.,1.):0.;
            a.commands.flaps=flight.landing?1.:0.;a.commands.gear_down=flight.landing;
            const double before=a.flight.roll_deg;
            world.step();
            const auto& f=a.flight;
            const double rate=signed_deg(f.roll_deg-before)*world.hz;
            t.most=std::max(t.most,std::abs(f.roll_deg));t.least=std::min(t.least,std::abs(f.roll_deg));
            t.fastest=std::max(t.fastest,std::abs(rate));
            // Past the start, and short of the bank that the law keeps.
            if(i>1.2*world.hz && std::abs(f.roll_deg)<30.){sum+=std::abs(rate);++n;}
            // The keyboard helper eases the stick under a high load.
            t.reach=std::abs(a.systems.state().column.x);
            t.nz=f.nz;t.alpha=std::max(t.alpha,f.alpha_deg);
            t.degraded=a.systems.state().control_path.degraded;
        }
        t.steady=n?sum/n:0.;t.bank=a.flight.roll_deg;t.broken=a.structure.broken_links();
        return t;
    }
    void stop_engines(){
        engines=false;
        for(int k=1;k<=a.spec.engine_count;++k)world.command(0,"engine"+std::to_string(k),0.);
    }
    Flight flight;
    Mission mission;
    World world;
    AircraftSlot& a;
    LateralLaw law;
    bool engines=true;
private:
    static Mission make(const Flight& c){
        Mission m;m.aircraft=c.type;m.weather=Weather::clear;m.physics_hz=c.hz;m.fuel=.4;
        m.assist=c.helped;m.assist_level=2;
        auto& t=m.test;t.kind=TestConditions::Kind::flight;t.height=c.height;t.power=.5;
        t.flaps=c.landing?1.:0.;t.gear=c.landing;t.pitch=c.landing?3.:4.;
        t.bank=c.bank;
        t.speed=c.knots*knot/std::sqrt(std::pow(1.-2.2558e-5*c.height,4.2559));
        return m;
    }
};
void show(const char* what,const Trace& t){
    std::printf("  %-34s steady %5.1f fastest %5.1f deg/s  bank %6.1f (%.1f to %.1f)  nz %.2f alpha %.1f reach %.2f%s broken %d\n",
        what,t.steady,t.fastest,t.bank,t.least,t.most,t.nz,t.alpha,t.reach,t.degraded?" direct":"",t.broken);
    std::fflush(stdout);
}
}
int main(int argc,char** argv)try{
    if(argc<3)return 2;
    const std::string root=argv[1];
    checking=std::strcmp(argv[2],"check")==0;
    Terrain ground(root+"/data/terrain/strait.acd");
    const double published=15.;
    // The demand alone, with the banks of the manuals.
    for(const char* type:{"A320-214","A340-313"}){
        const auto law=control_kit(airframe(type)).lateral;
        const double fast=type==std::string("A320-214")?40.:45.;
        const auto rate=[&](double stick,double bank,bool stalling=false,bool speeding=false){return law.demand(stick,bank,stalling,speeding)/radians;};
        expect(std::abs(rate(1.,0.)-15.)<1.e-9 && std::abs(rate(-.4,20.)+6.)<1.e-9,"stick and roll rate");
        expect(rate(0.,33.)==0. && rate(0.,34.)<0. && rate(0.,-34.)>0.,"released stick about 33 degrees");
        expect(std::abs(rate(1.,67.))<1.e-9 && std::abs(rate(-1.,-67.))<1.e-9,"full stick at 67 degrees");
        expect(std::abs(rate(1.,45.,true))<1.e-9,"full stick at 45 degrees near the stall");
        expect(std::abs(rate(1.,fast,false,true))<1.e-9 && rate(0.,5.,false,true)<0.,"beyond the speed limit");
        // From the stick to the surfaces on the ground, through the lift-off.
        LateralControl control;LateralControl::Air air;
        air.power=.5;air.holding=2.;air.airborne=false;
        control.reset(false);
        const auto run=[&](double seconds){double out=0.;for(int i=0;i<seconds*200.;++i){control.watch(law,air,.005);out=control.roll(law,air,.5,.005);}return out;};
        expect(run(1.)==.5,"stick and surface on the ground");
        air.airborne=true;air.bank_rate=.5*law.rate; // it rolls as asked
        run(2.5);expect(control.flight()>.49 && control.flight()<.51,"the law fades in");
        run(3.);expect(control.flight()==1.,"the law is in force");
        air.airborne=false;run(1.);expect(control.flight()>.49 && control.flight()<.51,"the law fades out");
    }
    for(const auto& c:{Flight{"A320-214",250.},Flight{"A320-214",150.,1500.,true},Flight{"A320-214",250.,4000.,false,true},
                       Flight{"A340-313",280.},Flight{"A340-313",160.,1500.,true},Flight{"A340-313",160.,1500.,true,true},
                       Flight{"A380-841",280.},Flight{"A380-841",160.,1500.,true}}){
        const bool known=c.type!="A380-841";
        const std::string name=c.type+(c.landing?" landing":" clean")+(c.helped?" assisted":"");
        std::printf("%s %.0f kt\n",name.c_str(),c.knots);
        {
            Trial t(root,ground,c);
            show("settle",t.hold(4.,0.));
            const auto full=t.hold(3.,1.);show("full stick 3 s",full);
            const auto end=t.hold(10.,1.);show("full stick held",end);
            const auto free=t.hold(12.,0.);show("released beyond 33",free);
            if(known){
                expect(std::abs(full.steady-published)<.1*published,name+" rolls at another rate than the published 15 deg/s");
                expect(full.fastest<1.15*published && end.fastest<1.15*published,name+" exceeds the roll rate");
                expect(std::abs(end.bank-(33.+34.*end.reach))<3. && end.most<70.,name+" does not stop at 67 degrees");
                expect(std::abs(free.bank-33.)<2.5,name+" does not come back to 33 degrees");
            }
            expect(!full.broken && !end.broken && !free.broken,name+" breaks");
            expect(!free.degraded,name+" leaves its normal law");
        }
        {
            Trial t(root,ground,c);
            t.hold(4.,0.);
            const auto half=t.hold(3.,.5);show("half stick",half);
            const auto rest=t.hold(2.,0.);const auto keep=t.hold(10.,0.);show("released within 33",keep);
            if(known)expect(std::abs(half.steady-.5*published)<.1*published,name+" half stick is not half the rate");
            expect(std::abs(keep.bank-rest.bank)<2.5,name+" does not keep the bank");
        }
        if(!c.helped){
            Trial t(root,ground,c);
            t.hold(4.,0.);t.stop_engines();
            show("generators run down",t.hold(c.landing?6.:12.,0.));
            const auto raw=t.hold(c.type=="A320-214"?2.5:3.5,1.);show("direct law, full stick",raw);
            expect(raw.degraded,name+" keeps its normal law on the battery");
            // The manual of the A320 gives about 30 deg/s clean and 25 with
            // slats, that of the A340 20 to 25. The A340 stays below it.
            if(c.type=="A320-214"){
                const double manual=c.landing?25.:30.;
                expect(raw.fastest>.8*manual && raw.fastest<1.2*manual,name+" roll rate in direct law");
            }
            const auto on=t.hold(8.,1.);show("direct law, held",on);
            if(known)expect(on.most>70.,name+" keeps the bank limit in direct law");
        }
    }
    for(const auto& c:{Flight{"A320-214",362.,3000.},Flight{"A340-313",342.,3000.}}){
        const double limit=control_kit(airframe(c.type)).lateral.fast;
        std::printf("%s %.0f kt, beyond the speed limit\n",c.type.c_str(),c.knots);
        Trial t(root,ground,c);
        t.hold(1.5,0.);
        const auto end=t.hold(7.,1.);show("full stick held",end);
        const double speed=t.a.flight.cas_mps/knot;
        const auto free=t.hold(7.,0.);show("released",free);
        std::printf("  %.0f and %.0f kt at the end\n",speed,t.a.flight.cas_mps/knot);
        expect(std::abs(end.bank-limit*end.reach)<3.,c.type+" bank limit beyond the speed limit");
        expect(std::abs(free.bank)<4.,c.type+" does not level its wings beyond the speed limit");
    }
    for(const auto& c:{Flight{"A320-214",180.,4000.},Flight{"A340-313",200.,4000.}}){
        std::printf("%s %.0f kt, near the stall\n",c.type.c_str(),c.knots);
        Trial t(root,ground,c);
        t.hold(3.,0.);show("full pull",t.hold(4.,0.,1.));
        const auto end=t.hold(8.,1.,1.);show("full pull and full roll",end);
        // The incidence limit comes in during the roll, so that the bank runs
        // past 45 degrees for a moment.
        expect(std::abs(end.bank-45.)<3.,c.type+" bank limit near the stall");
    }
    for(const char* type:{"A320-214","A340-313"}){
        Flight c{type,250.,6000.};c.bank=135.;
        std::printf("%s from a bank of 135 degrees\n",type);
        Trial t(root,ground,c);
        const auto first=t.hold(.5,-1.,0.);show("upset",first);
        Trace out;
        for(int i=0;i<20 && std::abs(t.a.flight.roll_deg)>25.;++i)out=t.hold(.5,-1.,0.);
        show("rolled out",out);
        const auto after=t.hold(5.,0.);show("afterwards",after);
        expect(first.degraded && after.degraded,std::string(type)+" takes its normal law back after an upset");
        expect(std::abs(out.bank)<30. && !after.broken,std::string(type)+" does not roll out of an upset");
    }
    {
        double bank[2];int k=0;
        for(const int hz:{540,1080}){Flight c{"A320-214",250.};c.hz=hz;Trial t(root,ground,c);t.hold(2.,0.);bank[k++]=t.hold(3.,1.).bank;}
        std::printf("bank after 3 s at 540 and 1080 Hz: %.2f %.2f\n",bank[0],bank[1]);
        expect(std::abs(bank[0]-bank[1])<.02*bank[1],"the law follows the step rate");
    }
    if(checking && faults)throw std::runtime_error(std::to_string(faults)+" faults");
    std::printf("airline law OK\n");
    return 0;
}catch(const std::exception& e){std::fprintf(stderr,"airline_law: %s\n",e.what());return 1;}
