// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <aircombat/structure.hpp>
#include <json.hpp>
#include <algorithm>
#include <cmath>
#include <fstream>
#include <iostream>
#include <numbers>
#include <string>
#include <vector>

// The dorsal speed brake of the F-15C against its drawn shape. The contact
// solids and the model take the crown from data/shells/F-15C.json.
//
//   brake_panel DATA          check the rear edge just off its seat, half open and open
//   brake_panel DATA --list   write the rear edge for tools/brake_contact.py
namespace {
using namespace aircombat;

// The rear edge of the panel, left to right, from the solids that the brake
// adds as soon as it leaves its seat. Shut, the hull skin stands in for it.
std::vector<Vec> rear_edge(const Airframe& spec,double brake){
    Structure body(spec),shut(spec);
    SystemsState s{};
    shut.update({},s,{});
    const auto base=collision_skin(shut,{},0.);
    std::vector<Vec> out;
    s.controls.speed_brake=brake;
    body.update({},s,{});
    const auto cells=collision_skin(body,{},0.);
    const auto same=[](const SkinCell& a,const SkinCell& b){
        for(int i=0;i<8;++i)if((a.point[i]-b.point[i]).length()>1.e-9)return false;
        return true;
    };
    std::size_t first=0;
    while(first<base.size() && same(cells[first],base[first]))++first;
    if(cells.size()!=base.size()+24)return out;
    // Spans of six rows. Bit 0 runs across, bit 1 up, bit 2 back.
    for(int span=0;span<4;++span){
        const auto& last=cells[first+span*6+5];
        if(!span)out.push_back(last.point[6]);
        out.push_back(last.point[7]);
    }
    return out;
}
}

int main(int argc,char** argv)try{
    const std::string root=argc>1?argv[1]:"data";
    const bool list=argc>2 && std::string(argv[2])=="--list";
    const auto shape=nlohmann::json::parse(std::ifstream(root+"/shells/F-15C.json"))["dorsal"];
    const double length=shape["length"],travel=shape["travel"],fall=shape["fall"];
    const Vec hinge{shape["hinge"][0],shape["hinge"][1],shape["hinge"][2]};
    const auto& spec=airframe("F-15C");
    int faults=0;
    for(const double brake:{.002,.5,1.}){
        const auto edge=rear_edge(spec,brake);
        if(edge.size()!=5){std::cout<<"FAULT no rear edge at "<<brake<<'\n';++faults;continue;}
        double worst=0.;
        for(const auto& p:edge){
            if(list)std::cout<<"EDGE "<<brake<<' '<<p.x<<' '<<p.y<<' '<<p.z<<'\n';
            // The sine of the sag is zero at the rear edge.
            const double y=.052-fall-(.445-.096)*p.x*p.x,a=travel*brake;
            const Vec drawn=hinge+Vec{p.x,y*std::cos(a)+length*std::sin(a),length*std::cos(a)-y*std::sin(a)};
            worst=std::max(worst,(p-drawn).length());
        }
        std::cout<<"brake "<<brake<<": rear edge "<<worst*1000.<<" mm from the drawn panel\n";
        if(worst>.02){std::cout<<"FAULT contact is off the panel\n";++faults;}
    }
    return faults?1:0;
}catch(const std::exception& error){
    std::cerr<<error.what()<<'\n';
    return 2;
}
