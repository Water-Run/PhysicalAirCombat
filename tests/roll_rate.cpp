// SPDX-License-Identifier: GPL-3.0-or-later
// Roll rate of a whole aircraft in flight.
//   roll_rate ROOT table   every type, clean and on approach, brake in and half out
//   roll_rate ROOT check   the flight tests of the 747, run by CTest
#include <aircombat/flight.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <stdexcept>
#include <string>
using namespace aircombat;
namespace {
constexpr double knot=.514444,pound=.45359237,foot=.3048;
void require(bool good,const std::string& what){if(!good)throw std::runtime_error(what);}
struct Case {
    std::string aircraft;
    double mass=0.,speed=0.,height=3000.; // kg, true airspeed m/s, m
    double flaps=0.;bool gear=false;
    double stick=1.,brake=0.;
};
struct Result {double peak=0.,time=99.,start=0.,beta=0.,alpha=0.,q=0.;bool alive=true;unsigned broken=0;};
// From a steady turn at 30 degrees of bank through 30 degrees the other way,
// the trial of NASA CR-114494 section 14.2.7.
Result fly(const std::string& root,Terrain& ground,const Case& c){
    const auto& spec=airframe(c.aircraft);
    Mission m;m.aircraft=c.aircraft;m.weather=Weather::clear;m.assist=true;m.assist_level=2;m.physics_hz=240;
    m.fuel=c.mass>0.?std::clamp((c.mass-spec.dry_mass)/spec.fuel_capacity_kg,.05,1.):.5;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;
    t.height=c.height;t.speed=c.speed;t.flaps=c.flaps;t.gear=c.gear;t.power=.5;t.pitch=c.flaps>.5?3.:5.;
    World w(root+"/data/fdm",ground,m);
    auto& a=w.at(0);
    a.control=Control::pilot;
    auto& in=a.input;
    double sum=0.;
    const double side=c.stick<0.?-1.:1.;
    const auto lift=[&](double load){
        const auto& f=a.flight;
        // A heavy type takes the same share of its load range per second.
        const double ease=std::min(1.,(spec.limit_g-1.)/6.);
        const double error=load-f.nz;
        sum=std::clamp(sum+error/w.hz*.25*ease,-1.,1.);
        in.touch.pitch=std::clamp(.09*error*ease+sum-.25*f.q_rad_s,-1.,1.);
        in.touch.throttle=std::clamp(.6+.05*(c.speed-f.tas_mps),0.,1.);
        a.commands.flaps=c.flaps;a.commands.gear_down=c.gear;a.commands.speed_brake=c.brake;
    };
    for(int i=0;i<w.hz*16;++i){
        const auto& f=a.flight;
        const double climb=std::clamp(-.03*f.climb_mps,-.2,.2);
        lift((1.+climb)/std::max(.6,std::cos(f.roll_deg*radians)));
        in.touch.roll=std::clamp(.03*(-30.*side-f.roll_deg)-.6*f.p_rad_s,-.6,.6);
        w.step();
    }
    Result out;
    out.start=a.flight.roll_deg;out.alpha=a.flight.alpha_deg;out.q=a.flight.qbar_pa;
    const double turn=a.flight.nz;
    for(int i=0;i<w.hz*20 && a.alive();++i){
        lift(turn);
        in.touch.roll=c.stick;
        w.step();
        out.peak=std::max(out.peak,side*a.flight.p_rad_s/radians);
        out.beta=std::max(out.beta,std::abs(a.flight.beta_deg));
        if(side*a.flight.roll_deg>=30.){out.time=(i+1.)/w.hz;break;}
    }
    out.alive=a.alive();out.broken=a.structure.broken_links();
    return out;
}
double approach_speed(const Airframe& a,double height){
    const Structure body(a);
    const double mass=a.dry_mass+.5*a.fuel_capacity_kg;
    const double density=1.225*std::pow(1.-2.2558e-5*height,4.2559);
    return std::sqrt(2.*mass*gravity/(density*a.area_m2*body.high_lift().approach_lift()));
}
}
int main(int argc,char** argv)try{
    if(argc<3)return 2;
    const std::string root=argv[1],mode=argv[2];
    Terrain ground(root+"/data/terrain/strait.acd");
    // Flight tests of the 747-100, pages 14.2-25 to -28. The control wheel
    // turns 88 degrees each way.
    struct Trial {const char* name;double pounds,knots,feet,flaps;bool gear;double wheel,peak;};
    for(const auto& t:{Trial{"flaps 10, 200 kt, 10000 ft",710000,200,10000,.33,false,80,19},
                       Trial{"flaps 10, 200 kt, 10000 ft",710000,200,10000,.33,false,50,16},
                       Trial{"flaps 10, 200 kt, 10000 ft",710000,200,10000,.33,false,25,9.5},
                       Trial{"flaps 30, 180 kt, sea level",564000,180,1000,1.,true,80,21.5},
                       Trial{"flaps 30, 142 kt, sea level",564000,142,1000,1.,true,80,15.5},
                       Trial{"flaps 30, 142 kt, sea level",564000,142,1000,1.,true,50,14},
                       Trial{"flaps 30, 142 kt, sea level",564000,142,1000,1.,true,25,7.5}}){
        const double density=std::pow(1.-6.8756e-6*t.feet,4.2559);
        const auto r=fly(root,ground,{"B747-400",t.pounds*pound,t.knots*knot/std::sqrt(density),t.feet*foot,t.flaps,t.gear,t.wheel/88.});
        std::printf("B747 %s wheel %.0f: peak %.1f deg/s, measured %.1f, 60 deg in %.1f s, start %.0f alpha %.1f beta %.1f\n",t.name,t.wheel,r.peak,t.peak,r.time,r.start,r.alpha,r.beta);
        // The model has no inboard ailerons. They matter most at small wheel
        // angles, where few of the panels have left their seats.
        const double least=t.wheel>=80.?.7:.5;
        if(mode=="check")require(r.alive && !r.broken && r.peak>least*t.peak && r.peak<1.4*t.peak,
                                 std::string("roll rate of the 747, ")+t.name);
    }
    if(mode=="check"){std::printf("roll rate OK\n");return 0;}
    for(const auto id:airframe_ids()){
        const std::string name(id);
        if(argc>3 && name!=argv[3])continue;
        const auto& a=airframe(id);
        for(const bool landing:{false,true}){
            const double speed=landing?approach_speed(a,1500.):a.reference_speed;
            std::printf("%-12s %s %5.0f m/s",name.c_str(),landing?"approach":"clean   ",speed);
            for(const double brake:{0.,.5,1.}){
                const auto r=fly(root,ground,{name,0.,speed,landing?1500.:6000.,landing?1.:0.,landing,1.,brake});
                std::printf("  | brake %.1f peak %5.1f time %5.2f alpha %4.1f beta %4.1f%s",brake,r.peak,r.time,r.alpha,r.beta,r.alive&&!r.broken?"":" BROKEN");
            }
            std::printf("\n");std::fflush(stdout);
        }
    }
    return 0;
}catch(const std::exception& e){std::fprintf(stderr,"roll_rate: %s\n",e.what());return 1;}
