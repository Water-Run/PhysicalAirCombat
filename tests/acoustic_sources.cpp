// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/acoustic_field.hpp>
#include <aircombat/acoustics.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/interface.h>
#include "audio_capture.hpp"
#include <json.hpp>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <vector>

using namespace aircombat;
using namespace aircombat::audio;
namespace fs=std::filesystem;
using Json=nlohmann::json;

namespace {
fs::path output;
constexpr int block=sample_rate/60;
void require(bool ok,const char* reason){
    if(!ok)throw std::runtime_error(reason);
}

struct Recording{
    std::vector<Stereo> samples;
    double left{},right{},peak{},slope{};
    long first=-1;
    Metrics metrics{};

    void capture(Scene& scene,int count=block){
        auto start=samples.size();
        samples.resize(start+count);
        scene.mix(std::span(samples).subspan(start));
        for(std::size_t i=start;i<samples.size();++i){
            const auto& s=samples[i];
            const double level=std::max(std::abs(s.left),std::abs(s.right));
            require(std::isfinite(s.left+s.right) && level<.904,"PCM clipped or non-finite");
            if(first<0 && level>.000001)first=long(i);
            peak=std::max(peak,level);
            left+=s.left*s.left;right+=s.right*s.right;
            if(i){
                const double change=s.left+s.right-samples[i-1].left-samples[i-1].right;
                slope+=change*change;
            }
        }
        metrics=scene.metrics();
    }
    double rms()const{return std::sqrt((left+right)/(2.*samples.size()));}
    bool same(const Recording& other)const{
        return samples.size()==other.samples.size() && std::equal(samples.begin(),samples.end(),other.samples.begin(),
            [](Stereo a,Stereo b){return a.left==b.left && a.right==b.right;});
    }
    void report(std::string name)const{
        std::cout<<name<<" first="<<first<<" rms="<<rms()<<" peak="<<peak
                 <<" L/R="<<left<<"/"<<right<<" contacts="<<metrics.contacts<<" pulse="<<metrics.pressure_pulses
                 <<" modeHz="<<metrics.mode_hz<<" plateHz="<<metrics.plate_hz<<" loss="<<metrics.plate_loss
                 <<" drops="<<metrics.dropped<<"\n";
        if(!output.empty())sound_test::write_wav(output/(name+".wav"),samples);
    }
};

const Geo site{25.,119.,900.};
Json position(Vec p={}){
    const auto q=p.added_to(site);
    return Json::array({q.lat,q.lon,q.alt});
}
Json base(int tick){
    Json own={{"id","F-20"},{"slot",0},{"position",position()},{"velocity",{0.,0.,0.}},
              {"angles",{0.,0.,0.}},{"motors",Json::array()},{"canopy",0.}};
    Json s={{"staticPa",101325.},{"airC",15.},{"soundMps",340.},{"humidity",.5},
            {"wind",{0.,0.,0.}},{"agl",900.},{"qbar",0.}};
    return {{"own",own},{"state",s},{"tick",tick},{"hz",480}};
}
Json event(const char* kind,double value=0.){
    return {{"actor",0},{"key",kind},{"part",5},{"position",position()},{"seq",1},
            {"tick",120},{"fraction",.5},{"timeMs",251},{"value",value}};
}

template<class Write>
Recording render(Scene& scene,std::string name,Write edit,int frames=114){
    scene.clear();
    Recording recording;
    for(int i=0;i<=frames;++i){
        Json packet=base(i*8);
        Observer eye{{0,0,16},{1,0,0},{},false};
        edit(i,packet,eye);
        scene.listen(packet.dump(),eye);
        if(i==0)scene.mix({});
        else recording.capture(scene);
    }
    recording.report(name);
    return recording;
}

void impacts(Scene& scene){
    auto collision=[&](const char* name,SectionMaterial material,double work,double kg,double opening,Vec point=Vec{}){
        return render(scene,name,[&](int i,Json& packet,Observer& eye){
            eye.offset={0.,0.,5.};
            if(i!=16 && i!=17)return; // same sequence appears twice
            auto e=event("impact");
            e["workJ"]=work;
            e["received"]=Json::array({{{"part",5},{"workJ",work},{"openingM2",opening}}});
            e["resonator"]={{"density",material.density},{"youngPa",material.young},{"yieldPa",material.yield},
                {"ductility",material.ductility},{"half",{.5,.12,.25}},{"massKg",kg},
                {"impact",{point.x,point.y,point.z}}};
            packet["events"]=Json::array({e});
        });
    };
    const auto& type=airframe("MiG-29A");
    const auto aluminium=section_material(type,WingL),steel=section_material(type,GearL);
    const auto quiet=collision("contact-zero",aluminium,0.,24.,0.);
    const auto light=collision("contact-light",aluminium,212.,24.,0.);
    const auto hard=collision("contact-aluminium",aluminium,36000.,24.,0.);
    const auto strut=collision("contact-steel",steel,36000.,24.,0.);
    const double same_gauge=24.*steel.density/aluminium.density;
    const auto gauge=collision("contact-steel-same-gauge",steel,36000.,same_gauge,0.);
    const auto edge=collision("contact-offset",aluminium,36000.,24.,0.,{.32,0.,.11});
    const auto torn=collision("contact-torn",aluminium,36000.,24.,.27);
    const auto repeat=collision("contact-repeat",aluminium,36000.,24.,0.);
    require(quiet.peak==0. && light.rms()>0. && hard.rms()>2.*light.rms(),"contact not driven by work");
    require(hard.metrics.contacts==1 && hard.metrics.pressure_pulses==0,"mechanical contact duplicated or detonated");
    require(hard.metrics.mode_hz>1.25*strut.metrics.mode_hz && torn.metrics.mode_hz<hard.metrics.mode_hz,
            "material/remaining area did not affect the mode");
    require(!hard.same(strut) && hard.same(repeat),"contact replay mismatch");
    require(!hard.same(edge) && hard.metrics.plate_hz>0. && strut.metrics.plate_hz>0.,"contact point ignored");
    require(std::abs(hard.metrics.plate_loss-strut.metrics.plate_loss)>.1,"identical modal tails");
    const auto plate=plate_modes(aluminium,{.5,.12,.25},{},24.,0.,0.,{});
    const auto other=plate_modes(steel,{.5,.12,.25},{},same_gauge,0.,0.,{});
    require(std::abs(plate.gauge_m-other.gauge_m)<1.e-9,"equal gauge control diverged");
    require(std::abs(gauge.metrics.mode_hz/hard.metrics.mode_hz-1.)<.05,"arbitrary material pitch shift");
    double total=0.;
    for(const auto& mode:plate.modes)total+=mode.weight*mode.weight;
    require(std::abs(total-1.)<1.e-6,"duplicated mode budget");
    require(std::abs(plate.modes[1].hz/plate.modes[0].hz-
            std::round(plate.modes[1].hz/plate.modes[0].hz))>.001,"plate collapsed to exact harmonics");
    const auto first=bending_mode(aluminium,{.5,.12,.25},24.,36000.);
    require(std::abs(first.elastic_j+first.friction_j-36000.)<1.e-8,"double-counted modal energy");
}

void propagation(Scene& scene){
    auto pressure=[&](const char* name,double pa,double wind,double heat,bool inside=false,double canopy=0.,double hole=0.){
        return render(scene,name,[&](int i,Json& packet,Observer& eye){
            eye.offset={102.,0.,0.};eye.inside=inside;
            packet["state"]["wind"]={0.,wind,0.};
            packet["state"]["staticPa"]=pa;
            packet["own"]["canopy"]=canopy;
            if(hole>0.)packet["own"]["damage"]=Json::array({{{"id",Nose},{"openedM2",hole}}});
            if(i!=16)return;
            auto e=event("fuel_flash",.39);
            e["sourceJ"]=heat;
            packet["events"]=Json::array({e});
        });
    };
    for(double wind:{-24.,0.,24.}){
        auto wave=pressure(wind==0.?"flash-still":wind>0.?"flash-downwind":"flash-upwind",101325.,wind,1.85e6);
        const double expected=(120.5/480.+102./(340.+wind))*sample_rate;
        std::cout<<"wind="<<wind<<" onset error samples="<<wave.first-expected<<"\n";
        require(std::abs(wave.first-expected)<5. && wave.metrics.pressure_pulses==1,"subtick or wind arrival incorrect");
    }
    const auto thin=pressure("flash-thin",29000.,0.,1.85e6);
    const auto dense=pressure("flash-dense",101325.,0.,1.85e6);
    const auto weak=pressure("flash-small",101325.,0.,18000.);
    const auto closed=pressure("flash-closed",101325.,0.,1.85e6,true);
    const auto open=pressure("flash-open",101325.,0.,1.85e6,true,1.);
    const auto breach=pressure("flash-breached",101325.,0.,1.85e6,true,0.,.37);
    require(thin.rms()<dense.rms() && thin.metrics.pulse_s>dense.metrics.pulse_s,"static pressure absent from pulse");
    require(weak.rms()<dense.rms() && weak.metrics.pulse_s<dense.metrics.pulse_s,"released energy absent from pulse");
    require(closed.rms()<breach.rms() && breach.rms()<open.rms(),"cabin seal did not filter exterior wave");
    require(pressure("flash-zero",101325.,0.,0.).peak==0.,"zero release emitted pressure");
    require(pressure("flash-vacuum",0.,0.,1.85e6).peak==0.,"vacuum carried pressure");
    auto same_tick=render(scene,"two-contacts",[](int i,Json& packet,Observer&){
        if(i==16 || i==17){
            auto e=event("scrape",2000.);
            e["seq"]=i-15;
            packet["events"]=Json::array({e});
        }
    });
    require(same_tick.metrics.contacts==2,"second event in a tick lost");
}

void mechanisms(Scene& scene){
    auto wheel=[&](const char* name,int side,double load,double slip){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,.46,-2.};
            auto& own=p["own"];auto& s=p["state"];
            own["legs"]={1.,1.,1.};
            own["wheelRate"]={0.,0.,0.};own["wheelMps"]={0.,0.,0.};
            own["wheelMps"][side]=35.;
            own["wheelRate"][side]=(35.-slip)/gear_wheel_radius(airframe("F-20"),side);
            s["gearLoad"]={0.,0.,0.};s["gearLoad"][side]=load;
        });
    };
    const auto free=wheel("wheel-unloaded",1,0.,9.);
    const auto roll=wheel("wheel-roll",1,27100.,0.);
    const auto skid=wheel("wheel-slip",1,27100.,9.);
    const auto right=wheel("wheel-right",2,27100.,9.);
    require(free.peak==0. && roll.rms()>0. && skid.metrics.wheel_w>roll.metrics.wheel_w && skid.rms()>roll.rms(),
            "tyre load and slip did not modulate contact");
    require(skid.left>skid.right && right.right>right.left,"wheel location lost");
    auto actuator=[&](const char* name,double watts){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,0.,0.};
            p["state"]["gearDown"]=true;
            p["state"]["pressure"]={1.,1.};
            p["state"]["hydraulics"]={{"actuatorW",{watts,0.}},{"actuatorLps",{watts/21000.,0.}}};
        });
    };
    const auto held=actuator("gear-held",0.);
    const auto powered=actuator("gear-moving",6400.);
    require(held.peak==0. && powered.rms()>.004 && powered.left>powered.right,"actuator sound follows switch");
    auto flex=[&](const char* name,double amount){
        return render(scene,name,[&](int i,Json& p,Observer& eye){
            eye.inside=true;
            p["own"]["flex"]={{.21+amount*std::sin(i*.32),0.,0.},{.21,0.,0.}};
            p["state"]["sectionLoads"]={134000.,134000.};
            p["state"]["nz"]=5.;
        });
    };
    const auto static_wing=flex("wing-held",0.);
    const auto flexing=flex("wing-vibration",.08);
    require(static_wing.peak==0. && flexing.rms()>.005,"static flex or cyclic work sound incorrect");
}

