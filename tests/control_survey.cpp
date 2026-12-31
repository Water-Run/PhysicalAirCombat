// SPDX-License-Identifier: GPL-3.0-or-later
// Every flyable type under every assistance law, light and full of fuel,
// through the production world: neutral stick, a pulse on the pitch and yaw
// controls, and the level hold taken over in a bank. "check" runs the cases
// that once failed as a regression test. Other uses print a table.
#include <aircombat/flight.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <future>
#include <iomanip>
#include <iostream>
#include <semaphore>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace aircombat;

namespace {
bool trace=false;
struct Point{double speed,height;};
enum class Pulse{none,pitch,yaw,hold};
constexpr const char* names[]{"none","pitch","yaw","hold"};
struct Result {
    double drift=0.,attitude=0.;   // height and pitch change with the stick left alone, 16 s
    double damping=1.;             // equivalent ratio of the first two swings after release
    double shake=0.;               // half the load range over the last 4 s
    double peak=0.;                // body rate in the first 2 s, deg/s
    double height=0.,heading=0.;   // largest error over the last 8 s
    bool intact=true;
};

// Two successive extremes of a second-order swing stand in the ratio
// exp(-pi z/sqrt(1-z^2)). No second extreme means no overshoot.
double ratio(const std::vector<double>& v){
    double rest=0.;const std::size_t tail=v.size()/8;
    for(std::size_t i=v.size()-tail;i<v.size();++i)rest+=v[i]/double(tail);
    std::size_t first=0;
    for(std::size_t i=0;i<v.size()/4;++i)if(std::abs(v[i]-rest)>std::abs(v[first]-rest))first=i;
    const double a=v[first]-rest;
    double b=0.;
    for(std::size_t i=first;i<v.size();++i){
        const double x=v[i]-rest;
        if(x*a<0.)b=std::max(b,std::abs(x));
        else if(b>0.)break;
    }
    if(b<.01*std::abs(a))return 1.;
    const double decrement=std::log(std::abs(a)/b);
    return decrement/std::hypot(decrement,std::acos(-1.));
}

Result fly(const std::string& root,Terrain& ground,const std::string& type,int law,Point at,double fuel,Pulse pulse){
    Mission m;m.aircraft=type;m.weather=Weather::clear;m.physics_hz=540;m.fuel=fuel;
    m.assist=law>0;m.assist_level=law;
    m.airborne=AirStart{};m.airborne->height=at.height;m.airborne->speed=at.speed;
    World w(root+"/data/fdm",ground,m);
    auto& a=w.at(0);
    InputFrame in;in.touch.throttle=a.initial.starting_power*.84;in.touch.pitch=0.;in.touch.roll=0.;
    double shown=-1.;
    auto run=[&](double seconds,auto&& each){
        for(int i=0,n=int(seconds*w.hz);i<n;++i){w.issue(0,in);w.step();each(double(i)/w.hz);}
    };
    const auto idle=[](double){};
    const double level=a.flight.altitude_m,nose=a.flight.pitch_deg;
    if(pulse==Pulse::hold){
        // Hand over in a bank, as a player does.
        run(2.,idle);in.touch.roll=.25;run(1.,idle);in.touch.roll=0.;run(1.,idle);
        w.command(0,"level",1.);
    }else if(pulse!=Pulse::none){
        run(2.,idle);
        (pulse==Pulse::pitch?*in.touch.pitch:in.touch.yaw)=pulse==Pulse::pitch?.3:.5;
        run(.6,idle);
        in.touch.pitch=0.;in.touch.yaw=0.;
    }
    const double span=pulse==Pulse::hold?40.:16.;
    Result out;
    std::vector<double> swing;
    double low=1.e9,high=-1.e9;
    run(span,[&](double t){
        const auto& f=a.flight;
        const auto& c=a.systems.state().controls;
        if(t<2.)out.peak=std::max({out.peak,std::abs(f.p_rad_s)/radians,std::abs(f.q_rad_s)/radians});
        swing.push_back(pulse==Pulse::yaw?f.beta_deg:f.q_rad_s);
        if(t>=span-4.){low=std::min(low,f.nz);high=std::max(high,f.nz);}
        if(pulse==Pulse::hold && t>=span-8.){
            out.height=std::max(out.height,std::abs(f.altitude_m-a.task.hold_height));
            out.heading=std::max(out.heading,std::abs(std::remainder(f.heading_deg-a.task.hold_heading,360.)));
        }
        if(trace && t-shown>=.25){
            shown=t;
            std::cout<<std::fixed<<std::setprecision(3)<<"t "<<t<<" h "<<f.altitude_m<<" V "<<f.tas_mps<<" M "<<f.mach<<" th "<<f.pitch_deg
                <<" a "<<f.alpha_deg<<" b "<<f.beta_deg<<" ph "<<f.roll_deg<<" p "<<f.p_rad_s/radians<<" q "<<f.q_rad_s/radians<<" nz "<<f.nz
                <<" de "<<c.pitch<<" da "<<c.roll<<" dr "<<c.yaw<<" trim "<<a.systems.state().trim<<" T "<<f.engines[0].thrust_n<<" broken "<<a.structure.broken_links();
            for(int k=0;k<16;++k)if(a.structure.part(k).stress>.5)std::cout<<" part "<<k<<' '<<a.structure.part(k).stress;
            std::cout<<'\n';
        }
    });
    out.shake=(high-low)/2.;
    out.drift=a.flight.altitude_m-level;out.attitude=a.flight.pitch_deg-nose;
    if(pulse!=Pulse::none && pulse!=Pulse::hold)out.damping=ratio(swing);
    out.intact=a.alive() && a.structure.broken_links()==0;
    return out;
}

// Full pull for four seconds, then full push. Peak loads and broken links.
std::pair<double,int> pull(const std::string& root,Terrain& ground,const std::string& type,int law,Point at,double fuel,double stick,InputSource source){
    Mission m;m.aircraft=type;m.weather=Weather::clear;m.physics_hz=540;m.fuel=fuel;
    m.assist=law>0;m.assist_level=law;m.airborne=AirStart{};m.airborne->height=at.height;m.airborne->speed=at.speed;
    World w(root+"/data/fdm",ground,m);
    auto& a=w.at(0);
    InputFrame in;in.source=source;in.touch.throttle=a.initial.starting_power*.84;in.touch.roll=0.;
    double peak=1.,alpha=0.,limit=0.;
    for(int i=0;i<w.hz*4;++i){
        in.touch.pitch=stick;w.issue(0,in);w.step();
        if(std::abs(a.flight.nz-1.)>std::abs(peak-1.))peak=a.flight.nz;
        alpha=std::max(alpha,std::abs(a.flight.alpha_deg));limit=std::max(limit,stick>0.?a.positive_g_limit:-a.negative_g_limit);
    }
    std::cout<<std::fixed<<std::setprecision(2)<<type<<','<<law<<','<<int(source)<<','<<fuel<<','<<at.speed<<','<<stick<<','<<peak<<','<<limit
        <<','<<airframe(type).limit_g<<','<<alpha<<','<<a.structure.broken_links()<<std::endl;
    return {peak,a.structure.broken_links()};
}

std::vector<Point> points(const std::string& type){
    if(airframe(type).limit_g<4.)return {{135.,2000.},{215.,8000.}};
    return {{150.,2000.},{300.,3000.}};
}

struct Case{const char* type;int law;Point at;double fuel;Pulse pulse;};
void check(const std::string& root){
    using enum Pulse;
    const Case cases[]{
        // The hold drove a heavy type into a growing pitch swing and rolled
        // a fighter off its bank at 150 deg/s.
        {"B737-800",2,{215.,8000.},.6,hold},{"B737-800",0,{135.,2000.},.2,hold},{"B-52H",2,{215.,8000.},.6,hold},
        {"H-6N",2,{215.,8000.},1.,hold},{"F-20",2,{230.,5000.},.6,hold},{"J-7G",2,{230.,5000.},.6,hold},
        // Without assistance the same stick leaves a fighter near 100 deg of
        // bank. The turn back must not take longer at a higher speed.
        {"J-7G",0,{300.,3000.},.05,hold},{"F-20",0,{300.,3000.},1.,hold},{"J-12",3,{300.,3000.},.05,hold},{"Mirage-2000-5",0,{300.,3000.},.05,hold},
        // Starts without a solved balance: a tailless wing, and a speed that
        // full dry thrust cannot hold.
        {"Mirage-2000-5",0,{150.,2000.},.6,none},{"Mirage-2000-5",0,{230.,5000.},.6,none},
        {"Mirage-2000-5",0,{300.,3000.},.6,none},{"J-7G",0,{300.,3000.},.6,none},
        // Automatic trim fed the swing it should have let die out.
        {"B737-800",3,{215.,8000.},.6,pitch},{"B737-800",4,{215.,8000.},.6,pitch},{"B-52H",1,{215.,8000.},.6,pitch},
        {"F-20",3,{300.,3000.},.05,pitch}};
    // Every terrain opens the shards of the map. All cases at once would
    // exceed the 256 open files that macOS allows a process.
    std::counting_semaphore<6> seats(6);
    struct Seat {
        std::counting_semaphore<6>& pool;
        explicit Seat(std::counting_semaphore<6>& p):pool(p){pool.acquire();}
        ~Seat(){pool.release();}
    };
    std::vector<std::future<std::string>> jobs;
    for(const auto& c:cases)jobs.push_back(std::async(std::launch::async,[&root,&seats,c]{
        const Seat seat(seats);
        Terrain ground(root+"/data/terrain/strait.acd");
        const auto r=fly(root,ground,c.type,c.law,c.at,c.fuel,c.pulse);
        const auto title=std::string(c.type)+" law "+std::to_string(c.law)+" "+names[int(c.pulse)]+" at "+std::to_string(int(c.at.speed))+" m/s";
        std::ostringstream line;
        line<<title<<": height "<<r.height<<" heading "<<r.heading<<" shake "<<r.shake<<" peak "<<r.peak<<" drift "<<r.drift<<" damping "<<r.damping;
        const auto need=[&](bool ok,const char* what){if(!ok)throw std::runtime_error(line.str()+"  "+what);};
        need(r.intact,"broke up");
        if(c.pulse==hold){
            need(r.height<6. && r.heading<1.5,"does not hold");
            need(r.shake<.03,"keeps swinging");
            need(r.peak<25.,"snatches at takeover");
        }else if(c.pulse==none)need(std::abs(r.drift)<150.,"starts out of balance");
        else need(r.shake<.12,"swing does not die out");
        return line.str();
    }));
    // Assistance once asked every type for -3 g and pushed airliners apart.
    for(const char* type:{"B737-800","B-52H","H-6N"})jobs.push_back(std::async(std::launch::async,[&root,&seats,type]{
        const Seat seat(seats);
        Terrain ground(root+"/data/terrain/strait.acd");
        const auto [peak,broken]=pull(root,ground,type,1,{215.,8000.},.2,-1.,InputSource::keyboard);
        if(broken || peak<-1.5*airframe(type).push_limit())
            throw std::runtime_error(std::string(type)+" full push under assistance reaches "+std::to_string(peak)+" g, broken links "+std::to_string(broken));
        return std::string(type)+" full push held";
    }));
    std::string faults;
    for(auto& job:jobs)try{std::cout<<job.get()<<'\n';}catch(const std::exception& e){faults+=std::string("\n")+e.what();}
    if(!faults.empty())throw std::runtime_error(faults);
}
}

