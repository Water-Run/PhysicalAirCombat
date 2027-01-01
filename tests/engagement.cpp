// SPDX-License-Identifier: GPL-3.0-or-later
// Computer pilots on both sides of an encounter, through the production
// world. Hits are neither required nor forced. The checks separate a state
// that stops the fight from the cases in which not fighting is correct.
#include <aircombat/flight.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <fstream>
#include <functional>
#include <future>
#include <iostream>
#include <json.hpp>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>
using namespace aircombat;

namespace {
void check(bool ok,const std::string& what){if(!ok)throw std::runtime_error(what);}
// A pair turning inside the same 2 km circle can fly past each other
// repeatedly without ever leaving it. Count a close pass only after the
// range has both closed and opened by the hysteresis distance. Require a
// bearing reversal and 2.5 km of relative travel between successive passes.
struct ClosePasses {
    static constexpr double near_m=2000., rearm_m=2500., swing_m=rearm_m-near_m;
    Vec previous{},approach{};
    double peak=-1.,bottom=0.,travel=0.,at_bottom=0.;
    bool closing=false;
    int count=0;
    void sample(Vec displacement){
        const double range=displacement.length();
        if(peak>=0.)travel+=(displacement-previous).length();
        previous=displacement;
        if(!closing){
            if(range>peak){peak=range;approach=displacement;}
            if(peak-range<swing_m)return;
            closing=true;
            bottom=range;
            at_bottom=travel;
        }
        if(range<bottom){bottom=range;at_bottom=travel;}
        if(range-bottom<swing_m)return;
        if(bottom<near_m && (count==0 || at_bottom>=rearm_m) && approach.dot(displacement)<0.){
            ++count;
            travel-=at_bottom;
        }
        closing=false;
        peak=range;
        approach=displacement;
    }
};

void pass_examples(){
    ClosePasses close,formation,parallel,far;
    for(double x:{-3500.,-900.,-120.,180.,1400.,900.,300.,-40.,-900.,-1600.,-500.,0.,800.}){
        close.sample({x,120.,0.});
        formation.sample({80.+x*.001,150.,0.});
        parallel.sample({std::abs(x),150.,0.});
        far.sample({x,2001.,0.});
    }
    check(close.count==3 && !formation.count && !parallel.count && !far.count,"close pass geometry");
}
struct Case {
    std::string own,opponent;
    Scenario scenario=Scenario::duel;
    double seconds=120.,height=0.;
    std::function<void(World&)> prepare;
};
struct Outcome {
    double closest=1.e9,lowest=1.e9,longest_blind=0.,ghost_error=0.;
    // Keep the original 2 km / 2.5 km range entries as a separate measure.
    int passes=0,crossings=0,ghosts=0;
    std::array<double,2> load{},fighting{};
    std::array<int,2> fired{},released{};
    std::array<bool,2> alive{true,true},returned{},switched{},echoes{};
    bool armed=false;
};
Outcome fly(const std::string& root,const Case& c){
    Terrain ground(root+"/data/terrain/strait.acd");
    Mission m;m.aircraft=c.own;m.opponent=c.opponent;m.scenario=c.scenario;
    m.weather=Weather::clear;m.physics_hz=120;
    if(c.height>0.){m.airborne=AirStart{};m.airborne->height=c.height;m.airborne->speed=200.;}
    World w(root+"/data/fdm",ground,m);
    w.set_control(0,Control::computer);
    if(c.prepare)c.prepare(w);
    Outcome out;
    ClosePasses close;
    bool open=true,met=false;
    std::array<double,2> blind{};
    size_t seen=0;
    for(int i=0;i<w.hz*c.seconds && w.at(0).alive() && w.at(1).alive();++i){
        w.step();
        const auto relative=Vec::between(w.at(0).geo(),w.at(1).geo());
        close.sample(relative);
        const double range=relative.length();
        out.closest=std::min(out.closest,range);
        met=met || range<2000.;
        if(open && range<2000.){++out.passes;open=false;}
        if(range>2500.)open=true;
        for(int k=0;k<2;++k){
            const auto& a=w.at(k);
            out.lowest=std::min(out.lowest,a.flight.agl_m);
            out.armed=out.armed || a.avionics.armed;
            out.returned[k]=out.returned[k] || a.task.behavior=="return";
            // Own radar echoes only. The formation link carries no signal.
            out.switched[k]=out.switched[k] || a.avionics.radar;
            for(const auto& contact:a.avionics.contacts)out.echoes[k]=out.echoes[k] || contact.signal>0.;
            blind[k]=a.avionics.target()?0.:blind[k]+1./w.hz;
            if(met)out.longest_blind=std::max(out.longest_blind,blind[k]);
            if(a.task.behavior=="turn"){out.load[k]+=a.flight.nz/w.hz;out.fighting[k]+=1./w.hz;}
            if(a.task.behavior=="search" && a.task.sighting){
                // The remembered track, never the actual aircraft. Decisions
                // run at 20 Hz: the point may lag by one such interval.
                const auto& s=*a.task.sighting;
                const double age=std::min(w.time()-a.task.sighted,8.);
                const Geo expected=(s.velocity*age).added_to(s.position);
                out.ghost_error=std::max(out.ghost_error,Vec::between(expected,a.task.waypoint).length());
                out.ghosts+=Vec::between(a.task.waypoint,w.at(1-k).geo()).length()>150.;
            }
        }
        for(;seen<w.history.size();++seen){
            const auto& e=w.history[seen];
            if(e.actor<0 || e.actor>1)continue;
            out.fired[e.actor]+=e.name=="gun";out.released[e.actor]+=e.name=="release";
        }
    }
    out.crossings=close.count;
    for(int k=0;k<2;++k){out.alive[k]=w.at(k).alive();out.load[k]/=std::max(1.e-9,out.fighting[k]);}
    return out;
}
void print(const Case& c,const Outcome& o){
    std::cout<<c.own<<" / "<<c.opponent<<" scenario "<<int(c.scenario)<<" height "<<c.height<<": closest "<<o.closest
             <<" m, range entries "<<o.passes<<", crossings "<<o.crossings<<", longest without contact "<<o.longest_blind<<" s, load in turns "
             <<o.load[0]<<" / "<<o.load[1]<<", gun "<<o.fired[0]<<" / "<<o.fired[1]<<", released "<<o.released[0]
             <<" / "<<o.released[1]<<", return "<<o.returned[0]<<" / "<<o.returned[1]<<", lowest "<<o.lowest
             <<" m, remembered "<<o.ghosts<<"\n";
}
// The lead simply flies on. The opponent turns round after the first pass and
// has to run it down again. Drag must be put away while it does.
struct Pursuit {double nearest=1.e9,braked=0.,seconds=0.;bool downed=false,empty=false;};
Pursuit pursue(const std::string& root,const std::string& lead,const std::string& opponent){
    Terrain ground(root+"/data/terrain/strait.acd");
    Mission m;m.aircraft=lead;m.opponent=opponent;m.scenario=Scenario::duel;m.weather=Weather::clear;m.physics_hz=120;
    World w(root+"/data/fdm",ground,m);
    Pursuit out;
    const auto& target=w.at(0);
    const auto& hunter=w.at(1);
    double held=0.;
    for(int i=0;i<w.hz*100 && target.alive() && hunter.alive();++i){
        w.step();
        out.seconds=w.time();
        const auto& c=hunter.commands;
        held=c.speed_brake>.1 && c.stick.throttle>.7?held+1./w.hz:0.;
        out.braked=std::max(out.braked,held);
        // Out of ammunition it may leave.
        if(hunter.task.behavior=="return"){out.empty=true;break;}
        if(w.time()<25.)continue;
        out.nearest=std::min(out.nearest,Vec::between(target.geo(),hunter.geo()).length());
        if(out.nearest<1000.)break;
    }
    out.downed=!target.alive();
    return out;
}
void disarm(World& w,int id){
    auto& v=w.at(id).avionics;
    v.gun_rounds=0;
    for(auto& mount:v.mounts)if(!mount.tank()){mount.store=Weapon::none;mount.state=Rack::empty;}
}
}

