// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/scenery.hpp>
#include <aircombat/airfields.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <limits>
#include <string>

// Every place where a mission puts an aircraft or a target, on every runway,
// against the solids that stop an aircraft in flight.
namespace {
using namespace aircombat;

struct Extent { double back,front,left,right,top; };

// Bounds of one convex solid along and across the runway.
Extent extent(const SkinCell& cell,double sn,double cs){
    Extent e{1.e9,-1.e9,1.e9,-1.e9,-1.e9};
    for(const auto& v:cell.point){
        const double along=v.x*sn-v.z*cs,across=v.x*cs+v.z*sn;
        e.back=std::min(e.back,along);e.front=std::max(e.front,along);
        e.left=std::min(e.left,across);e.right=std::max(e.right,across);
        e.top=std::max(e.top,double(v.y));
    }
    return e;
}
}

int main(int argc,char** argv)try{
    const std::string root=argc>1?argv[1]:"data";
    Terrain ground(root+"/terrain/strait.acd");
    std::vector<SkinCell> solids;
    int faults=0;
    const auto fault=[&](const std::string& text){++faults;std::cout<<"FAULT "<<text<<'\n';};
    // Room for the widest and longest aircraft on the map.
    constexpr double half=35.;
    double lowest=1.e9,shallowest=1.e9;
    std::string where;
    const auto fields=runways();
    for(int i=0;i<int(fields.size());++i){
        const auto& runway=fields[i];
        const std::string name=std::string(runway.airport)+" "+std::string(runway.number);
        Scenery scene(root+"/fdm",i,ground.city());
        const double course=runway.heading_deg*std::numbers::pi/180.,sn=std::sin(course),cs=std::cos(course);
        const auto around=[&](Geo& p,double range){
            p.alt=ground.surface(p.lat,p.lon);
            scene.nearby(p,range,solids);
        };
        // Cold start and line-up, eight aircraft in trail.
        for(int slot=0;slot<8;++slot){
            auto p=runway.point(150.+slot*62.);
            around(p,60.);
            if(std::abs(p.alt-runway.threshold.alt)>.11)fault(name+" ground start is not level");
            for(const auto& cell:solids){
                const auto e=extent(cell,sn,cs);
                if(e.front<-half || e.back>half || e.right<-half || e.left>half)continue;
                // Low edge lights may stand under a wing, not in the wheel track.
                if(e.top>1.5 || (e.top>.05 && e.right>-8. && e.left<8.))fault(name+" ground start "+std::to_string(slot));
            }
        }
        // Approach from the nearest, the usual and the farthest start.
        for(const double distance:{1800.,6800.,18000.}){
            Mission m;m.runway=i;m.scenario=Scenario::approach;m.final_distance_m=distance;
            const auto start=departure(m,ground,&scene);
            const double end=runway.threshold.alt+15.,slope=(start.point.alt-end)/distance;
            for(double x=100.;x<distance;x+=200.){
                auto p=runway.point(-x);
                around(p,150.);
                const double room=end+slope*x-p.alt;
                shallowest=std::min(shallowest,room);
                if(room<15.)fault(name+" approach meets the ground");
                for(const auto& cell:solids){
                    const auto e=extent(cell,sn,cs);
                    if(e.right<-half || e.left>half || e.front<-100. || e.back>=100.)continue;
                    const double at=x-e.front;
                    if(at<=0.)continue;
                    const double above=end+slope*at-p.alt-e.top;
                    if(above<lowest){lowest=above;where=name+" "+std::to_string(int(at))+" m out";}
                    if(above<10.)fault(name+" approach passes "+std::to_string(above)+" m over a building");
                }
            }
        }
        // Air starts of up to eight players. The standard height is far above
        // any building, so only the ground can come close.
        for(int slot=0;slot<8;++slot){
            const auto p=runway.point(4600.-slot*516.,(slot%2?1.:-1.)*slot*171.);
            if(runway.threshold.alt+2410.+slot*76.<ground.surface(p.lat,p.lon)+700.)fault(name+" air start "+std::to_string(slot));
        }
        // The target of the bombing range stands in the open.
        Mission range;range.runway=i;range.scenario=Scenario::range;
        World world(root+"/fdm",ground,range);
        auto target=world.practice;
        around(target,10.);
        if(!solids.empty())fault(name+" range target stands in a building");
        const auto offset=runway.position(target);
        if(std::abs(offset.north-12700.)>1. || std::abs(offset.east+460.)>650.)fault(name+" range target moved too far");
    }
    std::cout<<fields.size()<<" runways, lowest approach "<<lowest<<" m over a building at "<<where
             <<", "<<shallowest<<" m over the ground, faults "<<faults<<'\n';
    return faults?1:0;
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
