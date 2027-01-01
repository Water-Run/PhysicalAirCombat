// SPDX-License-Identifier: GPL-3.0-or-later
// Direct control through each type's own linkage, feel unit and computers.
// control_feel ROOT check | survey [TYPE] | rates TYPE
#include <aircombat/flight.hpp>
#include <aircombat/terrain.hpp>
#include <functional>
#include <future>
#include <iomanip>
#include <iostream>
#include <set>
#include <sstream>
#include <stdexcept>
using namespace aircombat;
namespace {
struct Trial {
    std::string type;
    double speed=300.,height=3000.,fuel=.6,stick=1.,seconds=4.;
    bool overrule=false,power=true,augmentation=true,bare=false;
    int hz=540;
    double roll=0.;
};
struct Outcome {
    double peak=1.,low=1.,alpha=0.,force=0.,position=0.,arm=1.,p=0.,surface=0.,last=1.;
    int broken=0;
    bool computing=false,dead=false,yielded=false;
};
Outcome fly(const std::string& root,const Trial& t){
    Terrain ground(root+"/data/terrain/strait.acd");
    Mission m;m.aircraft=t.type;m.weather=Weather::clear;m.physics_hz=t.hz;m.fuel=t.fuel;
    m.assist=false;m.bare_controls=t.bare;m.airborne=AirStart{};m.airborne->height=t.height;m.airborne->speed=t.speed;
    World w(root+"/data/fdm",ground,m);
    auto& a=w.at(0);
    InputFrame in;in.source=InputSource::stick;in.touch.throttle=a.initial.starting_power*.84;
    in.touch.roll=0.;in.touch.pitch=0.;
    if(!t.augmentation)w.command(0,"augmentation",0.);
    for(int i=0;i<w.hz;++i){w.issue(0,in);w.step();}
    if(!t.power){
        w.command(0,"power",0.);
        for(int k=1;k<=airframe(t.type).engine_count;++k)w.command(0,"engine"+std::to_string(k),0.);
    }
    in.touch.pitch=t.stick;in.touch.roll=t.roll;in.overrule=t.overrule;
    Outcome o;
    for(int i=0;i<int(w.hz*t.seconds);++i){
        w.issue(0,in);w.step();
        const auto& f=a.flight;const auto& c=a.systems.state().control_path;
        o.peak=std::max(o.peak,f.nz);o.low=std::min(o.low,f.nz);o.alpha=std::max(o.alpha,f.alpha_deg);
        o.p=std::max(o.p,std::abs(f.p_rad_s)*57.29578);
        if(std::abs(c.column.force_n)>std::abs(o.force))o.force=c.column.force_n;
        o.position=c.column.position;o.arm=c.column.arm;
        o.computing=c.computing;o.dead|=c.dead;o.yielded|=c.column.yielded;
        o.surface=a.systems.state().controls.pitch;o.last=f.nz;
    }
    o.broken=a.structure.broken_links();
    return o;
}

const char* const players[]={"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A","H-6N","J-12","B737-800",
    "B-52H","Mirage-2000-5","Su-15TM","Lightning-F6"};
bool heavy(const std::string& type){return airframe(type).role!=Role::fighter;}
ControlKit kit(const std::string& type){return control_kit(airframe(type));}
Trial at(const std::string& type,double stick,double fuel,bool overrule=false){
    Trial t;t.type=type;t.stick=stick;t.fuel=fuel;t.overrule=overrule;
    if(heavy(type)){t.speed=215.;t.height=8000.;}
    return t;
}
std::string describe(const Trial& t,const Outcome& o){
    std::ostringstream s;
    s<<std::fixed<<std::setprecision(2)<<t.type<<" stick "<<t.stick<<" fuel "<<t.fuel<<" V "<<t.speed<<" h "<<t.height<<" hz "<<t.hz
     <<(t.overrule?" overrule":"")<<(t.power?"":" dead")<<": g "<<o.low<<".."<<o.peak<<" last "<<o.last<<" alpha "<<o.alpha<<" force "<<o.force
     <<" N pos "<<o.position<<" arm "<<o.arm<<" surface "<<o.surface<<" broken "<<o.broken;
    return s.str();
}
std::vector<Outcome> all(const std::string& root,const std::vector<Trial>& trials){
    std::vector<Outcome> out(trials.size());
    // The step length is one variable for the whole process. Trials with
    // different rates must never run at the same time.
    std::set<int> rates;
    for(const auto& t:trials)rates.insert(t.hz);
    for(const int hz:rates){
        // Limit both open terrain files and native threads. A semaphore
        // inside async still started a thread for every waiting trial.
        std::vector<std::size_t> batch;
        for(std::size_t i=0;i<trials.size();++i)if(trials[i].hz==hz)batch.push_back(i);
        const auto workers=std::min<std::size_t>(6,batch.size());
        std::vector<std::future<void>> jobs;
        for(std::size_t slot=0;slot<workers;++slot)
            jobs.push_back(std::async(std::launch::async,[&,slot]{
                for(std::size_t k=slot;k<batch.size();k+=workers)
                    out[batch[k]]=fly(root,trials[batch[k]]);
            }));
        for(auto& job:jobs)job.get();
    }
    for(std::size_t i=0;i<out.size();++i)std::cout<<describe(trials[i],out[i])<<std::endl;
    return out;
}
void survey(const std::string& root,const std::string& only){
    std::vector<Trial> trials;
    for(const std::string type:players){
        if(!only.empty() && only!=type)continue;
        for(double fuel:{.05,.6})for(double stick:{.3,.6,1.,-1.})trials.push_back(at(type,stick,fuel));
        trials.push_back(at(type,1.,.6,true));
        auto slow=at(type,1.,.6);slow.speed=heavy(type)?135.:150.;slow.height=2000.;trials.push_back(slow);
        slow.overrule=true;trials.push_back(slow);
        auto dead=at(type,1.,.6);dead.power=false;trials.push_back(dead);
    }
    all(root,trials);
}

void need(bool ok,const std::string& what){if(!ok)throw std::runtime_error(what);}
void rig(){
    // The bench: no aircraft, only the grip, the feel unit and the linkage.
    for(const std::string type:players){
        const auto k=kit(type);
        if(k.path==ControlPath::wire)continue;
        const double gain=control_gain(type);
        double before=2.;
        for(double v=60.;v<=330.;v+=15.){
            const double q=.5*1.225*v*v;
            const auto c=move_column(k,gain,1.,v,q,0.,0.,false);
            need(std::abs(c.force_n)<=(k.wheel?two_hands_n:one_hand_n)+1.e-6,type+" pulls harder than a pilot can");
            need(c.output<=before+1.e-9,type+" gives more surface at a higher speed");
            need(std::abs(move_column(k,gain,1.,v,q,0.,0.,true).output)>=c.output-1.e-9,type+" yields when pulled harder");
            before=c.output;
        }
    }
}
void check(const std::string& root){
    rig();
    std::vector<Trial> trials;
    std::vector<std::function<void(const Outcome&)>> rules;
    const auto add=[&](Trial t,std::function<void(const Outcome&)> rule){trials.push_back(t);rules.push_back(std::move(rule));};
    for(const std::string type:players){
        const auto k=kit(type);const double limit=airframe(type).limit_g;
        for(double fuel:{.05,.6}){
            auto gentle=at(type,.3,fuel);gentle.seconds=2.;
            add(gentle,[=](const Outcome& o){
                need(!o.broken,type+" breaks with a third of the stick");
                if(k.path==ControlPath::wire || k.wheel)return;
                const double per_g=o.force/(o.peak-1.);
                need(per_g>93.4/(limit-1.)*.8 && per_g<249.1/(limit-1.),type+" stick force per g "+std::to_string(per_g));
            });
            add(at(type,1.,fuel),[=](const Outcome& o){
                if(k.path==ControlPath::wire)need(!o.broken && o.computing && o.peak<1.15*k.most_g,type+" computer lets the load run away");
                else if(k.wheel)need(!o.broken,type+" breaks with both hands on the wheel");
                else need(o.peak<2.*limit,type+" linkage passes too much surface");
            });
        }
        auto dead=at(type,1.,.6);dead.power=false;
        add(dead,[=](const Outcome& o){
            if(k.path==ControlPath::wire)need(o.dead && o.peak<2.,type+" answers the stick without power");
            else need(!o.dead && !o.computing && o.peak>1.9,type+" loses its linkage with the power");
        });
    }
    auto slow=at("MiG-29A",1.,.6);slow.speed=150.;slow.height=2000.;
    add(slow,[](const Outcome& o){need(o.alpha<27.,"MiG-29A goes past its stick pusher unasked");});
    slow.overrule=true;
    add(slow,[](const Outcome& o){need(o.alpha>30.,"MiG-29A pusher cannot be overruled");});
    add(at("Mirage-2000-5",1.,.6,true),[](const Outcome& o){need(o.peak>9.5 && !o.broken,"Mirage elastic stop cannot be passed");});
    // No published override: the key must change nothing.
    for(const char* type:{"J-10A","F-CK-1A"})add(at(type,1.,.6,true),[=](const Outcome& o){
        need(!o.broken && o.peak<1.15*kit(type).most_g,std::string(type)+" passes its computer");});
    // The game flies at 540 Hz. Sample both sides of it. At 240 Hz the J-10A
    // peak is 3.4 % high, with or without the computing cycle of its own.
    std::vector<std::size_t> rated;
    for(const char* type:{"J-10A","F-15C","Mirage-2000-5","J-7G"})for(int hz:{360,1080}){
        auto t=at(type,.6,.6);t.hz=hz;rated.push_back(trials.size());add(t,[](const Outcome&){});
    }
    auto raw=at("F-15C",.6,.6);raw.augmentation=false;
    add(raw,[](const Outcome& o){need(!o.computing && o.peak>3.,"F-15C linkage without CAS");});
    const auto out=all(root,trials);
    std::string faults;
    for(std::size_t i=0;i<out.size();++i)try{rules[i](out[i]);}
        catch(const std::exception& e){faults+=std::string("\n")+e.what()+"\n    "+describe(trials[i],out[i]);}
    for(std::size_t i=0;i<rated.size();i+=2){
        const double a=out[rated[i]].peak,b=out[rated[i+1]].peak;
        if(std::abs(a-b)>.03*b)faults+="\n"+trials[rated[i]].type+" peak load follows the step rate: "+std::to_string(a)+" against "+std::to_string(b);
    }
    if(!faults.empty())throw std::runtime_error(faults);
}
}
int main(int argc,char** argv){
    try{
        if(argc<3)throw std::runtime_error("control_feel ROOT check | survey [TYPE] | rates TYPE");
        if(std::string(argv[2])=="check")check(argv[1]);
        else if(std::string(argv[2])=="rates" && argc>3){
            // The same pull at several step rates, with and without the aircraft's own controls.
            std::vector<Trial> trials;
            for(bool bare:{false,true})for(int hz:{240,360,540,720,1080}){
                auto t=at(argv[3],bare?.15:.6,.6);t.hz=hz;t.bare=bare;trials.push_back(t);
            }
            all(argv[1],trials);
        }
        else survey(argv[1],argc>3?argv[3]:"");
    }catch(const std::exception& e){std::cerr<<"control feel: "<<e.what()<<'\n';return 1;}
}
