// SPDX-License-Identifier: GPL-3.0-or-later
// Fitted command and delivery routes. The two paths are independently
// carried by the structure. Neither takes its state from a mission outcome.
#include <aircombat/structure.hpp>
#include <aircombat/rotor.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
double design_fuel_flow(const EngineFit& engine){
    const auto* shaft=rotor::design(engine.id);
    const auto* map=cycle::map(engine.id);
    if(shaft && map){
        const auto& fit=shaft->fit;
        return cycle::consumed(*map,0.,rotor::standard_k,fit.dry_n,fit.dry_n,fit.wet_n);
    }
    // Fitted shaft brake efficiency at rating. The two propeller rows
    // of a paired gearbox have a single metering unit.
    return engine.rated_kw*1000./(.30*rotor::fuel_heat);
}

void Structure::fit_engine_runs(){
    const auto& fuselage=parts_[Keel];
    const auto& cockpit=parts_[Nose];
    const auto& tank=fuel_tanks(spec_).tank[2];
    const auto* pump=installation(spec_.id,"tank3");
    const Vec collector=pump?(pump->wet_mount()?pump->union_point:pump->center):tank.center;
    for(int i=0;i<spec_.engine_count;++i){
        const int id=engine_part(i);
        const auto& motor=parts_[id];
        const double sign=motor.center.x<0.?-1.:motor.center.x>0.?1.:i%2?1.:-1.;
        // A representative line velocity at maximum steady fuel demand
        // sets the bore. The cable bundle and its sheath are separate.
        const double bore=std::sqrt(delivery_section(spec_.units[i])/std::numbers::pi);
        const auto segment=[&](int part,bool wet,Vec a,Vec b){
            if((a-b).squared()<1.e-10)return;
            engine_runs_.push_back({i,part,wet,a,b,wet?bore:.0045,wet?.0007+.056*bore:.0011});
        };
        // The quadrant is on the flight deck. Keep the fuel valve and
        // common manifold on the dry side of the pressure bulkhead.
        const Vec quadrant=spec_.eye+Vec{-.276+sign*.026,-.425,.073};
        const Vec frame{sign*.29*std::min(cockpit.half.x,fuselage.half.x),
                         cockpit.center.y-.31* cockpit.half.y,cockpit.center.z+cockpit.half.z};
        const Vec valve{sign*std::min(.34*fuselage.half.x,.34),
                         fuselage.center.y-.32*fuselage.half.y,
                         std::clamp(collector.z,fuselage.center.z-.72*fuselage.half.z,
                                    fuselage.center.z+.72*fuselage.half.z)};
        const Vec harness=valve+Vec{sign*.053,.135,0.};
        segment(Nose,false,quadrant,frame);
        segment(Keel,false,frame,harness);
        segment(pump?pump->carrier:Keel,true,collector,valve);

        // Traverse actual supports from the manifold to the local engine
        // mount. An aft jet, an embedded engine and a wing pod therefore
        // do not all lose their supply at the same structural break.
        std::array<int,part_count> owners{};
        int count=0;
        for(int p=motor.parent;p>Keel && count<part_count;p=parts_[p].parent)owners[count++]=p;
        Vec from=valve,wire=harness;
        int carrier=Keel;
        const Vec inlet=motor.center+Vec{-.47*sign*motor.half.x,.67*motor.half.y,-.41*motor.half.z};
        for(int j=count-1;j>=-1;--j){
            const int child=j>=0?owners[j]:id;
            Vec site=inlet;
            if(child>=RootL && child<=WingR){
                const double span=spec_.plan.ribs[child>=WingL?spec_.plan.division:0].span;
                site=spec_.plan.at(span).point(sign>0.,.44,-.14);
            }else if(child!=id){
                const auto& aft=parts_[child];
                const double dir=aft.center.z<from.z?1.:-1.;
                site={valve.x,aft.center.y-.17*aft.half.y,aft.center.z+dir*aft.half.z};
            }
            const Vec remote=site+Vec{-.04*sign,std::min(.081,.14*motor.half.y),.036};
            segment(carrier,true,from,site);
            segment(carrier,false,wire,remote);
            from=site;wire=remote;carrier=child;
        }
        const Vec injector=motor.center+Vec{-.32*sign*motor.half.x,.46*motor.half.y,-.12*motor.half.z};
        segment(id,true,from,injector);
        segment(id,false,wire,injector+Vec{0.,.056,0.});
    }
}