void systems(Scene& scene){
    auto motor=[&](const char* name,bool left,bool right,double flow,double core,double diameter){
        return render(scene,name,[&](int,Json& p,Observer& eye){
            eye.inside=true;eye.offset={0.,.45,-2.};
            auto& body=p["own"];
            body["id"]="MiG-29A";
            for(auto detached:{!left,!right})
                body["motors"].push_back(Json::array({.82,.67,.21,core,3,flow,1.,flow>0.?46000.:0.,0.,0.,0.,550.,diameter,detached}));
        });
    };
    const auto left=motor("engine-left",true,false,1460.,.9,.97);
    const auto right=motor("engine-right",false,true,1460.,.9,.97);
    const auto coast=motor("engine-windmill",true,false,0.,.9,.97);
    require(left.left>left.right && right.right>right.left && left.rms()>coast.rms() && coast.rms()>0.,"engine source or flow");
    require(!left.same(motor("engine-core",true,false,1460.,.64,.97)),"independent spool ignored");
    require(!left.same(motor("engine-diameter",true,false,1460.,.90,1.57)),"installed engine size ignored");
    require(motor("engine-detached",false,false,1460.,.9,.97).peak==0.,"detached engines left on aircraft");
    const auto torn=render(scene,"engine-cut",[](int i,Json& p,Observer& eye){
        eye.inside=true;
        p["own"]["motors"].push_back(Json::array({.96,.6,.3,.96,3,3100.,1.,52000.}));
        // Older tapes can carry residual spool values on a detached cradle.
        if(i>=38)p["own"]["damage"]=Json::array({{{"id",MotorL},{"detached",true}}});
    },210);
    require(torn.peak>.01 && std::all_of(torn.samples.end()-sample_rate,torn.samples.end(),
        [](const Stereo& s){return std::max(std::abs(s.left),std::abs(s.right))<1.e-5f;}),
        "detached legacy spool continues to radiate from the former mount");
    auto fire=[&](const char* name,double watts,double mist,bool legacy){
        return render(scene,name,[&](int,Json& p,Observer&){
            Json section={{"id",3},{"fire",.7},{"heat",1.},{"breach",{-4.,0.,0.}},{"vent",{-5.,0.,0.}}};
            if(!legacy){
                section["burnW"]=watts;section["burnKgS"]=watts/3.e7;
                section["mistKg"]=mist;
            }
            p["own"]["damage"]=Json::array({section});
        });
    };
    const auto cold=fire("mist-cold",0.,.52,false);
    const auto lit=fire("mist-burning",6.e6,.52,false);
    require(cold.rms()>0. && lit.rms()>cold.rms() && lit.metrics.burning_w==6.e6,"combustion power ignored");
    require(fire("mist-none",0.,0.,false).peak==0.,"measured zero overwritten by legacy flag");
    require(fire("mist-legacy",0.,0.,true).rms()>.01,"legacy flame missing");
    const auto spill=render(scene,"spill",[](int i,Json& p,Observer&){
        if(i==16){
            auto breakup=event("breakup",88.);
            breakup["seq"]=2;
            p["events"]=Json::array({event("spill",.9),breakup});
        }
    });
    require(spill.rms()>0. && spill.metrics.pressure_pulses==0,"cold fuel release exploded");
}

