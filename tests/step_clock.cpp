// SPDX-License-Identifier: GPL-3.0-or-later
// Independent position and elapsed-time checks. The optional longer
// comparison prints the actual failure modes, including disagreements.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string_view>

using namespace aircombat;
namespace {
void check(bool pass,const char* note){if(!pass)throw std::runtime_error(note);}
constexpr int clocks[]{30,60,120,240,360,480,540,720};

Mission crossing(int hz,double offset,double lead){
    Mission m;
    m.aircraft="F-15C";m.loadout=3;m.weather=Weather::clear;
    m.physics_hz=hz;m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.crossing=true;
    t.height=1250.;t.speed=230.;t.sink=0.;t.pitch=1.;t.offset=offset;
    t.peer=TestConditions::Peer{"J-12",276.,0.,90.,0.,1.,lead};
    return m;
}

// Independently convert both geodetic points to Cartesian WGS84 and
// project the chord back into the local frame of the first aircraft.
Vec tangent(Geo from,Geo to){
    auto ecef=[](Geo p){
        constexpr double a=6378137.,f=1./298.257223563,e=f*(2.-f);
        const double lat=p.lat*radians,lon=p.lon*radians;
        const double s=std::sin(lat),c=std::cos(lat);
        const double n=a/std::sqrt(1.-e*s*s);
        return Vec{(n+p.alt)*c*std::cos(lon),(n+p.alt)*c*std::sin(lon),
                   (n*(1.-e)+p.alt)*s};
    };
    const auto delta=ecef(to)-ecef(from);
    const double phi=from.lat*radians,lambda=from.lon*radians;
    const Vec east{-std::sin(lambda),std::cos(lambda),0.};
    const Vec up{std::cos(phi)*std::cos(lambda),std::cos(phi)*std::sin(lambda),std::sin(phi)};
    const auto north=up.cross(east);
    return {delta.dot(east),delta.dot(up),-delta.dot(north)};
}

void initial_pose(Terrain& terrain,int hz){
    auto m=crossing(hz,8.,1.);
    m.test.height=11000.;
    World w("data/fdm",terrain,m);
    const auto& a=w.at(0);
    const auto& b=w.at(1);
    const auto reference=Frame(a.initial.heading_deg,0.,0.).world(m.test.path(a.spec).start);
    const auto offset=tangent(a.geo(),b.geo());
    const double placement_error=std::hypot(offset.x-reference.x,offset.z-reference.z);
    check(placement_error<.015,"high-altitude displacement used surface distance");
    for(const auto* slot:{&a,&b}){
        const auto& s=slot->initial;
        const auto drift=Vec::between({s.latitude_deg,s.longitude_deg,s.altitude_m},slot->geo());
        check(std::hypot(drift.x,drift.z)<1.e-5 && std::abs(slot->flight.tas_mps-s.tas_mps)<1.e-7 &&
              std::abs(slot->flight.climb_mps-s.climb_mps)<1.e-7,
              "airborne initialization travelled before the first input");
        check(std::abs(slot->flight.fuel_kg-s.fuel*slot->spec.fuel_capacity_kg)<.001,
              "airborne initialization consumed fuel");
    }
    w.step();
    const double elapsed=1./hz;
    check(w.tick==1 && std::abs(w.time()-elapsed)<1.e-12 && std::abs(fixed_dt-elapsed)<1.e-12,
          "local integration escaped the parent clock");
    for(const auto* slot:{&a,&b}){
        check(std::abs(slot->life-elapsed)<1.e-12 && slot->last_collision<0,
              "approach prediction caused contact or double integration");
    }
    const auto samples=a.systems.state().supply_samples;
    if(hz<720)check(samples>1,"rapid approach did not resolve the trajectory");
    m.test.offset=60.;
    World clear("data/fdm",terrain,m);
    clear.step();
    check(clear.at(0).systems.state().supply_samples==1,"clear flight charged for an unrelated contact");
    std::cout<<hz<<" Hz, position error "<<placement_error<<" m, approach samples "<<samples<<'\n';
}

// An input inside a step cuts it in two. What is taken from the steps before,
// the extrapolation of the flight model and the speed of a bending wing, has
// to know how long they were. What remains is the first-order error of the
// mean step, which two whole steps measure, and no more than a quarter of it
// on top. Parts of more than 3 to 1 are left out: there the flight model
// limits how far it trusts the shorter one.
void cut_by_inputs(Terrain& terrain){
    for(const char* id:{"F-15C","B737-800"}){
        const auto height=[&](int hz,double at){
            auto m=crossing(hz,4000.,1.);
            m.aircraft=id;
            World w("data/fdm",terrain,m);
            for(int k=0;k<hz*9/10;++k){
                if(at>0.)w.schedule(0,"nav_lights",k%2,at);
                w.step();
            }
            return w.at(0).flight.altitude_m;
        };
        for(int hz:{120,540}){
            const double whole=height(hz,0.),fine=height(720,0.);
            for(double at:{.25,.5,.75}){
                const double mean=(at*at+(1.-at)*(1.-at))/hz;
                const double expected=fine+(whole-fine)*(mean-1./720.)/(1./hz-1./720.);
                const double error=height(hz,at)-expected;
                std::cout<<id<<", "<<hz<<" Hz cut at "<<at<<": "<<error<<" m, whole step "<<whole-fine<<" m\n";
                check(std::abs(error)<.25*std::abs(whole-fine)+.001,"an input inside a step altered the climb");
            }
        }
    }
}

// An aircraft that is only passed, and not touched, must fly as if it were
// alone. The approach refines the step to at least 720 Hz, so the reference
// is a lone flight at that rate. A refined step may not alter the trajectory.
struct Climb {double own,peer;int samples;};
Climb climb(Terrain& terrain,int hz,double offset){
    auto m=crossing(hz,offset,1.);
    m.test.peer->aircraft="B737-800";
    World w("data/fdm",terrain,m);
    const double own=w.at(0).flight.altitude_m,peer=w.at(1).flight.altitude_m;
    int samples=0;
    for(int k=0;k<hz*9/10;++k){
        w.step();
        samples=std::max(samples,int(w.at(0).systems.state().supply_samples));
    }
    check(w.at(0).last_collision<0 && w.at(1).last_collision<0,"passing aircraft touched");
    return {w.at(0).flight.altitude_m-own,w.at(1).flight.altitude_m-peer,samples};
}
void passed_by(Terrain& terrain){
    const auto alone=climb(terrain,720,4000.),coarse=climb(terrain,540,4000.);
    check(alone.samples==1 && coarse.samples==1,"lone flight charged for an unrelated contact");
    // The refined step is shorter than the reference where the outer rate does
    // not divide 720. Two lone flights give the first-order error of the step.
    const auto expected=[&](double fine,double rough,int rate){
        return fine+(rough-fine)*(1./rate-1./720.)/(1./540.-1./720.);
    };
    for(int hz:{240,360,480,540,600,660,720}){
        const auto near=climb(terrain,hz,30.);
        const double own=near.own-expected(alone.own,coarse.own,hz*near.samples);
        const double peer=near.peer-expected(alone.peer,coarse.peer,hz*near.samples);
        std::cout<<hz<<" Hz, passed by: F-15C "<<own<<" m, B737-800 "
                 <<peer<<" m, samples "<<near.samples<<'\n';
        check(hz==720 || near.samples>1,"approach did not refine the step");
        check(std::abs(own)<.002 && std::abs(peer)<.002,
              "a passing aircraft altered the climb");
    }
}

void trace(Terrain& terrain,int hz,double offset,double phase,double lead){
    World w("data/fdm",terrain,crossing(hz,offset,lead));
    const auto& a=w.at(0);
    const auto initial=a.velocity();
    double largest=0.,first=-1.,cut=-1.,work=0.,aft=0.,forward=1.,spin=0.;
    int samples=0;
    for(int k=0;k<hz*3/2;++k){
        const int old=w.event_sequence;
        w.step();
        if(a.end!=End::shattered)samples+=a.systems.state().supply_samples;
        check(std::abs(w.time()-(k+1.)/hz)<1.e-10 && std::abs(fixed_dt-w.step_dt)<1.e-12,
              "contact clock drift");
        for(auto it=w.history.rbegin();it!=w.history.rend() && it->sequence>old;++it){
            if(it->actor || it->name!="collision")continue;
            const double stamp=(it->tick+it->fraction)/hz;
            if(first<0. || stamp<first)first=stamp;
            for(const auto& item:it->received)(item.part==Nose?work:aft)+=item.work;
        }
        if(first<0.)continue;
        spin=std::max(spin,Motion::flight(a.flight).omega.length());
        forward=std::min(forward,a.velocity().dot(initial)/initial.squared());
        for(const auto& d:w.debris)if(d.owner==0 && d.part==Nose){
            if(cut<0.)cut=w.time()-d.age;
            largest=std::max(largest,d.mass);
        }
    }
    std::cout<<std::setprecision(12)<<hz<<','<<phase<<','<<offset<<','<<lead<<','<<first<<','<<cut
             <<','<<largest<<','<<work<<','<<aft<<','<<forward<<','<<spin<<','<<a.flight.mass_kg
             <<','<<int(a.end)<<','<<samples<<'\n';
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        const std::string_view mode=argc>2?argv[2]:"";
        if(mode=="trace" || mode=="fixed"){
            std::cout<<"hz,phase_ticks,offset_m,lead_s,first_s,cut_s,nose_kg,nose_J,other_J,"
                        "min_forward,peak_spin_rad_s,mass_kg,end,supply_samples\n";
            for(int hz:clocks){
                if(mode=="fixed"){
                    // Identical lead and initial distance across every
                    // outer rate, including the non-integral subdivisions.
                    for(double lag:{1./1080.,1./1440.,1./720.})for(double gap:{7.,7.3,8.})
                        trace(terrain,hz,gap,lag*hz,1.+lag);
                }else{
                    for(double phase:{0.,.5})for(double gap:{7.,7.3,8.})
                        trace(terrain,hz,gap,phase,1.+phase/hz);
                }
            }
        }else{
            for(int hz:clocks)initial_pose(terrain,hz);
            passed_by(terrain);
            cut_by_inputs(terrain);
        }
    }catch(const std::exception& ex){std::cerr<<ex.what()<<'\n';return 1;}
}
