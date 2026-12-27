// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <cmath>
#include <filesystem>
#include <iostream>
using namespace aircombat;

int main(int argc,char** argv){
    if(argc!=2)return 1;
    std::filesystem::current_path(argv[1]);
    for(int rate:{360,480,720}){
    set_physics_hz(rate);
    Terrain ground("data/terrain/strait.acd");
    bool ok=true;
    for(const auto id:{"F-15C","J-7G","F-20","MiG-29A","B737-800","F-5A","J-12"}){
        Mission m;m.aircraft=id;m.physics_hz=rate;m.weather=Weather::clear;
        if(std::string_view(id)=="F-15C")m.scenario=Scenario::approach;
        else m.scenario=Scenario::free;
        if(!airframe(id).player){
            m.test.kind=TestConditions::Kind::flight;m.test.height=1800.;
            m.test.speed=175.;m.test.sink=0.;
        }
        World world("data/fdm",ground,m);
        auto& a=world.at(0);
        double last[2]{},step[2]{},peak=0.,jerk=0.;
        for(int i=0;i<3*rate;++i){
            world.step();
            for(int side=0;side<2;++side){
                const double y=a.structure.wing_state(side).edge.back().front.y*1000.;
                const double delta=y-last[side];
                if(!std::isfinite(y))return 1;
                // Allow the initial load to build. A change in the rate of
                // the constraint solver must not cause sustained chatter.
                if(i>=rate){
                    peak=std::max(peak,std::abs(delta));
                    jerk+=(delta-step[side])*(delta-step[side]);
                }
                last[side]=y;step[side]=delta;
            }
        }
        const auto rms=std::sqrt(jerk/(4.*rate));
        std::cout<<rate<<" Hz "<<id<<" max tip step "<<peak<<" mm, rms second difference "<<rms<<" mm\n";
        ok&=peak<2. && rms<.2 && a.structure.integrity()>.99;
    }
    if(!ok)return 1;
    }
    return 0;
}
