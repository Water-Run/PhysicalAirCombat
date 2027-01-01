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
    double y=0.,v=3.,piston=0.,load=0.,travel=0.,peak=0.,heat=0.,late=0.,before=0.;
    for(int n=0;n<rate;++n){
        const auto s=leg.advance(before,y,piston,fixed_dt);
        const auto r=leg.at(y,s.position_m,s.speed_mps);
        piston=s.position_m;before=y;heat+=r.dissipation_w*fixed_dt;
        v-=r.load_n/25000.*fixed_dt;y+=v*fixed_dt; // lift carries the weight
        travel=std::max(travel,y);peak=std::max(peak,r.load_n);load=r.load_n;
        if(n+1==rate/5)late=y;
    }
    row("strut","travel_max",travel);row("strut","load_max",peak);row("strut","heat",heat);
    row("strut","travel_at_0.2",late);row("strut","load_end",load);
    // The strut by itself, its wheel pushed in along a given curve.
    piston=heat=peak=before=late=0.;
    for(int n=0;n<rate/2;++n){
        const double x=.35*.5*(1.-std::cos(turn*2.*(n+1)*fixed_dt));
        const auto s=leg.advance(before,x,piston,fixed_dt);
        const auto r=leg.at(x,s.position_m,s.speed_mps);
        const double now=leg.at(std::max(x,1.e-9),s.position_m,s.speed_mps).dissipation_w;
        piston=s.position_m;before=x;heat+=.5*(late+now)*fixed_dt;late=now;peak=std::max(peak,r.load_n);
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
// One pylon strikes an immovable stop with the mass of an aircraft behind it.
// Its lugs have a strength and a stroke, so the work that shears them and the
// speed they can stop belong to the metal and not to the length of a step.
void lug(){
    const auto& spec=airframe("F-15C");
    constexpr double mass=15000.;
    constexpr int id=Pylon0+2;
    Structure whole(spec);whole.station(2,84.);
    const auto blow=[&](double speed,double& work,double& stroke){
        Structure s=whole;
        const auto at=s.part(id).center;
        double v=speed;work=stroke=0.;
        while(v>1.e-3 && stroke<1.){
            Structure::Bearing carried;
            const Vec demand{0.,mass*v*rate,0.}; // stops the mass in this step
            const double before=v;
            v-=s.contact_limit(id,at,demand,carried,1./mass,fixed_dt)*v;
            stroke+=.5*(before+v)*fixed_dt;
            work+=.5*mass*(before*before-v*v);
            if(s.part(id).detached)return true;
        }
        return false;
    };
    double work=0.,stroke=0.;
    row("lug","parts_at_5mps",blow(5.,work,stroke));row("lug","work_j",work);row("lug","stroke_mm",1000.*stroke);
    double low=0.,high=20.;
    for(int k=0;k<24;++k){const double mid=.5*(low+high);if(blow(mid,work,stroke))high=mid;else low=mid;}
    row("lug","least_speed_mps",high);
    row("lug","strength_n",whole.station_strength(2));
}
// A section opened by blows, then pushed sideways for a single step. Bisect
// for the push that parts it, and give the change of speed that it makes.
void section(const char* name,int part,Terrain& ground){
    Mission m;m.aircraft="F-15C";m.weather=Weather::clear;m.seed=20;m.fuel=.75;
    m.test.kind=TestConditions::Kind::flight;m.test.height=3000.;m.test.speed=200.;
    World w("data/fdm",ground,m);
    pace();
    auto f=w.at(0).flight;const auto flex=w.at(0).elastic.state();const auto& systems=w.at(0).systems.state();
    f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;f.angular_accel={};f.acceleration={0.,gravity,0.};f.nz=1.;f.wow=false;
    Structure torn=w.at(0).structure;
    const auto box=torn.part(part);
    for(int k=0;k<4;++k)torn.crush(part,box.center-Vec{0.,box.half.y,0.},{},.45,3.e5);
    for(int n=0;n<rate/10;++n)torn.update(f,systems,flex);
    const double mass=torn.part(part).mass;
    row(name,"mass_kg",mass);
    const auto parts=[&](double push){
        Structure now=torn;auto g=f;g.acceleration.x=push;
        now.update(g,systems,flex);
        return now.part(part).detached || now.part(part).mass<.95*mass;
    };
    double low=0.,high=1.e5;
    if(!parts(high)){row(name,"never_parts",1.);return;}
    for(int k=0;k<20;++k){const double mid=.5*(low+high);if(parts(mid))high=mid;else low=mid;}
    row(name,"parts_at_g",high/gravity);row(name,"parts_at_mps",high*fixed_dt);
}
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
            lug();section("torn_tail",Tail,ground);section("torn_nose",Nose,ground);
        }
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
