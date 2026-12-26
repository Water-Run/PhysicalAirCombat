// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/acoustics.hpp>
#include <aircombat/interface.h>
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
void pass(double speed,bool inside,bool output){
    Scene scene("data");
    Capture cap(output);
    double front=-1,before=0,after=0;
    const Geo camera{25.,119.,0.};
    for(int i=0;i<540;++i) {
        const double t=i/60.;
        const Vec d{speed*(t-4.5),103.,-61.};
        const auto pos=d.added_to(camera);
        Json pose={{"slot",0},{"id","F-20"},{"position",{pos.lat,pos.lon,pos.alt}},{"angles",{0,0,90}},
            {"velocity",{speed,0.,0.}},{"motors",{{.99,.98,.75,1.,3,3690.,1.,70000.}}}};
        Json frame={{"tick",2*i},{"own",pose},{"state",{{"tas",speed},{"powered",true},{"volts",28.}}}};
        Observer observer{inside?Vec{0,.4,-2.}:-d,{1,0,0},inside?Vec{speed,0,0}:Vec{},inside};
        scene.listen(frame.dump(),observer);
        const auto power=cap.append(scene);
        if(scene.metrics().booms && front<0)front=t;
        if(t<4.5)before+=power;
        if(t>6.)after+=power;
    }
    cap.report(inside?"inside":speed>340?"sonic":"pass");
    require(cap.peak>.08 && after>0.3,"audible pass");
    if(inside || speed<340.)require(front<0 && before>.5,"spurious shock");
    else{
        const double c=std::sqrt(288.15*401.87);
        const double arrival=4.5+std::hypot(103.,61.)*std::sqrt(1./(c*c)-1./(speed*speed));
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
    double off=0,crank=0,idle=0;
    for(int i=0;i<(output?2020:1300);++i){
        const char* request=i==60?R"({"op":"frame","steps":2,"buttons":[["start",1]]})":
            i==1470?R"({"op":"frame","steps":2,"axes":{"throttle":1},"buttons":[["parking",0]]})":
            R"({"op":"frame","steps":2})";
        auto packet=ac_request(sim,request);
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
}
int main(int argc,char** argv){
    try{
        std::filesystem::current_path(argv[1]);
        math();
        pass(218.,false,argc>2);pass(474.,false,argc>2);pass(474.,true,argc>2);
        startup(argc>2);
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