int main(int argc,char** argv)try{
    pass_examples();
    const std::string root=argc>1?argv[1]:".";
    const std::vector<Case> cases{
        {"J-12","F-5A",Scenario::duel,150.,0.,{}},
        {"J-12","F-5A",Scenario::bvr,130.,0.,{}},
        {"Lightning-F6","MiG-21bis",Scenario::duel,150.,0.,{}},
        {"J-12","F-5A",Scenario::duel,100.,500.,{}},
        {"J-7G","F-5A",Scenario::acm,60.,0.,{}},
        // Valid reasons not to fight.
        {"J-12","F-5A",Scenario::duel,45.,0.,[](World& w){disarm(w,0);disarm(w,1);}},
        {"J-12","F-5A",Scenario::free,45.,0.,{}},
    };
    std::vector<std::future<Outcome>> jobs;
    for(const auto& c:cases)jobs.push_back(std::async(std::launch::async,[&,c]{
        if(c.scenario!=Scenario::free)return fly(root,c);
        // Outside an encounter the computer pilot keeps its weapons safe.
        Terrain ground(root+"/data/terrain/strait.acd");
        Mission m;m.aircraft=c.own;m.weather=Weather::clear;m.physics_hz=120;
        World w(root+"/data/fdm",ground,m);
        w.set_control(0,Control::computer);
        Outcome out;
        for(int i=0;i<w.hz*c.seconds;++i){w.step();out.armed=out.armed||w.at(0).avionics.armed||w.at(0).avionics.trigger;}
        out.alive[0]=w.at(0).alive();
        return out;
    }));
    std::vector<Outcome> result;
    for(auto& job:jobs)result.push_back(job.get());
    for(size_t i=0;i<cases.size();++i)print(cases[i],result[i]);

    const auto& duel=result[0];
    check(duel.crossings>=3,"a pass ended the encounter");
    check(duel.longest_blind<30.,"computer pilot lost the opponent for good");
    check(duel.load[0]>3.5 && duel.load[1]>3.5,"turning fight flown as a level cruise turn");
    check(duel.ghosts>0 && duel.ghost_error<15.,"search does not follow the last own observation");
    // Neither type carries a radar. Both must fly towards each other until
    // they can see one another.
    check(result[1].closest<2000.,"opponents without radar flew apart");
    // A computer pilot has the sensors of its aircraft and no others.
    for(int i:{0,1,3})for(int k=0;k<2;++k)
        check(!result[i].switched[k] && !result[i].echoes[k],"radar contact without a radar");
    for(int k=0;k<2;++k)check(result[2].switched[k] && result[2].echoes[k],"fitted radar left unused");
    check(result[2].passes>=3 && result[2].longest_blind<30.,"interceptor pair stopped fighting");
    // The low start leaves no room below. Nobody may dive into the ground.
    check(result[3].alive[0] && result[3].alive[1] && result[3].lowest>80. && result[3].passes>=2,"low fight");
    int events=0;
    for(int i=0;i<5;++i){
        events+=result[i].fired[0]+result[i].fired[1]+result[i].released[0]+result[i].released[1];
        check(result[i].closest>10.,"computer pilots collided");
    }
    check(events>0,"no pair produced a weapon event");
    const auto& empty=result[5];
    check(empty.returned[0] && empty.returned[1] && empty.fired[0]+empty.fired[1]+empty.released[0]+empty.released[1]==0,
          "aircraft without ammunition stayed in the fight");
    check(!result[6].armed && result[6].alive[0],"free flight armed its weapons");

    std::vector<std::string> fighters;
    std::ifstream file(root+"/data/fleet.json");
    const auto fleet=nlohmann::json::parse(file);
    for(const auto& [id,type]:fleet.items())if(type.value("role","fighter")=="fighter")fighters.push_back(id);
    // One airliner lead for every fourth type: a slower, larger target.
    std::vector<std::pair<std::string,std::string>> pairs;
    for(size_t i=0;i<fighters.size();++i){
        pairs.push_back({"F-15C",fighters[i]});
        if(i%4==0)pairs.push_back({"B737-800",fighters[i]});
    }
    std::vector<Pursuit> chases(pairs.size());
    std::atomic<size_t> next=0;
    std::vector<std::thread> crew;
    const size_t hands=std::min<size_t>(chases.size(),std::max(1u,std::thread::hardware_concurrency()/3));
    std::vector<std::exception_ptr> faults(hands);
    for(size_t n=0;n<hands;++n)crew.emplace_back([&,n]{
        try{for(size_t i;(i=next++)<chases.size();)chases[i]=pursue(root,pairs[i].first,pairs[i].second);}
        catch(...){faults[n]=std::current_exception();}
    });
    for(auto& hand:crew)hand.join();
    for(const auto& fault:faults)if(fault)std::rethrow_exception(fault);
    std::string late;
    for(size_t i=0;i<chases.size();++i){
        const auto& c=chases[i];
        std::cout<<pairs[i].second<<" behind "<<pairs[i].first<<": nearest "<<c.nearest<<" m after "
                 <<c.seconds<<" s, brakes against power "<<c.braked<<" s"<<(c.downed?", lead lost":c.empty?", spent":"")<<"\n";
        if(c.braked>1.5 || (c.nearest>=1000. && !c.downed && !c.empty))late+=" "+pairs[i].second;
    }
    check(late.empty(),"cannot run down a target in straight flight:"+late);
    std::cout<<"engagement OK\n";
}catch(const std::exception& e){std::cerr<<"Failure: "<<e.what()<<'\n';return 1;}
