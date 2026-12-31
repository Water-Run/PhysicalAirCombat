// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flex.hpp>
#include <aircombat/structure.hpp>
#include <aircombat/systems.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok, const char* msg) { if(!ok)throw std::runtime_error(msg); }

void wing_box(){
    const auto& spec=airframe("Su-15TM");
    const auto& root=spec.plan.ribs[0];
    const double span=spec.plan.ribs[spec.plan.count-1].span-root.span;
    const auto alloy=section_material(spec,RootL);
    auto measure=[&](double g,double fuel,double lift_scale){
        FlightState f;
        f.mass_kg=spec.dry_mass+.75*spec.fuel_capacity_kg;
        f.tanks_kg={fuel,fuel,0.};
        f.nz=g;
        f.aero_normal_n=lift_scale*g*f.mass_kg*gravity;
        ElasticAirframe model(spec);
        model.equilibrate(f,{});
        return model.state().wing[0];
    };
    const auto level=measure(1.,0.,1.);
    const auto loaded=measure(3.,0.,1.);
    const auto idle=measure(1.,0.,0.);
    const auto wet=measure(1.,fuel_tanks(spec).tank[0].share*spec.fuel_capacity_kg,0.);
    const auto reverse=measure(-1.,0.,1.);
    const auto strain=[&](const WingFlex& w){return 1.5*.79*root.depth*w.bend_m/(span*span);};
    const double design=ElasticAirframe::design_moment(spec);
    check(std::abs(level.root_moment_nm*spec.limit_g-design)<1.e-5,"lift moment changed with calibration");
    check(level.bend_m>0. && strain(level)*alloy.young<alloy.yield,"level flight yielded an intact box");
    check(std::abs(loaded.bend_m-3.*level.bend_m)<1.e-7,"pre-yield displacement saturated");
    check(std::abs(reverse.bend_m+level.bend_m)<1.e-7,"linear response to reversed moment");
    check(wet.bend_m<idle.bend_m && idle.bend_m<0.,"weight-only sag");
    std::cout<<"Su-15TM static 1 g / 3 g deflection "<<level.bend_m<<" / "<<loaded.bend_m
             <<" m, cap strain "<<strain(level)<<", static fuel increment "<<wet.bend_m-idle.bend_m<<" m\n";
}

