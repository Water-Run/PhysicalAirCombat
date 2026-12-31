// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/scenery.hpp>
#include <aircombat/airfields.hpp>
#include <json.hpp>
#include <algorithm>
#include <cmath>
#include <fstream>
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
                p.alt=ground.surface(p.lat,p.lon);
                const double room=end+slope*x-p.alt;
                shallowest=std::min(shallowest,room);
                if(room<15.)fault(name+" approach meets the ground");
                // From the ground, then from the path for the top of a tower.
                for(const double lift:{0.,room}){
                    if(lift>0. && room<100.)continue;
                    auto eye=p;eye.alt+=lift;
                    scene.nearby(eye,150.,solids);
                    for(const auto& cell:solids){
                        const auto e=extent(cell,sn,cs);
                        if(e.right<-half || e.left>half || e.front<-100. || e.back>=100.)continue;
                        const double at=x-e.front;
                        if(at<=0.)continue;
                        const double above=end+slope*at-eye.alt-e.top;
                        if(above<lowest){lowest=above;where=name+" "+std::to_string(int(at))+" m out";}
                        if(above<10.)fault(name+" approach passes "+std::to_string(above)+" m over a building");
                    }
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
    // Points chosen on the map, above and short of every tall building. The
    // height is just enough for the ground, so only the building can refuse.
    const auto sites=nlohmann::json::parse(std::ifstream(root+"/city/landmarks.json")).at("sites");
    Scenery city(root+"/fdm",0,ground.city());
    int towers=0,refused=0,cleared=0;
    double spare=1.e9;
    const auto starts=[&](const Mission& m){
        try{World world(root+"/fdm",ground,m);return true;}
        catch(const std::invalid_argument&){return false;}
    };
    for(const auto& site:sites){
        const double top=site.at("top"),base=site.at("base");
        if(top-base<330.)continue;
        ++towers;
        const std::string key=site.at("key");
        const Geo tower{site.at("lat"),site.at("lon"),0.};
        for(const char* model:{"F-15C","B737-800"}){
            const auto& spec=airframe(model);
            const double reach=std::max(spec.span_m,spec.length_m)*.5+5.;
            for(int turn=0;turn<4;++turn)for(const double back:{0.,1500.}){
                const double heading=turn*90.+15.,a=heading*std::numbers::pi/180.;
                const std::string name=key+" "+model+" heading "+std::to_string(int(heading))+" from "+std::to_string(int(back))+" m";
                Mission m;m.runway=0;m.scenario=Scenario::free;m.aircraft=model;
                auto& start=m.airborne.emplace();
                start.location=offset(tower,{-back*std::sin(a),-back*std::cos(a),0.});
                start.heading=heading;start.sea_level=true;start.height=0.;
                start.height=departure(m,ground).required_m+1.;
                if(start.height>top-10.)continue; // high ground ahead decides here
                const auto open=departure(m,ground);
                const auto shut=departure(m,ground,&city);
                if(!open.allowed())fault(name+" is refused by the ground");
                if(shut.allowed() || !shut.obstructed){fault(name+" is not refused");continue;}
                if(shut.required_m<top)fault(name+" asks for less than the height of the tower");
                if(shut.first_hazard_m>back+site.at("radius").get<double>())fault(name+" reports the building too late");
                if(starts(m))fault(name+" starts all the same");
                ++refused;
                // The height offered instead has to work, and to clear the roofs.
                start.height=shut.required_m+.01;
                const auto next=departure(m,ground,&city);
                if(!next.allowed() || !starts(m)){fault(name+" is refused at the height offered");continue;}
                ++cleared;
                for(double x=0.;x<=back+400.;x+=100.){
                    const auto p=offset(next.point,{x*std::sin(a),x*std::cos(a),0.});
                    city.nearby(p,150.,solids);
                    for(const auto& cell:solids){
                        const auto e=extent(cell,std::sin(a),std::cos(a));
                        if(e.right<-reach || e.left>reach || e.front<-50. || e.back>50.)continue;
                        spare=std::min(spare,-e.top);
                    }
                }
            }
        }
    }
    if(towers<5 || refused<2*towers)fault("too few tall buildings were tried");
    if(spare<5.)fault("a start at the height offered passes "+std::to_string(spare)+" m over a roof");
    // The leader passes beside the tower and the wingman would fly into it.
    {
        const auto& site=*std::find_if(sites.begin(),sites.end(),[](const auto& v){return v.at("key")=="shenzhen_pingan";});
        Mission m;m.runway=0;m.scenario=Scenario::formation;m.aircraft=m.wingman=m.opponent="F-15C";
        auto& start=m.airborne.emplace();
        start.location=offset({site.at("lat"),site.at("lon"),0.},{-147.,-1500.,0.});
        start.heading=0.;start.sea_level=true;start.height=450.;
        const auto first=departure(m,ground,&city);
        if(!first.allowed())fault("leader beside the tower is refused");
        if(starts(m))fault("wingman starts towards the tower");
        start.height=750.;
        if(!starts(m))fault("formation above the tower is refused");
    }
    std::cout<<towers<<" tall buildings, "<<refused<<" map starts refused, "<<cleared
             <<" accepted at the height offered, "<<spare<<" m over the roofs\n";
    std::cout<<fields.size()<<" runways, lowest approach "<<lowest<<" m over a building at "<<where
             <<", "<<shallowest<<" m over the ground, faults "<<faults<<'\n';
    return faults?1:0;
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
