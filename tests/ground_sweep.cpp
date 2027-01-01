// SPDX-License-Identifier: GPL-3.0-or-later
// Record the worst overlap of *surviving* collision points. The altitude
// of an old reference point is not a reliable proxy after a section tears.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <vector>

using namespace aircombat;
namespace {
struct Run {
    double peak=0.,up=0.,integral=0.,vertical_drift=0.;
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
    double drift=0.,split=0.;
    for(int tick=0;tick<(965*hz+359)/360;++tick){
        const Motion before=Motion::flight(aircraft.flight);
        const auto old=aircraft.end;
        const auto& meter=aircraft.surface_work;
        const double prior=meter.sliding_j+meter.normal_j;
        world.step();
        const double increase=meter.sliding_j+meter.normal_j-prior;
        if(increase<-.001 || increase>aircraft.contact_energy+.001)
            throw std::runtime_error("surface sound counters gained work outside the contact budget");
        if(aircraft.end==End::shattered){
            if(!aircraft.water_contact && aircraft.flight.agl_m<-.001)
                throw std::runtime_error("retired camera remained below the surface");
            break;
        }
        // The two rings at a wing seam occupy the same span station.
        // The inner ring cannot retain an empty outer module for one
        // more solve after its material and inertia have left.
        for(int id:{RootL,RootR,WingL,WingR}){
            const auto& part=aircraft.structure.part(id);
            if(part.active && !part.detached && part.mass<1.e-8)
                throw std::runtime_error(std::string(model)+" empty wing module "+
                    std::to_string(id)+" still connected at tick "+std::to_string(tick));
        }
        if(old==End::wreck && aircraft.end==End::wreck){
            // Follow the old mass centre as a material point when a step
            // tears off a section or moves the remaining centre of mass.
            const Motion after=Motion::flight(aircraft.flight);
            const auto anchor=before.mass_center;
            const Vec travel=Vec::between(before.pos,after.pos)+after.basis.world(anchor)-before.basis.world(anchor);
            const double vertical=.5*(before.velocity.y+after.point_velocity(anchor).y);
            drift+=travel.y-vertical*world.step_dt;
            // Parting a tumbling wreck moves the mass centre along it, so
            // the reported point changes speed by omega times the shift.
            // Only the spin from before the parting does that. A spin which the
            // same step adds is a real change of motion, not of reference.
            split+=before.point_velocity(after.mass_center).y-before.velocity.y;
            run.vertical_drift=std::max(run.vertical_drift,std::abs(drift));
        }
        const auto& f=aircraft.flight;
        if(!std::isfinite(f.agl_m) || !std::isfinite(f.climb_mps))
            throw std::runtime_error("nonfinite state in floor sweep");
        if(f.agl_m>22.)continue;
        const auto body=aircraft.frame();
        double depth=0.;
        for(const auto& cell:collision_skin(aircraft.structure,f,aircraft.systems.state().controls.gear)){
            const int part=cell.bounds.part;
            if(gear_part_id(part))continue;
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
        // Speed given back by the ground, so only while the ground does work.
        // A wreck which sheds its engines and tail keeps its wings, and can
        // pitch up and fly: an F-15C left 2.5 m/s and then climbed on 2.7 g
        // of lift at a lift coefficient near 0.4.
        // What the ground has stopped is no longer owed to a parting: the
        // share cannot exceed the speed itself, nor point the other way.
        split=std::clamp(split,std::min(0.,f.climb_mps),std::max(0.,f.climb_mps));
        if(increase>0.)run.up=std::max(run.up,f.climb_mps-split);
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
    std::vector<const char*> models{"J-7G","MiG-29A","B737-800","F-20","J-12","F-15C","F-5A"};
    if(argc>2)models.assign(argv+2,argv+argc);
    for(int hz:{360,480}){
        double worst=0.,up=0.,integral=0.,drift=0.;
        int deep=0;
        for(const auto* model:models){
            for(const auto& test:cases){
                const auto r=sweep(terrain,model,test,hz);
                std::cout<<model<<" hz "<<hz<<" height "<<test.height<<" bank "<<test.bank<<" peak_m "<<r.peak<<" member "<<r.part
                         <<" tick "<<r.tick<<" above_10cm "<<r.deep<<" rise_mps "<<r.up
                         <<" overlap_m_s "<<r.integral<<" vertical_drift_m "<<r.vertical_drift<<std::endl;
                drift=std::max(drift,r.vertical_drift);
                worst=std::max(worst,r.peak);
                deep+=r.deep;
                up=std::max(up,r.up);
                integral+=r.integral;
            }
        }
        std::cout<<"peak_m "<<worst<<" deep_steps "<<deep<<" peak_up_mps "<<up
                 <<" penetration_m_s "<<integral<<" vertical_drift_m "<<drift<<'\n';
        // Regression bounds for this test matrix, not input to the solver.
        // The former one-sided plateau produced 1.17 m and 454 deep steps.
        passed &= worst<.60 && deep*360<350*hz && up<12. && integral<.34;
        // A residual can compress a skin cell but cannot climb tens of
        // metres by repositioning its origin against the closing speed.
        passed &= drift<.30;
    }
    return passed?0:1;
}
