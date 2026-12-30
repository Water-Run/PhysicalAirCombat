// SPDX-License-Identifier: GPL-3.0-or-later
// Tails, wheel loads and the continuity of rolling support under a scrape.
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string_view>

using namespace aircombat;
namespace {
void check(bool ok,const char* note){if(!ok)throw std::runtime_error(note);}
Mission approach(std::string_view type,int hz){
    Mission m;
    m.aircraft=type;m.weather=Weather::clear;m.fuel=.75;m.loadout=3;m.physics_hz=hz;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.gear=true;t.flaps=.5;
    t.speed=68.;t.height=2.5;t.pitch=14.;t.sink=1.;
    const auto fields=runways();
    const auto chosen=std::find_if(fields.begin(),fields.end(),[](const auto& r){
        return r.airport=="ZSAM" && r.number=="05";
    });
    check(chosen!=fields.end(),"missing ZSAM 05");
    m.runway=int(chosen-fields.begin());
    return m;
}
struct Run {
    double touchdown=-1.,skin=-1.,fracture=-1.,peak=0.,stroke=0.,work=0.,normal=0.,slide=0.;
    double mass=0.,loss=0.,ratio=0.,retained=1.,heat=0.;
    int part=-1,broken=0,hits=0;
    bool rolling=false;
    End end=End::flying;
};
Run execute(Terrain& terrain,const Mission& m,double seconds){
    World w("data/fdm",terrain,m);
    const auto& a=w.at(0);
    const auto& f=a.flight;
    Run r;
    const auto start=a.velocity();
    const double energy=Motion::flight(f).kinetic_energy();
    r.mass=f.mass_kg-f.fuel_kg;
    const int steps=std::lround(seconds*w.hz);
    for(int k=0;k<steps;++k){
        const auto life=a.life;
        const bool live=a.alive();
        w.step();
        if(live && a.alive())check(std::abs(a.life-life-w.step_dt)<1.e-10,"extra motion step");
        check(std::abs(fixed_dt-w.step_dt)<1.e-12,"substep escaped tick");
        r.work+=a.contact_energy;
        for(int i=0;i<a.spec.leg_count;++i){
            const auto& wheel=f.wheels[i];
            r.peak=std::max(r.peak,wheel.load_n);
            r.stroke=std::max(r.stroke,wheel.compression_m);
            if(a.contact_energy>0. && wheel.load_n>0.)r.rolling=true;
        }
        if(a.contact_energy>0.)++r.hits;
        if(a.structure.broken_links() && r.fracture<0.)r.fracture=w.time();
        if(a.end==End::shattered)break;
    }
    for(const auto& e:w.history){
        const auto stamp=(e.tick+e.fraction)/w.hz;
        if(e.name=="touchdown" && r.touchdown<0.)r.touchdown=stamp;
        if((e.name=="scrape" || e.name=="impact") && r.skin<0.){r.skin=stamp;r.part=e.part;}
    }
    r.end=a.end;r.broken=a.structure.broken_links();
    r.loss=r.mass-(f.mass_kg-f.fuel_kg);
    r.ratio=a.structure.integrity();
    r.retained=a.velocity().dot(start)/start.squared();
    r.normal=a.surface_work.normal_j;r.slide=a.surface_work.sliding_j;
    r.heat=a.surface_work.friction_heat_j;
    check(r.heat>=0. && r.heat<=r.slide+.001,"thermal work outside sliding budget");
    check(std::isfinite(r.peak+r.loss+r.work+r.retained) && r.work>=0.,"nonfinite contact");
    check(r.normal+r.slide<=r.work+.01 && r.work<energy*1.1,"ground work ledger");
    std::cout<<m.aircraft<<" hz "<<w.hz<<" pitch "<<m.test.pitch<<" sink "<<m.test.sink
             <<" wheel "<<r.touchdown<<" skin "<<r.skin<<" part "<<r.part<<" n "<<r.hits
             <<" loaded "<<r.rolling<<" t_fail "<<r.fracture<<" peak "<<r.peak<<" stroke "<<r.stroke
             <<" normal "<<r.normal<<" slide "<<r.slide<<" heat "<<r.heat<<" loss "<<r.loss<<" links "<<r.broken
             <<" end "<<int(r.end)<<" health "<<r.ratio<<" forward "<<r.retained<<std::endl;
    return r;
}

void neighbouring_sinks(Terrain& terrain){
    for(int hz:{30,60,120,240,360,480,540,720}){
        auto m=approach("H-6N",hz);
        m.runway=0;m.hour=14.4958333333333;
        auto& t=m.test;
        t.speed=82.;t.height=9.;t.bank=-9.;t.pitch=3.;
        t.sink=7.20;
        const auto lower=execute(terrain,m,1.1);
        t.sink=7.21;
        const auto higher=execute(terrain,m,1.1);
        for(const auto& r:{lower,higher}){
            check(r.touchdown>0. && r.peak>1.e6 && r.stroke>.35,"wheel failed to absorb landing");
            check(r.end==End::flying && r.skin<0. && std::abs(r.loss)<.01,"spurious single-wheel collapse");
        }
        check(higher.broken==lower.broken && std::abs(higher.peak/lower.peak-1.)<.05 &&
              std::abs(higher.stroke-lower.stroke)<.01,"discontinuous response to small sink change");
    }
}

void scrape(Terrain& terrain){
    for(int hz:{360,480,540,720}){
        auto m=approach("MiG-29A",hz);
        m.test.sink=.5;
        const auto wheels=execute(terrain,m,.7);
        m.test.sink=1.;
        const auto brush=execute(terrain,m,.7);
        m.test.sink=7.;
        const auto hard=execute(terrain,m,.7);
        check(wheels.touchdown>0. && wheels.peak>0. && wheels.work==0.,"tyres scraped the skin");
        check(brush.touchdown>0. && brush.skin>brush.touchdown && brush.rolling && brush.hits>1 &&
              brush.normal>0. && brush.slide>0.,"missing rolling contact or dissipation");
        check(brush.end==End::flying && brush.broken==0 && brush.ratio>.98 && brush.retained>.9,
              "minor scrape retired an airworthy support");
        check(brush.heat>0. && brush.heat/brush.slide>hard.heat/hard.slide,
              "scrape indentation did not affect heat partition");
        check(hard.skin>0. && hard.skin<hard.touchdown && hard.fracture>0. &&
              hard.loss>brush.loss && hard.normal>brush.normal && hard.broken>brush.broken,
              "hard tail strike failed to load the attachment");
    }
}

// Match an initial tail clearance using each aircraft's own surviving
// shell and the unloaded wheel height. The aircraft then flies freely.
// This is an optional synthetic sweep, not an operating clearance limit.
void fleet(Terrain& terrain,int hz){
    for(auto id:{"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A","H-6N",
                 "J-12","B737-800","B-52H","Mirage-2000-5","Su-15TM","Lightning-F6",
                 "F-5A","A340-313","Tu-154","An-22","Trident-1E"}){
        auto m=approach(id,hz);
        auto& t=m.test;
        FlightState frame;
        frame.leg_fraction.fill(1.);
        Structure intact(airframe(id));
        const auto shell=collision_skin(intact,frame,1.);
        double angle=0.,bottom=0.;
        t.touchdown=true;
        for(int i=0;i<=160;++i){
            t.pitch=i*.25;
            const auto d=departure(m,terrain);
            const double tyre=d.point.alt-d.ground-.55;
            const Frame pose(0.,t.pitch,0.);
            double skin=0.;
            for(const auto& cell:shell)if(!gear_part_id(cell.bounds.part) && cell.rotor<0)
                for(auto p:cell.point)if(p.z>0.)skin=std::max(skin,-pose.world(p).y);
            if(skin>tyre+.03){angle=t.pitch;bottom=skin;break;}
        }
        check(angle>0.,"no aft contact orientation");
        t.touchdown=false;
        t.height=bottom+.06;
        for(double sink:{.8,3.,8.}){
            t.sink=sink;
            execute(terrain,m,.35);
        }
    }
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        if(argc>2 && std::string_view(argv[2])=="fleet")fleet(terrain,argc>3?std::stoi(argv[3]):540);
        else{neighbouring_sinks(terrain);scrape(terrain);}
    }catch(const std::exception& ex){std::cerr<<ex.what()<<'\n';return 1;}
}