double Structure::damage_engine_runs(int id,Vec hit,double radius,double work){
    // The casing, tubing and other equipment share the existing incident
    // work. Count each route's closest length inside the spherical strike
    // once, even when the hit straddles a bend.
    struct Patch {const EngineRun* run=nullptr;Vec point{};double area=0.;};
    std::array<Patch,2*max_engines> selected{};
    for(const auto& line:engine_runs_){
        if(line.carrier!=id)continue;
        const auto a=material_point(id,line.start);
        const auto v=material_point(id,line.end)-a;
        const double t=saturate((hit-a).dot(v)/std::max(1.e-12,v.squared()));
        const double dist=(hit-a-v*t).length();
        const double outer=line.radius+line.wall;
        if(dist>=radius+outer)continue;
        // A strike inside a hollow tube has to reach the wall to tear it.
        const double gap=line.fuel?std::max(0.,std::abs(dist-line.radius)-line.wall):
                                   std::max(0.,dist-outer);
        if(gap>=radius)continue;
        const double chord=std::sqrt(radius*radius-gap*gap);
        const double area=std::min(std::numbers::pi*chord*chord,2.*outer*std::min(v.length(),2.*chord));
        auto& best=selected[2*line.engine+int(line.fuel)];
        if(area>best.area)best={&line,line.start+(line.end-line.start)*t,area};
    }
    double weight=std::numbers::pi*radius*radius;
    for(const auto& p:selected)weight+=p.area;
    const auto material=section_material(spec_,Keel);
    double spent=0.;
    for(const auto& p:selected)if(p.run){
        const auto& line=*p.run;
        auto& path=engine_connections_[line.engine];
        const double energy=.28*work*p.area/weight;
        const double fracture=material.specific_work()*material.density*line.wall;
        const double broken=std::min({line.section(),p.area,energy/std::max(1.,fracture)});
        const double loss=broken/line.section();
        if(line.fuel){
            if(path.opening_m2>=broken)continue;
            spent+=(broken-path.opening_m2)*fracture;
            path.opening_m2=broken;
            path.delivery=1.-loss;
            path.outlet=p.point;
            path.carrier=id;
        }else{
            if(path.control<=1.-loss)continue;
            spent+=(path.control-(1.-loss))*line.section()*fracture;
            path.control=1.-loss;
        }
    }
    return std::clamp(spent/.28,0.,work);
}

void Structure::route_engine_runs(){
    effects_.engine_connection=engine_connections_;
    for(const auto& run:engine_runs_){
        auto& path=effects_.engine_connection[run.engine];
        const auto& part=parts_[run.carrier];
        bool lost=!part.active || part.detached;
        const auto& grid=volumes_[run.carrier];
        if(!lost && grid.lost){
            const int n=std::max(1,int(std::ceil((run.end-run.start).length()/
                std::max(.04,.25*std::min({part.half.x,part.half.y,part.half.z})))));
            for(int i=0;i<=n && !lost;++i){
                const auto at=run.start+(run.end-run.start)*(double(i)/n);
                lost=grid.strain[MaterialGrid::at(part,at)]>=1.f;
            }
        }
        if(!lost)continue;
        if(!run.fuel)path.control=0.;
        else{
            path.delivery=0.;
            path.opening_m2=run.section();
            path.carrier=run.carrier;
            path.outlet=run.start;
            while(path.carrier>Keel && parts_[path.carrier].detached)path.carrier=parts_[path.carrier].parent;
        }
    }
    // An entirely detached engine already has a charged broken stub in
    // the structure's line model. Do not introduce a second loss at it.
    for(int i=0;i<spec_.engine_count;++i){
        auto& path=effects_.engine_connection[i];
        if(parts_[engine_part(i)].detached || terminal_){
            path.delivery=path.control=path.opening_m2=0.;
        }
    }
}

void Structure::release_line_fuel(const FlightState& f,const SystemsState& sys,const DamageEffects& damage){
    for(int i=0;i<spec_.engine_count;++i){
        const auto& path=damage.engine_connection[i];
        const double kg=sys.engines[i].line_loss_kg_s*fixed_dt;
        if(kg<=0. || path.carrier<0 || path.carrier>=part_count)continue;
        const auto& receiver=parts_[path.carrier];
        const auto point=material_point(path.carrier,path.outlet);
        if(receiver.detached || !receiver.active)continue;
        // An exposed hot casing can ignite fuel at the failed fitting.
        // The gas temperature cannot heat a distant or shielded section.
        const auto& motor=parts_[engine_part(i)];
        const double temperature=std::max(lines_[i].temperature,saturate((f.engines[i].egt_c-94.)/480.));
        const double distance=motor.distance(point);
        const double scale=std::max(.025,.09*motor.half.y);
        const double coupling=std::exp(-distance*distance/(scale*scale));
        const double hot=lines_[i].inhibitor>0.?0.:std::max(receiver.fire,temperature*coupling);
        breach_fuel(path.carrier,point,kg,hot);
    }
}
} // namespace aircombat
