// SPDX-License-Identifier: GPL-3.0-or-later
// The handbook bench. Every installed engine runs its own flight model, and
// the acoustic mixer hears that state through the packet the player gets.
#include <aircombat/acoustic_field.hpp>
#include <aircombat/acoustics.hpp>
#include <aircombat/bench.hpp>
#include <aircombat/interface.h>
#include "audio_capture.hpp"
#include <json.hpp>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <numbers>
#include <set>
#include <vector>
using namespace aircombat;
using Json=nlohmann::json;

static int failures=0;
static void check(bool good,const std::string& what){
    if(!good){++failures;std::cerr<<"FAILED "<<what<<'\n';}
}
static void hold(EngineBench& rig,const BenchSetting& s,int seconds){
    for(int i=0;i<seconds;++i)rig.run(s,1.);
}
// Amplitude of one frequency, Hann window, mono sum.
static double line(const std::vector<audio::Stereo>& wave,double hz){
    double re=0.,im=0.;
    const double n=double(wave.size());
    for(std::size_t i=0;i<wave.size();++i){
        const double w=.5-.5*std::cos(2.*std::numbers::pi*i/n);
        const double x=w*(wave[i].left+wave[i].right);
        const double a=2.*std::numbers::pi*hz*i/audio::sample_rate;
        re+=x*std::cos(a);im+=x*std::sin(a);
    }
    return std::hypot(re,im)/n;
}
static double level(const std::vector<audio::Stereo>& wave){
    double sum=0.;
    for(const auto& v:wave)sum+=v.left*v.left+v.right*v.right;
    return 10.*std::log10(sum/(2.*wave.size())+1.e-20);
}

