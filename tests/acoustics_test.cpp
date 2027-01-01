// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/acoustics.hpp>
#include <aircombat/interface.h>
#include <aircombat/instruments.hpp>
#include <aircombat/structure.hpp>
#include "audio_capture.hpp"
#include <json.hpp>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <vector>

using namespace aircombat;
using namespace aircombat::audio;
using Json=nlohmann::json;
namespace {
void require(bool condition,const char* why) { if(!condition)throw std::runtime_error(why); }
struct Capture {
    std::vector<Stereo> frames;
    double energy=0,peak=0,l=0,r=0;
    int count=0;
    bool output=false;
    explicit Capture(bool record):output(record){}
    double append(Scene& s) {
        std::array<Stereo,800> block{};
        s.mix(block);
        double power=0;
        for(auto f:block){
            for(double x:{f.left,f.right}){
                require(std::isfinite(x) && std::abs(x)<.904,"sample overload");
                peak=std::max(peak,std::abs(x));power+=x*x;
            }
            l+=f.left*f.left;r+=f.right*f.right;
        }
        count+=1600;energy+=power;
        if(output)frames.insert(frames.end(),block.begin(),block.end());
        return std::sqrt(power/1600.);
    }
    void report(const std::string& name) const{
        std::cout<<name<<"  peak="<<peak<<" RMS="<<std::sqrt(energy/count)<<"  L/R="
                 <<std::sqrt(l/count*2)<<"/"<<std::sqrt(r/count*2)<<'\n';
        if(output){
            sound_test::write_wav(std::filesystem::path("local/acoustic-review")/(name+".wav"),frames);
            std::ofstream file("local/"+name+".f32",std::ios::binary);
            file.write(reinterpret_cast<const char*>(frames.data()),std::streamsize(frames.size()*sizeof(Stereo)));
        }
    }
};
void math(){
    auto a=propagate({-100,0,0},{100,0,0},{},340.,0.,2.);
    require(a.count==1 && std::abs(a.wave[0].age-100./240.)<1.e-9 &&
            std::abs(a.wave[0].doppler-340./240.)<1.e-9,"approach");
    a=propagate({100,0,0},{100,0,0},{},340.,0.,2.);
    require(a.count==1 && std::abs(a.wave[0].doppler-340./440.)<1.e-9,"recede");
    a=propagate({-100,0,0},{420,0,0},{},340.,0.,4.);
    require(a.count==0,"pre-front silence");
    a=propagate({360,65,0},{452,0,0},{},340.,0.,5.);
    require(a.count==2 && a.wave[0].slope*a.wave[1].slope<0.,"Mach branches");
    a=propagate({10,0,0},{340.,0,0},{340.,0,0},340.,0.,5.);
    require(a.count==1 && std::abs(a.wave[0].doppler-1.)<1.e-7,"sonic co-motion");
}
void pass(double speed,bool inside,bool output,double breeze=0.,double sound=0.){
    Scene scene("data");
    Capture cap(output);
    double front=-1,before=0,after=0,first_sound=-1.;
    const Geo camera{25.,119.,0.};
    for(int i=0;i<540;++i) {
        const double t=i/60.;
        const Vec d{speed*(t-4.5),103.,-61.};
        const auto pos=d.added_to(camera);
        Json pose={{"slot",0},{"id","F-20"},{"position",{pos.lat,pos.lon,pos.alt}},{"angles",{0,0,90}},
            {"velocity",{speed,0.,0.}},{"motors",{{.99,.98,.75,1.,3,3690.,1.,70000.}}}};
        Json frame={{"tick",2*i},{"own",pose},{"state",{{"tas",speed},{"powered",true},{"volts",28.}}}};
        frame["state"]["wind"]={0.,breeze,0.};
        if(sound>0.)frame["state"]["soundMps"]=sound;
        Observer observer{inside?Vec{0,.4,-2.}:-d,{1,0,0},inside?Vec{speed,0,0}:Vec{},inside};
        scene.listen(frame.dump(),observer);
        const auto power=cap.append(scene);
        if(scene.metrics().booms && front<0)front=t;
        if(first_sound<0. && scene.metrics().closest_m<10000.)first_sound=t;
        if(t<4.5)before+=power;
        if(t>6.)after+=power;
    }
    const auto suffix=(breeze==0. && sound==0.)?std::string{}:
        "-V"+std::to_string(int(speed))+"-wind"+std::to_string(int(breeze))+"-c"+std::to_string(int(sound));
    cap.report(std::string(inside?"inside":speed>340?"sonic":"pass")+suffix);
    require(cap.peak>.08 && after>0.3,"audible pass");
    const double c=std::sqrt((sound>0.?sound*sound:401.87*(288.15-.0065*103.))+.0065*103.*401.87);
    std::cout<<"pass Vg="<<speed<<" wind="<<breeze<<" c="<<c<<" front="<<front<<" pre="<<before<<'\n';
    if(inside || speed-breeze<c){
        require(front<0,"spurious shock");
        if(!inside){
            // Solve |r0 + wind*t| = c*t for the first emitted wave.
            const double x=4.5*speed;
            const double radius2=x*x+103.*103.+61.*61.;
            const double k=c*c-breeze*breeze;
            const double t0=(std::sqrt(x*x*breeze*breeze+k*radius2)-x*breeze)/k;
            std::cout<<"initial wave "<<first_sound<<" analytic "<<t0<<'\n';
            require(std::abs(first_sound-t0)<.026,"first sound time");
        }
        if(breeze==0. && sound==0.)require(before>.5,"weak lead-in");
        else require(before>0.,"missing subsonic pre-pass sound");
    }
    else{
        const double airspeed=speed-breeze;
        const double arrival=4.5+std::hypot(103.,61.)*std::sqrt(airspeed*airspeed/(c*c)-1.)/speed;
        std::cout<<"first shock "<<front<<", analytic "<<arrival<<" seconds, count "<<scene.metrics().booms<<" pre "<<before<<'\n';
        require(std::abs(front-arrival)<.026 && scene.metrics().booms==1 && before<1.e-9,
                "wrong front time or duplicate shock");
    }
}
void startup(bool output) {
    void* sim=ac_open("data");
    require(sim,"loading simulator");
    Scene s("data");
    Capture cap(output);
    Observer cockpit{{0,1.,-1.98},{.12,0.,.993},{},true};
    std::string_view start=ac_request(sim,R"({"op":"start","config":{"scenario":1,"weather":0}})");
    s.listen(start,cockpit);
    const int steps=Json::parse(start).at("hz").get<int>()/60;
    double off=0,crank=0,idle=0;
    for(int i=0;i<(output?2020:1300);++i){
        Json request={{"op","frame"},{"steps",steps}};
        if(i==60)request["buttons"]=Json::array({Json::array({"start",1})});
        if(i==1470){request["axes"]={{"throttle",1}};request["buttons"]=Json::array({Json::array({"parking",0})});}
        auto packet=ac_request(sim,request.dump().c_str());
        s.listen(packet,cockpit);
        double rms=cap.append(s);
        if(i<59)off+=rms;
        if(i>66 && i<330)crank+=rms;
        if(i>1000 && i<1300)idle+=rms;
    }
    ac_close(sim);
    cap.report("cold");
    std::cout<<"Off/crank/idle "<<off/59<<"/"<<crank/263<<"/"<<idle/299<<'\n';
    require(off<.003 && crank>1. && idle>2. && cap.peak>.09,"cold vs light-off");
    s.clear();
    require(cap.append(s)==0.,"audio persisted across reset");
}

// Apply a controlled inertial load on the mounted mass with the rest of
// the airframe held fixed. Keep the mode calculation and the mixer in the
// same test: a fabricated vibration packet cannot detect a silent joint.
void rack_vibration(bool record){
    set_physics_hz(480);
    for(const auto id:{"F-15C","MiG-29A","J-7G","F-20"}){
        const auto& type=airframe(id);
        auto load=[&](double kg){
            Structure structure(type);
            structure.station(2,kg);
            FlightState f{};
            f.mass_kg=type.dry_mass+kg;f.agl_m=1500.;
            f.tas_mps=160.;f.qbar_pa=14000.;
            for(int i=0;i<1500;++i){
                f.nz=1.+i*.025;
                f.acceleration.y=gravity*f.nz;
                structure.update(f,{},{});
                for(const auto& piece:structure.take_detached())if(piece.part==Pylon2){
                    require(!structure.part(structure.part(Pylon2).parent).detached,"rack fixture lost carrier");
                    require(kg>0. && piece.release.frequency>0. && piece.release.joules>0. &&
                            piece.release.loss>0.,"loaded rack lost its elastic release");
                    return piece.release;
                }
            }
            require(kg==0.,"rack load fixture never separated");
            return JointPulse{};
        };
        load(0.);
        const auto light=load(86.),heavy=load(165.);
        require(heavy.frequency<light.frequency,"supported mass did not lower resonance");
        std::cout<<id<<" joint resonance "<<light.frequency<<" / "<<heavy.frequency<<" Hz\n";
        if(std::string_view(id)!="J-7G")continue;
        const Geo here{25.,119.,1350.};
        const auto at=type.stations[2].added_to(here);
        Json plane={{"slot",0},{"id",id},{"angles",{0,0,0}},{"velocity",{0,0,0}},
                    {"position",{here.lat,here.lon,here.alt}},{"motors",Json::array()}};
        for(bool inside:{true,false}){
            Scene scene("data");
            Capture capture(record);
            double first=0.,last=0.;
            for(int i=0;i<156;++i){
                const int tick=8*i;
                Json data={{"tick",tick},{"hz",480},{"own",plane},{"state",Json::object()}};
                if(i==15 || i==87){
                    const auto pulse=i==15?light:heavy;
                    data["events"]=Json::array({{{"actor",0},{"key","mount_lost"},{"part",2},
                        {"position",{at.lat,at.lon,at.alt}},{"tick",tick},{"timeMs",std::llround(1000.*tick/480.)},
                        {"vibration",{pulse.frequency,pulse.joules,pulse.loss}}}});
                }
                scene.listen(data.dump(),{{0,0,inside?0.:16.},{1,0,0},{},inside,false});
                auto power=capture.append(scene);
                if(i<15)require(power<1.e-6,"sound before fracture");
                if(i<78)first+=power;else last+=power;
            }
            require(first>.01 && last>.01,"unheard load-dependent pulse");
            capture.report(inside?"joint-interior":"joint-exterior");
        }
    }
    set_physics_hz(default_physics_hz);
}

void panel_and_pass(){
    auto signal=[](int weapon,int seeker,bool armed,bool powered,bool inside,bool monitor){
        Scene scene("data");
        Capture capture(false);
        Json body={{"slot",0},{"id","F-20"},{"angles",{0,0,0}},{"velocity",{0,0,0}},
                   {"position",{25.,119.,1350.}},{"motors",Json::array()}};
        Json state={{"armed",armed},{"powered",powered},{"weapon",weapon},{"seeker",seeker},
                    {"signal",.71},{"quality",.9},{"locked",seeker==5},{"mode",6}};
        for(int i=0;i<30;++i){
            const Json data={{"tick",2*i},{"hz",120},{"own",body},{"state",state}};
            scene.listen(data.dump(),{{0,0,inside?0.:16.},{1,0,0},{},inside,monitor});
            capture.append(scene);
        }
        return capture.energy;
    };
    const double silent=signal(12,0,false,true,true,false);
    const double search=signal(12,3,true,true,true,false);
    const double locked=signal(12,5,true,true,true,false);
    require(locked>search && search>silent+.0001,"no contrast between safe, search and tracked IR");
    require(signal(38,5,true,true,true,false)>silent+.0001,"missing radar feedback");
    require(signal(38,5,true,true,false,true)>signal(38,5,true,true,false,false)+.0001,"monitor routing");
    require(signal(12,5,true,false,true,false)<=silent+.0001,"feedback without power");
    for(int type:{0,1,8,9,17,36})
        require(signal(type,5,true,true,true,false)<=silent+.0001,"sensor feedback on inert selection");
    auto render=[](bool inside,bool feedback,int mode,const char* event="gear",int rate=120,int offset=0){
        Scene scene("data");
        Capture capture(false);
        const Geo here{25.,119.,1350.};
        Json body={{"slot",0},{"id","MiG-29A"},{"angles",{0,0,0}},{"velocity",{0,0,0}},
                   {"position",{here.lat,here.lon,here.alt}},{"motors",Json::array()}};
        for(int i=0;i<80;++i){
            const int tick=offset+rate*i/60;
            Json data={{"tick",tick},{"hz",rate},{"own",body},{"state",Json::object()}};
            if(!mode && i==3){
                data["events"]=Json::array({{{"actor",0},{"key",event},{"position",body["position"]},{"tick",tick},{"timeMs",std::llround(1000.*tick/rate)}}});
                if(std::string_view(event)=="mount_lost")data["events"][0]["vibration"]={120.,14.,28.};
            }else if(mode && i<52){
                const auto point=Vec{9.,15.,(i-32)*10.}.added_to(here);
                data["objects"]=Json::array({{{"id",1},{"type",mode},{"position",{point.lat,point.lon,point.alt}}}});
            }
            scene.listen(data.dump(),{{0,0,inside?0.:16.},{1,0,0},{},inside,feedback});
            capture.append(scene);
            if(mode && i<31)require(capture.energy<.0001,"premature acoustic front");
        }
        if(mode)require(scene.metrics().flybys==1 && capture.energy>.005,"missing or duplicated passing sound");
        return capture.energy;
    };
    const auto light=JointPulse::measure(2.e7,35.,16000.,.04);
    const auto heavy=JointPulse::measure(2.e7,140.,16000.,.04);
    const auto hard=JointPulse::measure(2.e7,35.,32000.,.04);
    require(std::abs(light.frequency-2.*heavy.frequency)<1.e-8 && light.loss>heavy.loss &&
            std::abs(hard.joules-4.*light.joules)<1.e-9,"joint mode not coupled to mass and force");
    const double jet=render(true,false,0,"eject"), jet_out=render(false,false,0,"eject");
    std::cout<<"Seat jet energy in/out "<<jet<<"/"<<jet_out<<'\n';
    require(jet>.05 && jet_out>.01,"seat launch inaudible from inside or outside");
    for(int rate:{480,720}){
        const auto launch=render(false,false,0,"eject",rate,rate*75);
        require(launch>.01,"delayed external seat sound expired on high-rate tape");
        std::cout<<"MiG-29A late ejection at "<<rate<<" Hz energy "<<launch<<'\n';
    }
    for(bool interior:{false,true}){
        const auto snap=render(interior,false,0,"mount_lost",live_physics_hz,live_physics_hz*75);
        const auto free=render(interior,false,0,"release",live_physics_hz,live_physics_hz*75);
        std::cout<<"Rack fracture / commanded release "<<snap<<" / "<<free<<'\n';
        require(snap>.001 && std::abs(snap-free)>.001,"rack tear inaudible or identical to release");
    }
    const double cabin=render(true,false,0),outside=render(false,false,0),monitor=render(false,true,0);
    std::cout<<"console energy "<<cabin<<" "<<outside<<" "<<monitor<<"\n";
    require(outside<cabin*.001 && cabin>.01 && monitor>cabin*.6,"panel feedback path");
    render(false,false,1);render(false,false,5);
}
void annunciator(){
    auto monitor=[](std::string_view model,bool inside,double canopy,Notice alarm,double offset=0.,bool power=true){
        Scene scene("data");
        Capture cap(false);
        const auto& spec=airframe(model);
        auto seat=spec.eye;
        const Vec point=seat+Vec{offset,inside?0.:1.64,inside?0.:-.076};
        Json pose={{"slot",0},{"id",model},{"position",{25.,119.,35.}},{"angles",{0,0,0}},
             {"velocity",{0.,0.,0.}},{"motors",Json::array()},{"canopy",canopy},
             {"alarm",int(alarm)},{"eye",{seat.x,seat.y,seat.z}}};
        for(int i=0;i<40;++i){
            pose["alarmAge"]=i/60.;
            Json packet={{"tick",i*2},{"own",pose},{"state",{{"powered",power},{"tas",0.},{"volts",power?28.:0.},
                {"electrical",{{"loadW",0.}}}}}};
            scene.listen(packet.dump(),{point,{1.,0.,0.},{},inside});
            cap.append(scene);
        }
        return cap;
    };
    for(const auto* id:{"F-20","MiG-29A","F-15C","J-7G","J-10A","B737-800"}){
        require(monitor(id,true,0.,Notice::stall,0.,false).energy==0.,"dead bus kept alarm alive");
        const auto cabin=monitor(id,true,0.,Notice::stall);
        const auto sealed=monitor(id,false,0.,Notice::stall);
        const auto opened=monitor(id,false,1.,Notice::stall);
        const auto headset=monitor(id,false,1.,Notice::fuel);
        std::cout<<id<<" horn energy inside/closed/open "<<cabin.energy<<"/"<<sealed.energy<<"/"
                 <<opened.energy<<" L/R "<<cabin.l<<"/"<<cabin.r<<'\n';
        require(cabin.energy>opened.energy && opened.energy>sealed.energy*30.,"canopy did not isolate speaker");
        require(headset.energy<.001,"headset alarm radiating outside");
        require(std::string_view(id)=="MiG-29A"||std::string_view(id)=="J-7G"?cabin.l>cabin.r:cabin.r>cabin.l,
                "annunciator location not applied");
    }
    auto moved=monitor("MiG-29A",true,0.,Notice::stall,-.51);
    require(moved.r>moved.l,"speaker did not follow relative listener position");
}
}
int main(int argc,char** argv){
    try{
        std::filesystem::current_path(argv[1]);
        math();
        pass(218.,false,argc>2);pass(474.,false,argc>2);pass(474.,true,argc>2);
        pass(350.,false,false,24.);pass(350.,false,false,-24.);
        pass(330.,false,false,0.,308.);pass(330.,false,false,0.,350.);
        startup(argc>2);
        annunciator();panel_and_pass();rack_vibration(argc>2);
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
