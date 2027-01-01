// SPDX-License-Identifier: GPL-3.0-or-later
// Offline performance observations. Timing never feeds the simulation.
#include <aircombat/store_flight.hpp>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <vector>

using namespace aircombat;
namespace {
using Clock=std::chrono::steady_clock;
struct Measure {
    std::string name;
    std::vector<double> samples;
    double checksum=0.;
    void add(Clock::time_point start,int count,double value){
        const auto elapsed=std::chrono::duration<double,std::micro>(Clock::now()-start).count();
        samples.push_back(elapsed/count);
        checksum+=value;
    }
    void report(){
        if(samples.empty() || !std::isfinite(checksum))throw std::runtime_error("bad benchmark sample");
        std::sort(samples.begin(),samples.end());
        auto percentile=[&](double q){return samples[std::min(samples.size()-1,size_t(q*samples.size()))];};
        double mean=0.;
        for(auto cost:samples)mean+=cost;
        std::cout<<name<<" n "<<samples.size()<<" mean_us "<<mean/samples.size()<<" p50 "<<percentile(.5)
                 <<" p95 "<<percentile(.95)<<" max "<<samples.back()
                 <<" sum "<<std::setprecision(9)<<checksum<<std::setprecision(3)<<"\n";
    }
};

void geometry(const char* id,std::ostream* trace=nullptr){
    Structure aircraft(airframe(id));
    const auto& spec=aircraft.spec();
    Measure build{std::string(id)+".skin"},sweep{std::string(id)+".sweep"},material{std::string(id)+".materials"};
    auto skin=receiver_skin(aircraft,{},0.);
    constexpr int batch=32;
    for(int j=0;j<(trace?0:50);++j){
        auto start=Clock::now();
        auto sample=receiver_skin(aircraft,{},j%2?1.:0.);
        build.add(start,1,double(sample.size()));
        for(int k:{0,1}){
            double sum=0.;
            start=Clock::now();
            for(int n=0;n<batch;++n){
                const double angle=(n+j*batch)*.5173;
                const Vec center{std::sin(angle)*.46*spec.span_m,std::cos(1.31*angle)*1.2,std::sin(.45*angle)*.32*spec.length_m};
                const Vec delta=Vec{std::cos(angle),-.21,std::sin(angle)}.normalized()*spec.length_m;
                if(k){
                    for(const auto& piece:skin_spans(skin,center-delta,center+delta))
                        sum+=(piece.part+1)*(piece.end_m-piece.start_m);
                }else{
                    auto hit=sweep_skin(skin,center-delta,center+delta,n%4==0?.2:0.);
                    if(hit.part>=0)sum+=(hit.part+1)*hit.fraction;
                }
            }
            (k?material:sweep).add(start,batch,sum);
        }
    }
    if(!trace){build.report();sweep.report();material.report();}
    for(auto type:{Weapon::aim9m,Weapon::r27}){
        Measure bursts{std::string(id)+(type==Weapon::r27?".ring":".cloud")};
        for(int j=0;j<48;++j){
            Structure clean(spec);
            const auto effect=burst_fit(type);
            const auto start=Clock::now();
            const Vec origin=j<12?Vec{.17*(j-6),2.7,0.}:
                Vec{std::sin(j)*spec.span_m*.32,std::cos(.73*j)*3.,std::sin(.15*j)*spec.length_m*.39};
            const Vec axis=j<12?Vec{1.,0.,0.}:Vec{std::sin(.45*j),std::cos(j),-.75};
            const auto result=clean.burst(skin,origin,axis,spec.length_m,200000.,
                                          effect.ring,{},effect.distribution);
            bursts.add(start,1,result.work+result.samples.size());
            if(trace){
                auto& out=*trace;
                const auto vec=[&](Vec p){out<<' '<<p.x<<' '<<p.y<<' '<<p.z;};
                out<<"B "<<id<<" "<<int(type)<<" "<<j<<" "<<result.work<<" "<<result.contacts;
                vec(result.impulse);vec(result.moment);vec(result.first_axis);
                for(auto d:result.arc)out<<' '<<d;
                for(auto d:result.incident_j)out<<' '<<d;
                for(auto d:result.absorbed_j)out<<' '<<d;
                for(const auto& hit:result.samples){
                    out<<" H"<<hit.part<<' '<<hit.work<<' '<<hit.opening<<' '<<hit.travel_m<<' '<<hit.store_band;
                    vec(hit.point);vec(hit.impulse);
                }
                for(int k=0;k<part_count;++k){
                    const auto& part=clean.part(k);
                    if(!part.active)continue;
                    out<<" P"<<k<<' '<<part.mount<<' '<<part.opened_m2<<' '<<part.plastic_loss<<' '<<part.heat;
                    for(auto strain:clean.volume(k).strain)out<<' '<<strain;
                }
                out<<'\n';
            }
        }
        if(!trace)bursts.report();
    }
}

void shells(const char* id){
    const auto& spec=airframe(id);
    const auto& gun=gun_type(16);
    const auto skin=receiver_skin(*std::make_unique<Structure>(spec),{},0.);
    for(RoundKind mode:{RoundKind::solid,RoundKind::fragment,RoundKind::incendiary}){
        Measure elapsed{std::string(id)+".round"+std::to_string(int(mode))};
        double direct=0.,burst=0.,escaped=0.,heat=0.,gaps=0.,release=0.;
        int ruptures=0,paths=0;
        for(int i=0;i<96;++i){
            auto body=std::make_unique<Structure>(spec);
            FlightState air;air.static_pressure_pa=101325.;
            const Vec from{spec.span_m,0.,(i%12-5.5)*spec.length_m*.045};
            const Vec to{-from.x,.14*std::sin(i),from.z};
            const auto axis=(to-from).normalized();
            const auto contact=store_contact(skin,from,to,{},{},0.,false);
            const auto start=Clock::now();
            const auto r=receive_store(*body,air,0.,skin,contact,Weapon::gun,16,axis,
                                       axis*gun.speed_mps,gun.projectile_kg,false,{},{mode});
            elapsed.add(start,1,r.burst.work+r.contact.shell_j+r.contact.remaining_j);
            for(const auto& row:r.contact.samples)direct+=row.work;
            ruptures+=r.contact.fractured;
            burst+=r.burst.work;
            heat+=r.burst.heat_j;
            escaped+=r.burst.escaped;
            gaps+=r.burst.air_work;
            release+=r.source_j+r.contact.carried_j;
            paths+=int(r.burst.samples.size());
        }
        elapsed.report();
        std::cout<<" Material "<<direct<<" rupture "<<ruptures<<" paths "<<paths<<" work "<<burst
                 <<" heat "<<heat<<" out "<<escaped<<" air "<<gaps<<" released "<<release<<'\n';
    }
}

// Read material-frame probes on stdin. The caller supplies only points
// on the drawn sections, not a hit ID or a desired response.
void surface_samples(){
    std::string model;
    std::array<std::vector<SkinCell>,3> pieces;
    std::string label;
    double x,y,z,dx,dy;
    int part;
    std::cout<<std::setprecision(9);
    while(std::cin>>label>>part>>x>>y>>z>>dx>>dy){
        if(part<Keel || part>Tail)throw std::invalid_argument("not a barrel");
        if(label!=model){
            model=label;
            const auto body=std::make_unique<Structure>(airframe(model));
            for(auto& cells:pieces)cells.clear();
            for(const auto& cell:receiver_skin(*body,{},0.))
                if(cell.bounds.part>=Keel && cell.bounds.part<=Tail)pieces[cell.bounds.part].push_back(cell);
        }
        const Vec centre{x,y,z},point{dx,dy,z};
        const auto radial=(point-centre).normalized();
        const auto hit=sweep_skin(pieces[part],point+radial*8.,centre);
        std::cout<<"surface "<<label<<' '<<part<<' '<<hit.part<<' '
                 <<(hit.part>=0?(hit.surface-point).dot(radial):0.)<<'\n';
    }
}

void transport(){
    const auto& spec=airframe("F-20");
    const Vec heading{0.,0.,-1.};
    for(int code=2;code<int(Weapon::count);++code){
        const auto model=Weapon(code);
        const auto* unit=payload(model);
        if(!unit || unit->kind==PayloadKind::unknown)continue;
        const double kg=Avionics::weight_of(model),nose=Avionics::nose(model);
        for(const double pressure:{0.,101325.}){
            auto body=std::make_unique<Structure>(spec);
            const auto skin=receiver_skin(*body,{},0.);
            const auto crossing=store_contact(skin,-heading*spec.length_m,heading*spec.length_m,
                                              heading*nose,heading*nose,0.,true);
            FlightState state;state.static_pressure_pa=pressure;
            auto result=receive_store(*body,state,0.,skin,crossing,model,0,heading,heading*130.,kg,true);
            const auto& burst=result.burst;
            if(burst.samples.empty())throw std::runtime_error("missing sample "+std::to_string(code));
            const auto& first=burst.samples.front();
            double latest=0.;
            for(const auto& hit:burst.samples)latest=std::max(latest,hit.arrival_s);
            std::cout<<std::setprecision(13)<<"transit "<<code<<' '<<pressure<<' '<<burst.last_s
                     <<' '<<first.arrival_s<<' '<<(first.point-result.origin).length()<<' '<<latest
                     <<' '<<burst.samples.size()<<' '<<burst.work<<' '<<burst.escaped<<' '<<burst.air_work<<'\n';
        }
    }
}

void receivers(Terrain& ground){
    Mission m;m.aircraft="F-15C";m.opponent="MiG-29A";m.scenario=Scenario::duel;m.weather=Weather::clear;
    World world("data/fdm",ground,m);
    auto& subject=world.at(1);
    auto& carrier=world.at(0);
    const auto basis=subject.frame();
    subject.flight.engines[0].egt_c=650.;
    subject.flight.engines[1].egt_c=550.;
    const auto site=(basis.back*1900.).added_to(subject.geo());
    for(auto w:{Weapon::aim9m,Weapon::mica_ir,Weapon::aim120b}){
        Measure observation{"observe."+std::to_string(int(w))};
        Effector body{1,0,1,w,site,-basis.back*250.};
        constexpr int count=120;
        for(int i=0;i<40;++i){
            body.pos=(basis.right*(i-20.)).added_to(site);
            double sum=0.;
            auto start=Clock::now();
            for(int n=0;n<count;++n){
                auto reading=observe_store(world,body,carrier,subject);
                sum+=reading.strength+reading.offset.length()*.001;
            }
            observation.add(start,count,sum);
        }
        observation.report();
    }
}

// Preserve the first divergence, rather than accepting a similar final
// count. All measurements are after the step and outside timed runs.
void write_frame(std::ostream& out,const World& w){
    const auto& a=*w.slots.at(0);
    const auto& f=a.flight;
    const auto vec=[&](Vec p){out<<' '<<p.x<<' '<<p.y<<' '<<p.z;};
    const auto geo=[&](Geo p){out<<' '<<p.lat<<' '<<p.lon<<' '<<p.alt;};
    out<<w.tick<<' '<<f.mass_kg<<' '<<f.fuel_kg<<' '<<a.contact_energy<<' '<<a.structure.broken_links();
    geo(a.geo());vec(a.velocity());vec(f.mass_center);
    for(int i=0;i<part_count;++i){
        const auto& part=a.structure.part(i);
        if(!part.active)continue;
        out<<" P"<<i<<' '<<part.mass<<' '<<part.mount<<' '<<part.detached<<' '<<part.opened_m2
           <<' '<<part.plastic_loss<<' '<<part.heat<<' '<<part.fire<<' '<<part.mist_kg;
        for(float value:a.structure.volume(i).strain)out<<' '<<value;
    }
    for(int side:{0,1})for(float d:a.structure.wing_state(side).damage)out<<' '<<d;
    for(const auto& o:w.objects){
        out<<" O"<<o.serial<<' '<<o.age<<' '<<o.mass_kg()<<' '<<o.crossed;
        geo(o.pos);vec(o.vel);
    }
    for(const auto& e:w.history)if(e.tick>=w.tick-1){
        out<<" E"<<e.sequence<<' '<<e.name<<' '<<e.fraction<<' '<<e.deposited<<' '<<e.remaining_j;
        for(const auto& row:e.received)out<<' '<<row.part<<' '<<row.work<<' '<<row.opening<<' '<<row.path_m;
    }
    out<<'\n';
}
void exercise(Terrain& ground,const char* id,int rounds,std::ostream* trace=nullptr){
    const auto label=std::string(id)+"."+std::to_string(rounds);
    Measure whole{label+".step"},sum{label+".pass"};
    for(int repeat=0;repeat<(trace?1:5);++repeat){
        Mission m;m.aircraft=id;m.loadout=3;m.scenario=Scenario::free;m.assist=false;m.assist_level=0;
        m.physics_hz=540;m.weather=Weather::clear;
        auto& t=m.test;
        t={TestConditions::Kind::cannon,1150.,160.,0.,0.,0.,0.,0.,325.,0};
        t.azimuth=-90.;t.distance=60.;t.rounds=rounds;t.rounds_per_m2=2.;
        World w("data/fdm",ground,m);
        auto began=Clock::now();
        for(int i=0;i<180;++i){
            const auto tick=Clock::now();
            w.step();
            whole.add(tick,1,double(w.objects.size()));
            if(trace)write_frame(*trace,w);
        }
        double value=0.;
        for(const auto& e:w.history)if(e.name=="direct")value+=e.deposited;
        sum.add(began,1,value);
    }
    if(!trace){whole.report();sum.report();}
}
}
int main(int argc,char** argv)try{
    if(argc>1)std::filesystem::current_path(argv[1]);
    std::cout<<std::fixed<<std::setprecision(3);
    if(argc>2 && std::string_view(argv[2])=="--transport"){
        transport();
        return 0;
    }
    if(argc>2 && std::string_view(argv[2])=="--sections"){
        surface_samples();
        return 0;
    }
    Terrain terrain("data/terrain/strait.acd");
    if(argc>2 && std::string_view(argv[2])=="--rounds"){
        for(auto id:{"F-20","F-15C","B737-800"})shells(id);
        return 0;
    }
    if(argc>2){
        std::ofstream trace(argv[2]);
        trace<<std::hexfloat;
        for(auto id:{"F-20","B737-800","Trident-1E"}){
            geometry(id,&trace);
            for(int count:{1,50})exercise(terrain,id,count,&trace);
        }
        if(!trace)throw std::runtime_error("could not write armament trace");
        return 0;
    }
    for(const auto id:{"F-20","B737-800"})geometry(id);
    receivers(terrain);
    for(const auto id:{"F-20","B737-800"})for(int count:{1,50})exercise(terrain,id,count);
    return 0;
}catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
