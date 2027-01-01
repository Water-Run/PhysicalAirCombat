// SPDX-License-Identifier: GPL-3.0-or-later
// Every integration step of an ordinary flight: attitude, wing tips, tail
// and control surfaces. Slow motion is removed and the rest is compared
// between successive windows, so that an undamped swing stands out.
//   shake_survey ROOT check          every playable type, one pull, asserted
//   shake_survey ROOT tails          stiffness and frequency of each tailplane
//   shake_survey ROOT TYPE           all cases of one type, see tools/shake.py
//   shake_survey ROOT TYPE case law fuel speed height weather [from [to]]
#include <aircombat/flight.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdlib>
#include <iomanip>
#include <iostream>
#include <mutex>
#include <semaphore>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>

using namespace aircombat;
namespace {
constexpr int count=22;
constexpr const char* names[count]{"nz","pitch_deg","roll_deg","heading_deg","alpha_deg","beta_deg","p_deg_s","q_deg_s","r_deg_s",
    "bend_l_m","bend_r_m","second_m","twist_l_deg","tail_m","elevator","aileron","rudder","stabilizer_deg","stab_root_m","stab_tip_m","fin_tip_m","tail_load_kn"};
constexpr std::array<double,6> edges{0.,1.,4.,10.,16.,22.};

std::array<double,count> read(const AircraftSlot& a){
    const auto& f=a.flight;const auto& e=a.elastic.state();const auto& c=a.systems.state().controls;
    // The lattice carries the loads of each part. Root and tip of the left
    // tailplane, and the tip of the fin sideways.
    const auto moved=[&](int id,double out,double up){
        const auto& part=a.structure.part(id);
        if(!part.active)return Vec{};
        const Vec point=part.center+Vec{out*part.half.x,up*part.half.y,0.};
        return a.structure.material_point(id,point)-point;
    };
    return {f.nz,f.pitch_deg,f.roll_deg,f.heading_deg,f.alpha_deg,f.beta_deg,f.p_rad_s/radians,f.q_rad_s/radians,f.r_rad_s/radians,
        e.wing[0].bend_m,e.wing[1].bend_m,e.wing[0].second_m,e.wing[0].twist_rad/radians,e.tail_m,c.pitch,c.roll,c.yaw,
        a.structure.tail_incidence()/radians,moved(StabL,1.,0.).y,moved(StabL,-1.,0.).y,moved(FinL,0.,1.).x,e.tail_normal_n[0]*.001};
}

struct Run {std::string type,name;int law=0;double fuel=.6,speed=215.,height=8000.;Weather weather=Weather::clear;};
std::vector<std::array<double,count>> fly(const std::string& root,Terrain& ground,const Run& r,int hz,std::vector<double>* mass=nullptr){
    Mission m;m.aircraft=r.type;m.weather=r.weather;m.physics_hz=hz;m.fuel=r.fuel;
    m.assist=r.law>0;m.assist_level=r.law;
    m.airborne=AirStart{};m.airborne->height=r.height;m.airborne->speed=r.speed;
    World w(root+"/data/fdm",ground,m);
    auto& a=w.at(0);
    InputFrame in;in.touch.throttle=a.initial.starting_power*.84;in.touch.pitch=0.;in.touch.roll=0.;
    std::vector<std::array<double,count>> out{read(a)};
    if(mass)mass->push_back(a.flight.fuel_kg);
    for(int i=0;i<hz*22;++i){
        const double t=double(i)/hz;
        if(r.name=="pull")in.touch.pitch=t<1.?.25:0.;
        if(r.name=="turn"){in.touch.roll=t<1.?.3:0.;in.touch.pitch=t>1.5?.15:0.;}
        if(r.name=="pedal")in.touch.yaw=t<1.?.4:0.;
        if(r.name=="trim" && i==hz)w.command(0,"trim",.094);
        w.issue(0,in);w.step();
        out.push_back(read(a));
        if(mass)mass->push_back(a.flight.fuel_kg);
    }
    return out;
}

// Half range about a running mean of 1.5 s, by window, and the rate at which
// the rest changes sign. The last figure is the largest second difference
// between single steps: a surface that chatters shows there and nowhere else.
void report(const Run& r,int hz,const std::vector<std::array<double,count>>& v,bool all){
    const int n=int(v.size()),half=int(.75*hz);
    for(int k=0;k<count;++k){
        std::vector<double> sum(n+1);
        for(int i=0;i<n;++i)sum[i+1]=sum[i]+v[i][k];
        std::array<double,5> size{};
        int crossings=0;double chatter=0.,prior=0.;
        for(int i=0;i<n;++i){
            const int reach=std::min({half,i,n-1-i});
            // Remove the slope as well, near the ends the mean is short.
            const double rest=v[i][k]-(sum[i+reach+1]-sum[i-reach])/(2*reach+1);
            const double t=double(i)/hz;
            for(int j=0;j<5;++j)if(t>=edges[j] && t<edges[j+1])size[j]=std::max(size[j],std::abs(rest));
            if(t>=16. && t<21.){if(rest*prior<0.)++crossings;prior=rest;
                chatter=std::max(chatter,std::abs(v[i+1][k]-2.*v[i][k]+v[i-1][k]));}
        }
        if(!all && *std::max_element(size.begin(),size.end())<1.e-5)continue;
        std::cout<<r.type<<','<<r.name<<','<<r.law<<','<<r.fuel<<','<<r.speed<<','<<int(r.weather)<<','<<names[k]<<std::scientific<<std::setprecision(2);
        for(double x:size)std::cout<<','<<x;
        std::cout<<std::defaultfloat<<','<<crossings/10.<<','<<std::scientific<<chatter<<std::defaultfloat<<'\n';
    }
}
}