void weather(Scene& scene){
    auto air=[&](const char* name,double q,double rain,double shear){
        return render(scene,name,[&](int,Json& p,Observer& listener){
            listener.inside=true;
            p["state"]["qbar"]=q;
            p["state"]["atmosphere"]={{"rain",rain},{"wingWindDelta",shear}};
        });
    };
    const auto calm=air("still-air",0.,0.,0.);
    const auto wind=air("airflow",19200.,0.,0.);
    const auto gust=air("airflow-gust",19200.,0.,12.);
    const auto rain=air("rain",0.,26.,0.);
    require(calm.peak==0. && rain.rms()>0. && wind.rms()>0. && !wind.same(gust),"weather field not audible");
    const auto thunder=render(scene,"thunder",[](int i,Json& p,Observer& eye){
        eye.offset={60.,0.,0.};
        if(i!=16)return;
        auto flash=event("lightning",1.);
        flash["actor"]=-1;
        p["events"]=Json::array({flash});
        p["lightning"]=Json::array({{{"channel",{position({0.,270.,0.}),position({0.,136.,0.}),position(),position({0.,-70.,0.})}}}});
    },160);
    require(thunder.metrics.thunder_sources==3 && thunder.first>int(.44*sample_rate) && thunder.rms()>0.,"discharge channel timing");
}