int main(int argc,char** argv){
    try{
        if(argc<3)throw std::runtime_error("control_survey ROOT check | TYPE [law [fuel [pulse speed height]]]");
        const std::string root=argv[1],type=argv[2];
        if(type=="check"){check(root);return 0;}
        Terrain ground(root+"/data/terrain/strait.acd");
        if(argc>3 && std::string(argv[3])=="pull"){
            for(int law=0;law<7;++law)for(double fuel:{.2,1.})for(const auto& p:points(type))for(double stick:{1.,-1.})
                pull(root,ground,type,law,p,fuel,stick,InputSource::keyboard);
            pull(root,ground,type,2,points(type)[1],.6,1.,InputSource::gamepad);
            return 0;
        }
        const double only=argc>4?std::atof(argv[4]):-1.;
        if(argc>7){
            trace=true;
            for(int k=0;k<4;++k)if(std::string(argv[5])==names[k])
                fly(root,ground,type,std::atoi(argv[3]),{std::atof(argv[6]),std::atof(argv[7])},only,Pulse(k));
            return 0;
        }
        for(int law=0;law<7;++law){
            if(argc>3 && law!=std::atoi(argv[3]))continue;
            for(double fuel:{.05,1.}){
                if(only>=0. && fuel!=only)continue;
                for(const auto& p:points(type)){
                    Result r[4];
                    for(int k=0;k<4;++k)r[k]=fly(root,ground,type,law,p,fuel,Pulse(k));
                    const bool intact=r[0].intact && r[1].intact && r[2].intact && r[3].intact;
                    std::cout<<std::fixed<<std::setprecision(3)<<type<<','<<law<<','<<fuel<<','<<p.speed<<','<<p.height<<','<<r[0].drift<<','<<r[0].attitude
                        <<','<<r[1].damping<<','<<r[2].damping<<','<<r[0].shake<<','<<std::max(r[1].shake,r[2].shake)
                        <<','<<r[3].height<<','<<r[3].heading<<','<<r[3].shake<<','<<r[3].peak<<','<<intact<<std::endl;
                }
            }
        }
    }catch(const std::exception& e){std::cerr<<"control survey: "<<e.what()<<'\n';return 1;}
}
