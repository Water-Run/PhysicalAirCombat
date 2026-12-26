// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flex.hpp>
#include <aircombat/systems.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok, const char* msg) { if(!ok)throw std::runtime_error(msg); }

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
    try {for(const char* id: {"F-20","MiG-29A","F-5E"})run(id);}
    catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