void liner(){
    const auto& spec=airframe("B737-800");
    const auto& tip=spec.plan.ribs[spec.plan.count-1];
    const double fuel=fuel_tanks(spec).tank[0].share*spec.fuel_capacity_kg;
    struct Sample {double bend,engine,height;};
    auto result=[&](double wing_kg,double total,double normal,bool release){
        FlightState f;
        f.nz=1.;f.tanks_kg={wing_kg,wing_kg,0.};
        f.mass_kg=total;f.aero_normal_n=normal;
        Structure frame(spec);
        Actuators a;
        if(release){
            frame.hit(MotorL,{frame.part(MotorL).center,{0.,-1.,0.},2.,false,1.4});
            for(int i=0;i<24 && !frame.part(MotorL).detached;i++)frame.update(f,{},{});
            check(frame.part(MotorL).detached && !frame.part(MotorR).detached,"asymmetric pod fixture");
        }
        frame.aerodynamics(f,{},{},a,{},0.);
        ElasticAirframe elastic(spec);
        for(int i=0;i<12*480;i++)elastic.step(f,a);
        const auto& state=elastic.state();
        const double d=state.wing[0].bend_m-state.wing[0].second_m;
        if(!release)check(std::abs(d-state.wing[1].bend_m+state.wing[1].second_m)<1.e-6,"symmetric 737 twist");
        else check(state.wing[0].root_moment_nm>state.wing[1].root_moment_nm,"released pod still loading wing");
        const auto& nacelle=frame.part(MotorR);
        const double datum=spec.gear_height_m-spec.static_compression(total);
        return Sample{d,datum+nacelle.center.y-nacelle.half.y,datum+tip.height+d};
    };
    set_physics_hz(480);
    auto empty=result(0.,spec.dry_mass,0.,false);
    auto full=result(fuel,79242.,0.,false);
    auto loose=result(fuel,79242.,0.,true);
    // D and E of Boeing D6-58325-7, sec 2.3.2. Use the winglet base,
    // not the upturned tip. MTW is a fixture mass, not a payload preset.
    constexpr double tolerance=3.*.0254;
    check(std::abs(empty.height-3.91)<tolerance && std::abs(full.height-3.66)<tolerance,"reference wing ground clearance");
    check(std::abs(empty.engine-.64)<tolerance && std::abs(full.engine-.48)<tolerance,"reference nacelle ground clearance");
    check(full.bend<empty.bend && loose.bend>full.bend,"fuel or nacelle load path");
    const auto flight_mass=spec.dry_mass+spec.fuel_capacity_kg;
    const auto level=result(fuel,flight_mass,flight_mass*9.80665,false);
    const auto gust=result(fuel,flight_mass,flight_mass*9.80665*1.25,false);
    check(0.<level.bend && gust.bend>level.bend,"airborne bend direction");
    std::cout<<"B737-800 D "<<empty.engine<<" / "<<full.engine<<" E "<<empty.height<<" / "<<full.height
             <<" ground travel "<<full.bend-empty.bend<<" m, level "<<level.bend<<" m, 1.25 lift "<<gust.bend<<" m\n";
}
void run(const char* id) {
    const Airframe& spec=airframe(id);
    Start cruise;
    cruise.aircraft=id;
    const auto trimmed=Dynamics::trim("data/fdm",cruise);
    check(trimmed.has_value(),"trim");
    Dynamics fd("data/fdm",*trimmed);
    Systems sys(*trimmed);
    auto cmd=Systems::initial(*trimmed);
    ElasticAirframe flex(spec);
    const auto& l=flex.state().wing[0];
    const auto& r=flex.state().wing[1];
    const auto& s=fd.state();
    for (int i=0;i<480;i++){
        auto a=sys.update(s,cmd);
        flex.couple(a.aero);
        flex.step(fd.step(a,0),a);
    }
    const double level=l.bend_m;
    check(level>.01 && level<.08 && std::abs(level-r.bend_m)<.001 && l.twist_rad<0,"steady symmetric lift");
    double gustPeak=level;
    for (int i=0;i<60;i++) {
        auto a=sys.update(s,cmd);
        a.gust_up=6.*std::sin(i*.10471975512);
        flex.step(fd.step(a,0),a);
        gustPeak=std::max(gustPeak,l.bend_m);
    }
    check(gustPeak>1.06*level,"gust response");
    FlightState f=s;
    f.aero_normal_n=s.mass_kg*9.81*6.0;
    f.aero_roll_nm=0;
    f.nz=6;
    Actuators a;
    for(int j=0;j<240;++j)flex.step(f,a);
    const double high=l.bend_m;
    check(high>level*5 && high<.4,"flex under positive load");
    f.aero_roll_nm=50000;
    a.right_store_kg=200;
    for(int j=0;j<240;++j)flex.step(f,a);
    check(l.bend_m>r.bend_m && l.root_moment_nm>r.root_moment_nm,"asymmetric roll and stores");
    f.aero_normal_n=f.aero_roll_nm=0;
    f.nz=1.;
    a.right_store_kg=0;
    bool overshoot=false;
    for(int j=0;j<720;++j){
        flex.step(f,a);
        if (j<60 && l.bend_m<-.01) overshoot=true;
    }
    check(overshoot && l.bend_m<0 && std::abs(l.bend_m-r.bend_m)<1.e-4 && std::abs(l.bend_m)<.012,
          "damped return to ground sag");
    std::cout<<id<<" 1g="<<level<<" gust peak="<<gustPeak<<" 6g="<<high<<" unloaded="<<l.bend_m<<'\n';
}
}

int main(int argc, char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    try {for(const char* id: {"F-20","MiG-29A","F-5E"})run(id);liner();wing_box();}
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
