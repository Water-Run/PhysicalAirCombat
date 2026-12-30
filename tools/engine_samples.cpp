// SPDX-License-Identifier: GPL-3.0-or-later
// Offline handbook samples. Exercise the installed dynamics and acoustic
// mixer without depending on a sound card or modifying the player's sortie.
#include <aircombat/acoustics.hpp>
#include <aircombat/interface.h>
#include "audio_capture.hpp"
#include <json.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <set>
using namespace aircombat::audio;
using Json=nlohmann::json;
namespace fs=std::filesystem;

static Json frame(void* sim,const Json& request) {
    const auto response=Json::parse(ac_request(sim,request.dump().c_str()));
    if (!response.at("ok").get<bool>())throw std::runtime_error(response.value("error","No simulator reply"));
    return response;
}

int main(int argc,char** argv){
    if(argc<4) return 2;
    try {
        fs::current_path(argv[1]);
        std::unique_ptr<void,decltype(&ac_close)> sim(ac_open("data"),ac_close);
        if(!sim)throw std::runtime_error("Simulator did not start");
        std::ifstream input("data/fleet.json");
        const auto fleet=Json::parse(input);
        fs::path folder(argv[2]);
        fs::create_directories(folder);
        Scene mix("data");
        std::set<std::string> seen;
        for(int arg=3;arg<argc;++arg){
            const std::string model=argv[arg];
            const std::string engine=fleet.at(model).at("engines").at(0).at("id");
            if(!seen.insert(engine).second)continue;
            if(engine.find_first_not_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-")!=std::string::npos)throw std::runtime_error("Invalid engine id");
            Json cfg={{"aircraft",model},{"physicsHz",540},{"scenario",2},{"loadout",3},{"runway",0},
                {"weather",0},{"seed",49},{"fuel",.75},{"assist",false}};
            // AI-only airframes have no pilot input. Use the game's
            // constant-power bench instead of silently substituting a jet.
            const auto setup=Json::parse(ac_request(sim.get(),Json{{"op","start"},{"config",cfg}}.dump().c_str()));
            const bool ai=!setup.at("ok").get<bool>();
            auto state=setup;
            if(ai){
                if(setup.value("error","")!="AI-only seat")throw std::runtime_error(model+" "+setup.dump());
                cfg.update(Json{{"scenario",0},{"sandbox",1},{"testHeight",2200.},{"testSpeed",178.},{"testPower",.7},{"testSink",0.}});
                state=frame(sim.get(),{{"op","start"},{"config",cfg}});
            }
            const int hz=state.at("hz");
            const int fps=30;
            if(hz%fps)throw std::runtime_error("Sample clock mismatch");
            const Observer ear{{12,1.5,19},{1,0,0},{},false};
            std::vector<Stereo> samples;
            mix.clear();
            double low=2.,high=0.,rms=0.;
            for(int i=0;i<=fps*9;++i) {
                const double t=double(i)/fps;
                if(i)state=frame(sim.get(),{{"op","frame"},{"steps",hz/fps},
                    {"axes",{{"throttle",t<1.25 || t>=6.0?.08:.82},{"brake",1.}}}});
                // One operating engine on a fixed outdoor stand. Retain the
                // actual speed, pressure, fuel flow and rotor state, removing
                // other motors, motion, communications and the rolling bed.
                const auto motor=state.at("own").at("motors").at(0);
                const double n1=motor.at(0);
                low=std::min(low,n1); high=std::max(high,n1);
                const Json pose={{"id",model},{"slot",0},{"position",{25.,119.,0.}},
                    {"velocity",{0.,0.,0.}},{"angles",{0.,0.,0.}},{"motors",Json::array({motor})},{"canopy",0.}};
                auto air=state.at("state");
                air["wind"]={0.,0.,0.};air["qbar"]=0.;air["agl"]=1.5;
                const Json packet={{"own",pose},{"state",air},{"tick",state.at("tick")},{"hz",hz}};
                mix.listen(packet.dump(),ear);
                if(!i){mix.mix({});continue;}
                const auto before=samples.size();
                samples.resize(before+sample_rate/fps);
                mix.mix(std::span(samples).subspan(before));
            }
            for(size_t j=0;j<samples.size();++j){
                auto& v=samples[j];
                const double env=std::min({1.,j/2400.,(samples.size()-j)/9600.});
                v.left*=env;v.right*=env;
                rms+=v.left*v.left+v.right*v.right;
            }
            rms=std::sqrt(rms/(2.*samples.size()));
            if(!(rms>.0002))throw std::runtime_error("Silent sample "+engine);
            sound_test::write_wav(folder/(engine+".wav"),samples);
            std::cout<<(ai?"cruise ":"ground ")<<model<<" "<<engine<<" "<<low<<" "<<high<<" "<<rms<<std::endl;
        }
    }catch(const std::exception& e){std::cerr<<e.what()<<std::endl;return 1;}
}
