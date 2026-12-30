// SPDX-License-Identifier: GPL-3.0-or-later
// Reproducible in-game observations for the handbook, separate from
// real-world references. Run with the project root and --write to refresh.
#include <aircombat/flight.hpp>
#include <json.hpp>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <cmath>
using namespace aircombat;
using Json=nlohmann::json;
namespace {
void require(bool value,const char *why){
    if(!value)throw std::runtime_error(why);
}
double shown(double x){return std::round(1000.*x)/1000.;}
Json measure(Terrain& atlas,const std::string& aircraft,int profile){
    Mission m;
    m.aircraft=aircraft;
    m.weather=Weather::clear;
    m.loadout=3;
    m.physics_hz=live_physics_hz;
    m.fuel=.5;
    m.assist=false;
    m.scenario=profile?Scenario::free:Scenario::runway;
    if(profile){
        m.test.kind=TestConditions::Kind::flight;
        m.test.pitch=0.;
        m.test.bank=profile==4?160.:0.;
        m.test.height=profile==3?8450.:profile==4?20.:750.;
        m.test.speed=profile==1?77.17:profile==4?90.:215.;
        m.test.sink=0.;
    }
    World w("data/fdm",atlas,m);
    auto& a=w.at(0);
    auto& s=a.escape;
    const bool ballistic=aircraft=="J-12" || aircraft=="Lightning-F6";
    require(s.fitted && (fit_for(a.spec).sustain==0.)==ballistic,"wrong recovery class");
    const auto altitude=a.flight.altitude_m;
    double launch=-1.,release=-1.,deploy=-1.,rise=0.,drogue=0.;
    const int duration=profile==0?12:profile==3?1:4;
    for(int i=0;i<duration*w.hz;++i){
        if(i<3)w.command(0,"eject");
        w.step();
        if(ballistic)require(s.burn==0.,"ballistic seat reported a running rocket");
        if(aircraft=="Lightning-F6"){
            if(s.chair_time<.5)require(s.drogue==0.,"timed drogue opened before release");
            if(s.chair_time<1.5)require(!s.separated,"timed seat separated early");
        }
        if(s.launched && launch<0.)launch=s.time;
        if(s.separated && release<0.)release=s.chair_time;
        if(s.inflation>=.96 && deploy<0.)deploy=s.chair_time;
        if(s.launched)rise=std::max(rise,s.person.point.alt-altitude);
        drogue=std::max(drogue,s.drogue);
        if(s.terminal())break;
    }
    require(s.launched && s.hood_lost,"missing canopy or launch");
    if(profile<3 && (profile!=0 || !ballistic))
        require(s.separated && deploy>release && s.burn==0.,"recovery sequence");
    if(profile==0){
        require(s.touchdown>0.,"stationary launch trajectory");
        require(s.phase==(ballistic?EscapePhase::lost:EscapePhase::landed),"stationary recovery envelope");
        if(ballistic)require(deploy<0. && s.crew.injury>0.,"insufficient inflation hid the ground shock");
    }
    if(profile==2)require(drogue>.9,"missing stabilizer");
    if(profile==3)require(!s.separated && s.person.point.alt>7000.,"high altitude delay");
    if(profile==4)require(s.phase==EscapePhase::lost && s.crew.injury>0.,"ground clearance ignored");
    if(profile==1 && aircraft=="F-15C"){
        require(drogue==0.,"slow branch deployed drogue");
        require(std::abs(release-.45)<.012 && std::abs(deploy-1.8)<.11,"ACES II timing regression");
    }
    std::cout<<aircraft<<" case "<<profile<<" separation "<<release
             <<" canopy "<<deploy<<" height gain "<<rise<<" touchdown "<<s.touchdown<<'\n';
    return {{"launch",shown(launch)},{"release",shown(release)},{"open",shown(deploy)},
        {"rise",shown(rise)},{"touchdown",shown(s.touchdown)},{"drogue",shown(drogue)},
        {"peakG",shown(s.peak)},{"injury",shown(s.crew.injury)},{"condition",s.crew.condition()},
        {"phase",int(s.phase)}};
}
}
int main(int argc,char** argv){
    try{
        if(argc<2)return 1;
        std::filesystem::current_path(argv[1]);
        Terrain atlas("data/terrain/strait.acd");
        const auto file="data/escape_trials.json";
        Json results=Json::object();
        for(const char *id:{"J-12","F-15C","F-20","J-7G","MiG-29A","J-10A","J-8I","F-CK-1A","H-6N","B-52H","Mirage-2000-5","Su-15TM","Lightning-F6"}){
            auto& rows=results[id]=Json::array();
            for(int profile=0;profile<5;++profile)rows.push_back(measure(atlas,id,profile));
        }
        if(argc==3 && std::string_view(argv[2])=="--write"){
            std::ofstream dst(file,std::ios::binary);
            dst<<results.dump(2)<<'\n';
            return dst.good()?0:1;
        }
        const auto reference=Json::parse(std::ifstream(file));
        for(auto& [key,rows]:results.items()){
            require(rows.size()==5 && reference.at(key).size()==rows.size(),"missing escape case");
            for(int i=0;i<5;++i){
                const auto& row=reference.at(key).at(i);
                require(rows.at(i).at("condition")==row.at("condition") &&
                        rows.at(i).at("phase")==row.at("phase"),"escape condition changed");
            }
            for(int i=0;i<3;++i)for(const char* field:{"launch","release","open","rise","touchdown"}){
                const auto delta=rows.at(i).at(field).get<double>()-reference.at(key).at(i).at(field).get<double>();
                require(std::abs(delta)<(std::string_view(field)=="rise"?.18:.055),"refresh handbook trial values");
            }
        }
    }catch(const std::exception& err){std::cerr<<err.what()<<'\n';return 1;}
    return 0;
}
