// SPDX-License-Identifier: GPL-3.0-or-later
// What stands beside every runway, and what passes over it.
#include <aircombat/airfields.hpp>
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/motion.hpp>
#include <aircombat/scenery.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <string>
using namespace aircombat;

namespace {
void check(bool cond,const std::string& reason){
    if(!cond)throw std::runtime_error(reason);
}
// The distance signs are 1.47 m high. FAA AC 150/5340-18G, table 2-1, puts a
// size 4 sign no higher than 1.52 m and its near side 15 to 22.5 m from the
// edge of the pavement. Paragraph 2.5 wants 0.3 m below every aircraft that
// has its wheels on that edge.
constexpr double nearest=15.,farthest=22.5,highest=1.52,spare=.3;
// Beyond the standard: the same with the wheels this far off the pavement.
constexpr double wander=3.;

// Lowest skin between two distances outside the outer tyre, above the ground.
double lowest(const Airframe& a,double from,double to){
    double tyre=a.main_y_m;
    for(int i=1;i<a.leg_count;++i)if(const auto* leg=gear_leg(a.id,i))
        tyre=std::max(tyre,std::abs(leg->axle.x)+.5*(leg->transverse_count-1)*leg->spacing+.5*leg->width);
    const Structure structure(a);
    double low=1.e9;
    for(const auto& cell:collision_skin(structure,FlightState{},1.))
        for(int i=0;i<8;++i)for(int j=0;j<i;++j){
            // Between any two corners, as a wing panel is wider than a sign.
            const Vec p=cell.point[i],q=cell.point[j];
            for(int k=0;k<=16;++k){
                const Vec v=p+(q-p)*(k/16.);
                const double out=std::abs(v.x)-tyre;
                if(out>=from && out<=to)low=std::min(low,v.y+a.gear_height_m);
            }
        }
    return low;
}
}

int main(){
    try{
        double inner=1.e9,outer=0.,top=0.;
        int signs=0;
        for(const auto& r:runways()){
            const Frame heading(r.heading_deg,0.,0.);
            const std::string name=std::string(r.airport)+"-"+std::string(r.number);
            for(const auto& piece:Scenery::airport(r)){
                if(piece.bounds.part!=int(SolidKind::sign))continue;
                double lo=1.e9,hi=-1.e9,up=-1.e9,along=0.;
                for(const auto& corner:piece.point){
                    const Vec p=heading.body(corner);
                    along-=.125*p.z;
                    lo=std::min(lo,p.x);hi=std::max(hi,p.x);up=std::max(up,p.y);
                }
                // The training yard's barrier stands off the end, not beside it.
                if(along<0. || along>r.length_m)continue;
                const double gap=std::max(lo,-hi)-.5*r.width_m;
                check(gap>=nearest && gap<=farthest,name+": sign at "+std::to_string(gap)+" m");
                check(up<=highest,name+": sign too high");
                inner=std::min(inner,gap);outer=std::max(outer,gap+hi-lo);top=std::max(top,up);++signs;
            }
        }
        check(signs==5*int(runways().size()),"a runway without its signs");
        std::string closest;double least=1.e9;
        for(const auto id:airframe_ids()){
            const double low=lowest(airframe(id),inner-wander,outer);
            check(low>=top+spare,std::string(id)+": only "+std::to_string(low)+" m above a sign");
            if(low<least){least=low;closest=id;}
        }
        // Control: the former place, 7 m out, is swept by outboard engines.
        check(lowest(airframe("B747-400"),6.96,11.05)<top+spare,"the check cannot see an engine");
        std::cout<<signs<<" signs "<<inner<<" m out, "<<top<<" m high, least clearance "<<least-top<<" m below "<<closest<<'\n';
    }catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}
}