// A pull and its release. Afterwards both wings and the tailplane have to be
// at rest, and the tailplane has to stand where its own load holds it.
void check(const std::string& root){
    static std::counting_semaphore<6> seats(6); // each terrain keeps many files open
    std::mutex guard;std::string faults;
    std::vector<std::jthread> crew;
    for(const char* id:{"B737-800","B-52H","H-6N","F-20","MiG-29A","F-15C","F-CK-1A","J-7G","J-8I","J-10A","J-12","Lightning-F6","Su-15TM","Mirage-2000-5"})
        crew.emplace_back([&,id]{
            seats.acquire();
            std::string fault;
            try{
                Terrain ground(root+"/data/terrain/strait.acd");
                const auto& spec=airframe(id);const bool heavy=spec.limit_g<4.;
                constexpr int hz=540;
                const auto v=fly(root,ground,{id,"pull",2,.6,heavy?215.:230.,heavy?8000.:5000.},hz);
                double swing=0.,jump=0.,tail=0.,first=0.;
                for(int i=20*hz;i<int(v.size());++i)
                    swing=std::max(swing,std::abs(v[i][9]-v[i-hz/2][9]));
                // Without a command the start is already in balance.
                const auto calm=fly(root,ground,{id,"level",2,.6,heavy?215.:230.,heavy?8000.:5000.},hz);
                for(int i=0;i<hz;++i)first=std::max(first,std::abs(calm[i][13]-calm[0][13]));
                for(size_t i=1;i<v.size();++i){
                    tail=std::max(tail,std::abs(v[i][13]));
                    jump=std::max(jump,std::abs(v[i][13]-v[i-1][13]));
                }
                double off=0.;
                if(!spec.elevons()){
                    const auto box=ElasticAirframe::tail_box(spec);
                    const double kg=Structure(spec).part(StabL).mass,k=kg*box.stiffness_per_kg;
                    const auto& end=v.back();
                    off=std::abs(end[13]-(end[21]*1000.*box.air_arm-end[0]*gravity*kg*box.mass_arm)/k);
                }
                std::lock_guard lock(guard);
                std::cout<<id<<" wing after 20 s "<<1000.*swing<<" mm, tail largest "<<1000.*tail<<" mm, step "
                    <<1000.*jump<<" mm, first second "<<1000.*first<<" mm, from its static load "<<1000.*off<<" mm\n";
                if(swing>.004)fault+=" wing still moving";
                if(first>.001)fault+=" tail not balanced at the start";
                if(jump>.0025)fault+=" tail jumped";
                if(off>.001)fault+=" tail away from its load";
            }catch(const std::exception& e){fault=e.what();}
            if(!fault.empty()){std::lock_guard lock(guard);faults+=std::string(id)+":"+fault+"\n";}
            seats.release();
        });
    crew.clear();
    if(!faults.empty())throw std::runtime_error(faults);
}

int main(int argc,char** argv){
    try{
        if(argc<3)throw std::runtime_error("shake_survey ROOT TYPE [case law fuel speed height weather [seconds]]");
        const std::string root=argv[1];
        if(std::string(argv[2])=="check"){check(root);return 0;}
        if(std::string(argv[2])=="tails"){
            for(const char* id:{"B737-800","B-52H","H-6N","F-20","F-5E","MiG-29A","F-15C","F-CK-1A","J-7G","J-8I","J-10A","J-12","Lightning-F6","Su-15TM","A340-313","An-22","Tu-154","Trident-1E"}){
                const auto& spec=airframe(id);const auto box=ElasticAirframe::tail_box(spec);
                const Structure frame(spec);const double kg=frame.part(StabL).mass;
                std::cout<<id<<" exposed half "<<box.length<<" m, "<<kg<<" kg, "<<box.hz<<" Hz, "
                    <<1.e6*box.air_arm/(kg*box.stiffness_per_kg)<<" mm per kN, elastic to "<<box.yield_m*1000.<<" mm\n";
            }
            return 0;
        }
        Terrain ground(root+"/data/terrain/strait.acd");
        const int hz=540;
        if(argc>8){
            Run r{argv[2],argv[3],std::atoi(argv[4]),std::atof(argv[5]),std::atof(argv[6]),std::atof(argv[7]),Weather(std::atoi(argv[8]))};
            const auto v=fly(root,ground,r,hz);
            if(argc>9){
                const double from=std::atof(argv[9]),to=argc>10?std::atof(argv[10]):from+.1;
                std::cout<<"t";for(const char* n:names)std::cout<<','<<n;std::cout<<'\n'<<std::setprecision(8);
                for(int i=int(from*hz);i<int(to*hz) && i<int(v.size());++i){std::cout<<double(i)/hz;for(double x:v[i])std::cout<<','<<x;std::cout<<'\n';}
            }else report(r,hz,v,true);
            return 0;
        }
        const bool heavy=airframe(argv[2]).limit_g<4.;
        for(int law:{0,2})for(const char* name:{"level","pull","turn","pedal","trim"})for(double fuel:{.05,1.}){
            Run r{argv[2],name,law,fuel,heavy?215.:230.,heavy?8000.:5000.};
            report(r,hz,fly(root,ground,r,hz),false);
        }
    }catch(const std::exception& e){std::cerr<<"shake survey: "<<e.what()<<'\n';return 1;}
}
