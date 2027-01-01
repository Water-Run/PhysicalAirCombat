// SPDX-License-Identifier: GPL-3.0-or-later
// One component at a time on several clocks, against the same program on a
// clock many times finer. The input is a given function of time, so that the
// error belongs to the component alone.
//   component_steps ROOT [HZ,HZ...]   CSV: component,quantity,hz,value
#include <aircombat/flight.hpp>
#include <aircombat/oleo.hpp>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <functional>
#include <iostream>
#include <sstream>
#include <vector>

using namespace aircombat;
namespace {
constexpr double turn=2.*std::numbers::pi;
int rate=0;
// The game stops at 720 Hz. A component alone may run finer as a reference.
void pace(){physics_hz=rate;fixed_dt=1./rate;}
void row(const char* part,const char* what,double value){std::printf("%s,%s,%d,%.12g\n",part,what,rate,value);}

// A mass comes down on tyre and strut. The load found at the start of a step
// drives the mass over that step, as in the flight model.
void strut(){
    const Oleo leg(25000.,.45,2.6e6,.55);
    double y=0.,v=3.,piston=0.,load=0.,travel=0.,peak=0.,heat=0.,late=0.;
    for(int n=0;n<rate;++n){
        const double s=leg.follow(y,piston,fixed_dt);
        const auto r=leg.at(y,s,(s-piston)*rate);
        piston=s;heat+=r.dissipation_w*fixed_dt;
        v-=r.load_n/25000.*fixed_dt;y+=v*fixed_dt; // lift carries the weight
        travel=std::max(travel,y);peak=std::max(peak,r.load_n);load=r.load_n;
        if(n+1==rate/5)late=y;
    }
    row("strut","travel_max",travel);row("strut","load_max",peak);row("strut","heat",heat);
    row("strut","travel_at_0.2",late);row("strut","load_end",load);
    // The strut by itself, its wheel pushed in along a given curve.
    piston=heat=peak=0.;
    for(int n=0;n<rate/2;++n){
        const double x=.35*.5*(1.-std::cos(turn*2.*(n+1)*fixed_dt));
        const double s=leg.follow(x,piston,fixed_dt);
        const auto r=leg.at(x,s,(s-piston)*rate);
        piston=s;heat+=r.dissipation_w*fixed_dt;peak=std::max(peak,r.load_n);
    }
    row("strut_driven","heat",heat);row("strut_driven","load_max",peak);
}
void hinge(){
    Hinge h;double most=0.,at=0.;
    for(int n=0;n<rate/2;++n){
        h.drive(.35,.5,1.2,6.,9000.,1.,1.,1500.,0.);
        most=std::max(most,std::abs(h.rate));
        if(n+1==rate/20)at=h.angle;
        if(n+1==rate/10)row("hinge","angle_at_0.1",h.angle);
    }
    row("hinge","angle_at_0.05",at);row("hinge","rate_max",most);row("hinge","angle_end",h.angle);
}
void wing(const char* id,Terrain& ground){
    Mission m;m.aircraft=id;m.weather=Weather::clear;m.seed=20;m.fuel=.75;
    m.test.kind=TestConditions::Kind::flight;m.test.height=3000.;m.test.speed=200.;
    World w("data/fdm",ground,m);
    pace();
    auto flex=w.at(0).elastic;auto f=w.at(0).flight;const auto a=w.at(0).systems.state().controls;
    const double lift=f.aero_normal_n;double peak=0.;
    for(int n=0;n<2*rate;++n){
        // The load at the start of the step, as the flight model hands it over.
        f.nz=1.+2.*std::pow(std::sin(.5*turn*std::min(1.,n*fixed_dt)),2.);f.aero_normal_n=lift*f.nz;
        flex.step(f,a);
        peak=std::max(peak,flex.state().wing[0].bend_m);
        if(n+1==3*rate/4){row(id,"bend_at_0.75",flex.state().wing[0].bend_m);row(id,"moment_at_0.75",flex.state().wing[0].root_moment_nm);}
    }
    row(id,"bend_max",peak);
    // Accessories with the same stick and lever movements.
    auto systems=w.at(0).systems;auto in=w.at(0).commands;auto g=w.at(0).flight;
    for(int n=0;n<3*rate;++n){
        const double t=n*fixed_dt;
        in.stick.pitch=t<1.?.5*std::sin(turn*t):0.;in.speed_brake=t>1.?1.:0.;in.gear_down=t>1.5;
        g.engines[0].n2=g.engines[1].n2=t<2.?80.:30.;
        systems.update(g,in);
        if(n+1==2*rate)row((std::string(id)+"_systems").c_str(),"pressure_at_2",systems.state().hydraulic[0]);
    }
    const auto& s=systems.state();const std::string name=std::string(id)+"_systems";
    row(name.c_str(),"pressure_end",s.hydraulic[0]);row(name.c_str(),"oil_end",s.reserve_l[0]);
    row(name.c_str(),"charge_end",s.charge);row(name.c_str(),"gear_end",s.controls.gear);
    row(name.c_str(),"brake_end",s.controls.speed_brake);row(name.c_str(),"elevator_end",s.controls.pitch);
}
Vec angular(const Motion& b){return b.basis.world({b.omega.x*b.inertia.x,b.omega.y*b.inertia.y,b.omega.z*b.inertia.z});}
void tumble(){
    Motion b{{24.,120.,3000.},Frame(0.,0.,0.),{200.,0.,0.},{.3,2.,.2},{2.e5,2.6e5,4.e4},18000.};
    const double before=b.kinetic_energy();const Vec spin=angular(b);
    for(int n=0;n<3*rate;++n)b.integrate(fixed_dt);
    row("tumble","energy",b.kinetic_energy()/before);
    row("tumble","spin_drift",(angular(b)-spin).length()/spin.length());
    row("tumble","nose_x",b.basis.back.x);row("tumble","nose_y",b.basis.back.y);
}
void crew(){
    Physiology p;p.tolerance=1.;
    for(int n=0;n<8*rate;++n){
        const double t=n*fixed_dt;p.update(t<5.?1.+6.5*std::sin(.5*turn*t/5.):1.);p.exposure_step(0.,0.);
        if(n+1==4*rate)row("crew","reserve_at_4",p.reserve);
    }
    row("crew","reserve_end",p.reserve);row("crew","blackout_end",p.blackout);
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain ground("data/terrain/strait.acd");
        std::printf("component,quantity,hz,value\n");
        std::stringstream list(argc>2?argv[2]:"120,240,360,480,540,720,8640");
        for(std::string hz;std::getline(list,hz,',');){
            rate=std::stoi(hz);pace();
            strut();hinge();wing("F-15C",ground);wing("B737-800",ground);tumble();crew();
        }
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
