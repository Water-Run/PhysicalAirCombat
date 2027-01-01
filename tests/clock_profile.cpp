// SPDX-License-Identifier: GPL-3.0-or-later
// Optional elapsed-time measurements of complete simulator steps, plus
// separate measurements through the host and its archive packet builder.
#include <aircombat/flight.hpp>
#include <aircombat/interface.h>
#include "../src/frame_jobs.hpp"
#include <json.hpp>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <psapi.h>
#elif defined(__APPLE__) || defined(__linux__)
#include <sys/resource.h>
#endif

using namespace aircombat;
namespace {
using Clock=std::chrono::steady_clock;
using Json=nlohmann::json;
using Name=std::string_view;
constexpr Name scenarios[]{"single","formation","four","eight","landing720","landing721","belly","skim7","skim73",
                           "skim8","residual","frame","archive"};
double microseconds(Clock::time_point start){
    return std::chrono::duration<double,std::micro>(Clock::now()-start).count();
}
double cpu_ms(){
#ifdef _WIN32
    FILETIME created,exit,kernel,user;
    if(!GetProcessTimes(GetCurrentProcess(),&created,&exit,&kernel,&user))
        throw std::runtime_error("Cannot read process CPU time");
    const auto ms=[](FILETIME value){
        ULARGE_INTEGER ticks;
        ticks.HighPart=value.dwHighDateTime;ticks.LowPart=value.dwLowDateTime;
        return ticks.QuadPart*.0001;
    };
    return ms(kernel)+ms(user);
#else
    return 1000.*std::clock()/CLOCKS_PER_SEC;
#endif
}
double peak_memory(){
#ifdef _WIN32
    PROCESS_MEMORY_COUNTERS usage{};
    if(GetProcessMemoryInfo(GetCurrentProcess(),&usage,sizeof(usage)))
        return usage.PeakWorkingSetSize/1048576.;
#elif defined(__APPLE__) || defined(__linux__)
    rusage usage{};
    if(getrusage(RUSAGE_SELF,&usage)==0){
#ifdef __APPLE__
        return usage.ru_maxrss/1048576.;
#else
        return usage.ru_maxrss/1024.;
#endif
    }
#endif
    return -1.;
}
struct Sample {
    int hz;
    double setup_us=0.,first=-1.,mass=0.,height=0.,cpu=0.;
    unsigned workers=0,actors=0,solves=0,broken=0;
    size_t peak_parts=0,peak_chips=0,bytes=0;
    std::vector<double> ticks;
    explicit Sample(int rate):hz(rate){}
    void print(Name scenario,int attempt){
        if(ticks.empty())throw std::runtime_error("Missing samples");
        double elapsed=0.;
        unsigned slow=0;
        for(double t:ticks){elapsed+=t;slow+=t>1.e6/hz;}
        // The steps that one picture at 60 per second has to wait for.
        std::vector<double> pictures;
        double picture=0.;
        for(size_t i=0;i<ticks.size();++i){
            picture+=ticks[i];
            if((i+1)*60/hz>i*60/hz){pictures.push_back(picture);picture=0.;}
        }
        std::sort(pictures.begin(),pictures.end());
        std::sort(ticks.begin(),ticks.end());
        const auto quantile=[&](double p){return ticks.at(size_t(std::ceil(p*ticks.size()))-1);};
        const double seconds=double(ticks.size())/hz;
        std::cout<<std::setprecision(9)<<scenario<<','<<hz<<','<<attempt<<','<<actors<<','<<workers
                 <<','<<setup_us*.001<<','<<ticks.size()<<','<<seconds<<','<<elapsed*.001/seconds
                 <<','<<seconds*1.e6/elapsed<<','<<quantile(.5)<<','<<quantile(.95)<<','<<quantile(.99)
                 <<','<<ticks.back()<<','<<slow<<','<<peak_memory()<<','<<solves<<','<<first
                 <<','<<peak_parts<<','<<peak_chips<<','<<broken<<','<<mass<<','<<height
                 <<','<<bytes<<','<<cpu/seconds
                 <<','<<pictures.at(pictures.size()/2)*.001<<','<<pictures.back()*.001<<std::endl;
    }
};
Mission plan(Name scenario,int hz){
    Mission m;
    m.aircraft="F-15C";m.loadout=3;m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    m.weather=Weather::clear;m.physics_hz=hz;m.fuel=.75;m.seed=20;
    if(scenario=="formation"){m.scenario=Scenario::formation;m.wingman="F-5A";return m;}
    if(scenario=="four" || scenario=="eight"){
        m.scenario=Scenario::formation;
        for(int i=0;i<(scenario=="four"?4:8);++i){
            auto& member=m.participants.emplace_back();
            member.aircraft=m.aircraft;
            member.loadout=m.loadout;
            member.control=i?Control::computer:Control::pilot;
        }
        return m;
    }
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.height=1250.;t.speed=230.;t.sink=0.;t.pitch=1.;
    if(scenario.starts_with("landing")){
        m.aircraft="H-6N";m.hour=14.4958333333333;
        t.height=9.;t.speed=82.;t.pitch=3.;t.bank=-9.;t.gear=true;t.flaps=.5;
        t.sink=scenario=="landing720"?7.20:7.21;
    }else if(scenario=="belly"){
        // Wheels up at 70 m/s, dry tanks nearly empty, the belly touches early.
        m.aircraft="B737-800";m.fuel=.3;
        t.height=2.6;t.speed=70.;t.pitch=6.;t.sink=3.;t.flaps=.5;t.power=0.;
    }else if(scenario.starts_with("skim")){
        t.crossing=true;t.offset=scenario=="skim7"?7.:scenario=="skim73"?7.3:8.;
        t.peer=TestConditions::Peer{"J-12",276.,0.,90.,0.,1.,1.};
    }else if(scenario=="residual"){
        m.aircraft="B737-800";
        t.crossing=true;t.height=70.;t.speed=130.;t.offset=-5.;
        t.peer=TestConditions::Peer{"F-15C",400.,0.,90.,0.,1.,.4};
    }
    return m;
}
Sample flight(Terrain& ground,Name scenario,int hz,unsigned workers){
    Sample report(hz);
    const auto start=Clock::now();
    auto m=plan(scenario,hz);
    World world("data/fdm",ground,m);
    FrameWorkers jobs(workers);
    report.setup_us=microseconds(start);
    report.workers=jobs.size();report.actors=unsigned(world.slots.size());
    const int count=int(std::lround(hz*(scenario.starts_with("landing")?1.1:1.5)));
    report.ticks.reserve(count);
    const auto cpu=cpu_ms();
    for(int i=0;i<count;++i){
        const auto before=Clock::now();
        world.step(jobs.size()?&jobs:nullptr);
        report.ticks.push_back(microseconds(before));
        if(std::abs(fixed_dt-world.step_dt)>1.e-12)throw std::runtime_error("Step duration drift");
        report.peak_parts=std::max(report.peak_parts,world.debris.size());
        size_t chips=0;
        for(const auto& cloud:world.wreckage)chips+=cloud.shards.size();
        report.peak_chips=std::max(report.peak_chips,chips);
        if(world.at(0).end!=End::shattered)report.solves+=world.at(0).systems.state().supply_samples;
        if(report.first<0.)for(const auto& e:world.history)
            if(e.name=="collision" || e.name=="touchdown" || e.name=="impact"){
                report.first=(e.tick+e.fraction)/hz;break;
            }
    }
    report.cpu=cpu_ms()-cpu;
    if(world.tick!=count || std::abs(world.time()*hz-count)>1.e-7)throw std::runtime_error("Dropped steps");
    report.broken=world.at(0).structure.broken_links();
    report.mass=world.at(0).flight.mass_kg;report.height=world.at(0).flight.altitude_m;
    if(!std::isfinite(report.mass+report.height))throw std::runtime_error("Non-finite end state");
    return report;
}
Sample packets(int hz,bool archive){
    Sample report(hz);
    const auto start=Clock::now();
    std::unique_ptr<void,decltype(&ac_close)> session(ac_open("data"),ac_close);
    auto* s=session.get();
    if(!s)throw std::runtime_error("Host session failed");
    const Json config{{"aircraft","F-15C"},{"weather",0},{"loadout",3},{"physicsHz",hz},{"seed",20},
                      {"sandbox",1},{"assist",false},{"assistLevel",0},{"testPitch",1.},
                      {"testHeight",1250.},{"testSpeed",230.},{"testSink",0.},{"fuel",.75}};
    const auto request=Json{{"op","start"},{"config",config}}.dump();
    const auto created=Json::parse(ac_request(s,request.c_str()));
    if(!created.at("ok").get<bool>())throw std::runtime_error(created.dump());
    report.actors=1+unsigned(created.at("peers").size());
    const auto body=Json{{"op","frame"},{"steps",1},{"archive",archive},{"packedDebris",true}}.dump();
    std::vector<float> field(size_t(ac_skin_field(s,0,nullptr,0)));
    report.setup_us=microseconds(start);
    const int count=int(std::lround(1.5*hz));
    report.ticks.reserve(count);
    const char* last=nullptr;
    const auto cpu=cpu_ms();
    for(int i=0;i<count;++i){
        const auto before=Clock::now();
        const char* members=nullptr;
        last=archive?ac_recorded_frame(s,body.c_str(),&members):ac_request(s,body.c_str());
        if(!last || (archive && !members))throw std::runtime_error("Incomplete snapshot");
        const auto floats=ac_skin_field(s,0,field.data(),int(field.size()));
        if(floats!=int(field.size()))throw std::runtime_error("Incomplete material field");
        report.bytes+=std::strlen(last)+(members?std::strlen(members):0)+field.size()*sizeof(float);
        report.ticks.push_back(microseconds(before));
    }
    report.cpu=cpu_ms()-cpu;
    const auto result=Json::parse(last);
    if(result.at("tick").get<int>()!=count)throw std::runtime_error("Packet clock drift");
    const auto& f=result.at("state");
    report.mass=f.at("mass").get<double>();report.height=f.at("altitude").get<double>();
    report.broken=f.at("broken").get<unsigned>();
    return report;
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        const Name scenario=argc>2?argv[2]:"all";
        const int hz=argc>3?std::stoi(argv[3]):live_physics_hz;
        const int repeat=argc>4?std::stoi(argv[4]):1;
        const char* env=std::getenv("PAC_FRAME_WORKERS");
        const unsigned workers=env?unsigned(std::clamp(std::atoi(env),0,int(max_frame_workers))):0;
        prefer_fast_core();
        if(hz<min_physics_hz || hz>max_physics_hz || repeat<1 ||
           (scenario!="all" && std::find(std::begin(scenarios),std::end(scenarios),scenario)==std::end(scenarios)))
            throw std::invalid_argument("Expected root, profile or all, physics Hz and repeat count");
        std::unique_ptr<Terrain> terrain;
        std::cout<<"case,hz,trial,actors,workers,setup_ms,steps,sim_s,ms_per_sim_s,realtime,"
            "p50_us,p95_us,p99_us,max_us,over_budget,peak_MiB,supply_samples,first_contact_s,"
            "peak_parts,peak_chips,links_broken,final_kg,altitude_m,snapshot_bytes,cpu_ms_per_sim_s,"
            "picture_p50_ms,picture_max_ms\n";
        for(int r=0;r<repeat;++r)for(auto key:scenarios){
            if(scenario!="all" && scenario!=key)continue;
            if(key=="frame" || key=="archive")packets(hz,key=="archive").print(key,r+1);
            else{
                if(!terrain)terrain=std::make_unique<Terrain>("data/terrain/strait.acd");
                flight(*terrain,key,hz,workers).print(key,r+1);
            }
        }
    }catch(const std::exception& ex){std::cerr<<ex.what()<<'\n';return 1;}
}
