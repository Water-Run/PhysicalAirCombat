// SPDX-License-Identifier: GPL-3.0-or-later
// Record the worst overlap of *surviving* collision points. The altitude
// of an old reference point is not a reliable proxy after a section tears.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
struct Run {
    double peak=0.,up=0.,integral=0.;
    int part=-1,tick=-1,deep=0;
};

Run sweep(Terrain& terrain,const char* model,const TestConditions& test,int hz){
    Mission m;
    m.aircraft=model;
    m.physics_hz=hz;
    m.loadout=3;
    m.weather=Weather::clear;
    m.assist=false;
    m.fuel=.75;
    m.test=test;
    World world("data/fdm",terrain,m);
    const auto& aircraft=world.at(0);
    Run run;
    for(int tick=0;tick<(965*hz+359)/360;++tick){
        world.step();
        if(aircraft.end==End::shattered)break;
        const auto& f=aircraft.flight;
        if(!std::isfinite(f.agl_m) || !std::isfinite(f.climb_mps))
            throw std::runtime_error("nonfinite state in floor sweep");
        if(f.agl_m>22.)continue;
        const auto body=aircraft.frame();
        double depth=0.;
        for(const auto& cell:collision_skin(aircraft.structure,f,aircraft.systems.state().controls.gear)){
            const int part=cell.bounds.part;
            if(part>=NoseGear && part<=GearR)continue;
            for(const auto point:cell.point){
                if(!point.finite())throw std::runtime_error("nonfinite contact point");
                const double overlap=-f.agl_m-body.world(point).y;
                depth=std::max(depth,overlap);
                if(overlap>run.peak){
                    run.peak=overlap;
                    run.part=part;
                    run.tick=tick;
                }
            }
        }
        run.integral+=depth*fixed_dt;
        if(depth>.10)++run.deep;
        if(run.peak>0.)run.up=std::max(run.up,f.climb_mps);
    }
    return run;
}
}

int main(int argc,char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain terrain("data/terrain/strait.acd");
    using K=TestConditions::Kind;
    const TestConditions cases[]={
        {K::flight,26.,142.,23.,46.,-13.},
        {K::flight,39.,142.,23.,46.,-13.},
        {K::flight,42.,178.,68.,0.,-25.},
        {K::flight,24.,110.,16.,1.,-10.}
    };
    bool passed=true;
    for(int hz:{360,480}){
        double worst=0.,up=0.,integral=0.;
        int deep=0;
        for(const auto* model:{"J-7G","MiG-29A","B737-800","F-20","J-12","F-15C","F-5A"}){
            for(const auto& test:cases){
                const auto r=sweep(terrain,model,test,hz);
                std::cout<<model<<" hz "<<hz<<" height "<<test.height<<" bank "<<test.bank<<" peak_m "<<r.peak<<" member "<<r.part
                         <<" tick "<<r.tick<<" above_10cm "<<r.deep<<" rise_mps "<<r.up
                         <<" overlap_m_s "<<r.integral<<std::endl;
                worst=std::max(worst,r.peak);
                deep+=r.deep;
                up=std::max(up,r.up);
                integral+=r.integral;
            }
        }
        std::cout<<"peak_m "<<worst<<" deep_steps "<<deep<<" peak_up_mps "<<up
                 <<" penetration_m_s "<<integral<<'\n';
        // Regression bounds for this test matrix, not input to the solver.
        // The former one-sided plateau produced 1.17 m and 454 deep steps.
        passed &= worst<.60 && deep*360<350*hz && up<14. && integral<.34;
    }
    return passed?0:1;
}
