// SPDX-License-Identifier: GPL-3.0-or-later
// A nick that takes about one percent of a lifting surface may change its load
// by about as much. Two copies of the same flight run side by side, one of them
// is nicked, and both advance one step.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <json.hpp>
#include <stdexcept>
#include <string>

using namespace aircombat;
namespace {
constexpr std::array surfaces{int(StabL),int(StabR),int(FinL),int(FinR),int(RootL),int(RootR),int(WingL),int(WingR)};
struct Reading {
    std::array<Vec,part_count> air{};
    double roll=0.,force=0.,health=1.;
    std::array<bool,part_count> active{};
};
// Part -1 leaves the aircraft whole.
Reading sample(Terrain& terrain,const std::string& id,int part){
    Mission m;
    m.aircraft=id;m.physics_hz=480;m.weather=Weather::clear;m.fuel=.6;m.loadout=3;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    m.test={TestConditions::Kind::flight,3000.,id=="An-22"?150.:190.,0.,0.,3.};
    m.test.power=.74;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);auto& s=a.structure;
    a.input.touch.pitch=.2;a.input.touch.roll=.4;a.input.touch.yaw=.2;
    w.advance(96);
    Reading r;
    if(part>=0){
        const auto& p=s.part(part);
        const auto h=p.half;
        const bool fin=part==FinL || part==FinR;
        s.crush(part,p.center+Vec{fin?.65*h.x:0.,fin?0.:.65*h.y,-.25*h.z},{},.2,
                .004*section_material(s.spec(),part).specific_work()*p.mass*s.compressive_fraction(part));
    }
    w.step();
    const auto& f=a.flight;
    for(int k:surfaces){r.air[k]=s.part(k).air_force;r.active[k]=s.part(k).active;}
    r.roll=f.aero_roll_nm/a.spec.span_m;
    r.force=f.qbar_pa*a.spec.area_m2;
    if(part>=0)r.health=s.section_health(part);
    return r;
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        std::ifstream file("data/fleet.json");
        const auto fleet=nlohmann::json::parse(file);
        int faults=0,cases=0;
        for(const auto& [id,entry]:fleet.items()){
          const auto whole=sample(terrain,id,-1);
          for(int part:{int(StabL),int(FinL),int(RootL),int(WingL)}){
            if(!whole.active[part])continue;
            const auto cut=sample(terrain,id,part);
            ++cases;
            double jump=0.;int at=-1;
            for(int k:surfaces){
                const double d=(cut.air[k]-whole.air[k]).length()/whole.force;
                if(d>jump){jump=d;at=k;}
            }
            const double turn=std::abs(cut.roll-whole.roll)/whole.force;
            // Bounds follow the material taken away and the load it carried.
            // The .05 qS term covers a surface that happens to be unloaded.
            // The fixed parts allow for whole material cells and for the edge
            // strip, whose area falls faster than the health of the module.
            const double lost=1.-cut.health;
            const double carried=std::max(whole.air[part].length(),cut.air[part].length())/whole.force+.05;
            const int other=part+(part==WingL || part==RootL || part==StabL?1:0);
            const double far=other==part?0.:(cut.air[other]-whole.air[other]).length()/whole.force;
            const double limit=2.*lost*carried+.001;
            const bool ok=lost>0. && lost<.15 && jump<limit && turn<lost*carried+.0003 && far<.4*lost*carried+.0003;
            if(!ok)++faults;
            std::cout<<(ok?"":"FAIL ")<<id<<" part "<<part<<", lost "<<lost<<", load change "<<jump<<" qS on part "<<at
                     <<" of "<<limit<<", far side "<<far<<", roll "<<turn<<" qSb\n";
          }
        }
        std::cout<<cases<<" nicks, "<<faults<<" faults\n";
        return faults?1:0;
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