void contact_flight(Scene& scene){
    std::unique_ptr<void,decltype(&ac_close)> sim(ac_open("data"),&ac_close);
    require(bool(sim),"flight setup");
    constexpr auto start=R"({"op":"start","config":{"aircraft":"B737-800","scenario":0,"runway":0,"weather":0,"assist":false,"physicsHz":480,"loadout":3,"fuel":0.75,"hour":11,"sandbox":1,"testHeight":26,"testSpeed":142,"testSink":23,"testBank":46,"testPitch":-13}})";
    std::vector<std::string> packets{ac_request(sim.get(),start)};
    int contacts=0;
    const int frames=output.empty()?128:540;
    for(int i=0;i<frames;++i){
        packets.emplace_back(ac_request(sim.get(),R"({"op":"frame","steps":8,"archive":true,"packedDebris":true})"));
        const auto packet=Json::parse(packets.back());
        require(packet.value("ok",false),"contact flight failed");
        for(const auto& e:packet.at("events")){
            const auto key=e.at("key").get<std::string>();
            if(key!="impact" && key!="scrape")continue;
            if(e.value("workJ",0.)<=0. || !e.contains("resonator") || !e.contains("received"))continue;
            double sum=0.;
            for(const auto& row:e.at("received"))sum+=row.value("workJ",0.);
            require(std::abs(sum-e.at("workJ").get<double>())<.25,"mechanical receipts lost work");
            ++contacts;
        }
    }
    require(contacts>0,"no resolved airframe contact");
    auto play=[&](){
        scene.clear();
        Recording result;
        for(const auto& text:packets){
            const auto packet=Json::parse(text);
            const auto& v=packet.at("own").at("velocity");
            scene.listen(text,{{0.,6.,31.},{1.,0.,0.},{v[0],v[1],v[2]},false});
            result.capture(scene);
        }
        return result;
    };
    const auto original=play();
    const auto replay=play();
    original.report("contact-737");
    require(original.same(replay) && original.metrics.contacts>0 && original.rms()>.001,"contact replay mismatch");
    require(original.metrics.dropped==0,"commands lost in contact flight");
}
} // namespace

int main(int argc,char** argv){
    try{
        if(argc<2)return 2;
        fs::current_path(argv[1]);
        if(argc>2)output=argv[2];
        Scene scene("data");
        impacts(scene);
        propagation(scene);
        mechanisms(scene);
        systems(scene);
        weather(scene);
        contact_flight(scene);
    }catch(const std::exception& error){std::cerr<<error.what()<<'\n';return 1;}
}