int main(int argc,char** argv){
    if(argc<2)return 2;
    try{
        std::filesystem::current_path(argv[1]);
        std::ifstream input("data/fleet.json");
        const auto fleet=Json::parse(input);
        std::set<std::string> seen;
        for(const auto& [model,entry]:fleet.items()){
            const std::string engine=entry.at("engines").at(0).at("id");
            if(!seen.insert(engine).second)continue;
            EngineBench rig("data/fdm",model);
            check(rig.idle()>20. && rig.limit()>rig.idle()+8. && rig.limit()<100.5,engine+" governed range");
            BenchSetting s;
            s.altitude_m=rig.ceiling_m()*.5;
            double prior=-1.e9,peak=0.;
            for(double speed:{.2,.5,.8,1.}){
                s.speed=speed;
                hold(rig,s,40);
                const auto& e=rig.engine();
                peak=std::max(peak,e.n1);
                if(rig.type().units[0].type!=PropulsionType::piston)
                    check(std::abs(e.n2-(rig.idle()+speed*(rig.limit()-rig.idle())))<.05,engine+" missed the demanded speed");
                check(e.thrust_n>prior && e.fuel_kg_h>0. && !e.afterburner,engine+" thrust is not monotonic");
                prior=e.thrust_n;
            }
            check(peak<104.,engine+" overspeed");
            const auto dry=rig.engine();
            if(rig.ceiling_m()>0.){
                auto high=s;high.altitude_m=rig.ceiling_m();
                hold(rig,high,20);
                // A turboprop is flat rated low down. Its propeller still thins.
                check(rig.engine().thrust_n<(rig.type().shafts()?1.:.97)*dry.thrust_n,engine+" ignored thin air");
                hold(rig,s,20);
            }
            if(!rig.type().shafts()){
                auto choked=s;choked.recovery=.8;
                hold(rig,choked,20);
                check(rig.engine().thrust_n<.93*dry.thrust_n && rig.engine().fuel_kg_h<.95*dry.fuel_kg_h &&
                      std::abs(rig.engine().n2-dry.n2)<.05,engine+" ignored the intake loss");
                hold(rig,s,20);
            }
            auto warm=s;warm.warm_c=30.;
            hold(rig,warm,10);
            check(rig.air().sound_mps>1.03*std::sqrt(1.4*287.05*(273.15+rig.air().static_air_c-30.)),engine+" cell temperature");
            check(std::abs(rig.engine().egt_c-dry.egt_c)<1. || rig.engine().egt_c>dry.egt_c+20.,engine+" exhaust temperature");
            auto wet=s;wet.reheat=1.;
            hold(rig,wet,12);
            check(rig.engine().afterburner==rig.type().units[0].augmented,engine+" reheat");
            if(rig.type().units[0].augmented){
                check(rig.engine().thrust_n>1.15*dry.thrust_n && rig.engine().fuel_kg_h>1.5*dry.fuel_kg_h,engine+" reheat thrust");
                wet.speed=.7;hold(rig,wet,12);
                check(!rig.engine().afterburner && rig.reheat()==0.,engine+" reheat below full speed");
            }
        }
        std::cout<<seen.size()<<" engines on the bench\n";

        // The same request and packet as the handbook. The tones have to sit
        // where the solved shaft speed puts them, in revolutions per second.
        std::unique_ptr<void,decltype(&ac_close)> sim(ac_open("data"),ac_close);
        if(!sim)throw std::runtime_error("Simulator did not start");
        const auto ask=[&](const Json& j){return Json::parse(ac_request(sim.get(),j.dump().c_str()));};
        check(!ask({{"op","engine_bench"},{"seconds",.1}}).at("ok").get<bool>(),"bench without an engine");
        check(!ask({{"op","engine_bench"},{"aircraft","MiG-29A"},{"speed",3.}}).at("ok").get<bool>(),"unchecked demand");
        struct Take { double line_hz=0.,db=0.; std::vector<audio::Stereo> wave; };
        const auto take=[&](const char* name,Json setting,double azimuth=90.,double range=25.,const char* model="MiG-29A"){
            audio::Scene mix("data");
            setting["op"]="engine_bench";
            auto start=setting;start["aircraft"]=model;
            auto packet=ask(start);
            setting["seconds"]=1.;
            for(int i=0;i<40;++i)packet=ask(setting);
            setting["seconds"]=1./30.;
            const auto at=packet.at("mount");
            const double a=azimuth*std::numbers::pi/180.;
            const audio::Observer ear{{double(at[0])+range*std::sin(a),double(at[1]),double(at[2])-range*std::cos(a)},
                                      {std::cos(a),0.,std::sin(a)},{},false};
            Take result;
            std::vector<audio::Stereo> block(audio::sample_rate/30);
            // Six seconds separate a steady tone from the noise beside it.
            for(int i=0;i<225;++i){
                packet=ask(setting);
                mix.listen(packet.dump(),ear);
                mix.mix(block);
                if(i>=45)result.wave.insert(result.wave.end(),block.begin(),block.end());
            }
            const auto motor=packet.at("own").at("motors").at(0);
            // M53 shaft order, or the passage of the 24 fan blades of a CFM56-7B.
            result.line_hz=std::string(model)=="B737-800"?24.*5175./60.*double(motor.at(0)):double(motor.at(8))/60.;
            result.db=level(result.wave);
            if(argc>2)sound_test::write_wav(std::filesystem::path(argv[2])/(std::string(name)+".wav"),result.wave);
            std::cout<<name<<"  n2 "<<motor.at(3)<<"  line "<<result.line_hz<<" Hz  "<<result.db<<" dB  thrust "<<motor.at(7)<<'\n';
            return result;
        };
        for(const char* model:{"Mirage-2000C","B737-800"}){
            const auto low=take((std::string(model)+"-half").c_str(),{{"speed",.5}},0.,25.,model);
            const auto top=take((std::string(model)+"-full").c_str(),{{"speed",1.}},0.,25.,model);
            for(const auto* pair:{&low,&top}){
                const auto& other=pair==&low?top:low;
                const double own=line(pair->wave,pair->line_hz),stray=line(pair->wave,other.line_hz);
                std::cout<<"  line "<<own<<" against "<<stray<<'\n';
                check(own>2.5*stray,std::string(model)+" rotor line did not follow the shaft");
            }
        }
        const auto slow=take("half",{{"speed",.4}}),fast=take("full",{{"speed",1.}});
        check(fast.db>slow.db+4.,"speed did not change the level");
        const auto wet=take("reheat",{{"speed",1.},{"reheat",1.}});
        check(wet.db>fast.db+1.,"reheat is not audible");
        const auto choked=take("choked",{{"speed",1.},{"recovery",.6}});
        check(choked.db<fast.db-.4,"intake loss is not audible");
        const auto high=take("high",{{"speed",1.},{"altitude",9000.}});
        check(high.db<fast.db-3.,"thin air is not audible");
        const auto far=take("far",{{"speed",1.}},90.,200.);
        check(far.db<fast.db-6.,"distance is not audible");
        const auto ahead=take("ahead",{{"speed",1.}},0.),behind=take("behind",{{"speed",1.}},180.);
        check(behind.db>ahead.db+2.,"intake and plume radiate alike");
        const auto world=ask({{"op","frame"},{"steps",1}});
        check(!world.at("ok").get<bool>(),"the bench opened a world");
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
    return failures?1:0;
}
