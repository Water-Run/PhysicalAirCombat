// How a computer pilot comes home. Each run starts somewhere around the field
// with an order to return, and is followed to a stop, a crash or a time limit.
//   ai_approach ROOT check            the cases CTest runs
//   ai_approach ROOT survey [TYPES [START]]   every start for some types, or the fleet
//   ai_approach ROOT trace TYPE START the whole flight, line by line
// A run is good when the wheels come out only in a settled descent, and the
// aircraft then touches down on the runway and stops there in one piece.
#include "aircombat/flight.hpp"
#include "aircombat/airfields.hpp"
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <filesystem>
#include <iostream>
#include <mutex>
#include <thread>
#include <vector>
using namespace aircombat;
namespace {
// Runway axes: metres past the threshold, metres to the right, metres above it.
struct Case {const char* name;double along,right,height,course,speed,health=1.;bool dead_engine=false;};
constexpr Case cases[]{
    {"on the slope",-9000.,0.,480.,0.,120.},
    {"far and high",-26000.,3000.,2400.,0.,190.},
    {"over the field high",-3000.,200.,1000.,0.,160.},
    {"over the field fast",-4500.,-300.,700.,0.,210.},
    {"abeam, outbound",-2000.,2500.,600.,180.,150.},
    {"from ahead",9000.,400.,1500.,180.,190.},
    {"crossing the line",-5000.,-3000.,900.,90.,170.},
    {"close and low",-4500.,500.,520.,30.,130.},
    {"far and very low",-22000.,-1500.,1200.,0.,140.},
    {"worn airframe",-2000.,2500.,800.,180.,150.,.85},
    {"one engine out",9000.,-400.,1500.,180.,170.,1.,true}};
struct Result {
    std::string model;const Case* start=nullptr;
    bool lowered=false,stopped=false,flew=false;int end=0,lowerings=0;
    double time=0.,worst_sink=0.,worst_cas=0.,worst_above=0.,worst_pitch=0.,worst_line=0.;
    double touch_sink=0.,touch_cas=0.,touch_along=0.,touch_right=0.,final_s=0.,turn=0.;
    bool touched=false,starved=false,scraped=false;
    double wheel_sink=0.; // at the first load on a tyre
    std::string harm{}; // parts that lost strength, in the order they did
    // The state at the moment the wheels are first asked for, and the worst
    // of those moments if there was more than one.
    double out_cas=0.,out_sink=0.,out_above=0.,out_line=0.,out_right=0.,stop_along=0.,stop_right=0.,worn=0.;
    std::string fault()const{
        const Runway& field=runways()[0];
        std::string s;
        const auto want=[&](bool good,const char* what){if(!good)s+=s.empty()?what:std::string(", ")+what;};
        want(stopped,end?"lost":touched?"never stopped":"never landed");
        want(out_cas<=125.,"wheels out too fast");
        want(out_sink<=11.5,"wheels out in a dive");
        want(out_above<=250.,"wheels out too high");
        want(out_line<=25. && out_right<=1000.,"wheels out off the line");
        want(lowerings<=3,"wheels in and out");
        want(!starved,"fuel cut on a commanded engine");
        if(!touched)return s;
        want(touch_along>-30. && touch_along<.5*field.length_m && std::abs(touch_right)<.5*field.width_m,"missed the runway");
        want(touch_sink<4.6,"hard landing");
        want(wheel_sink<4.6,"hard first wheel contact");
        want(!scraped,"airframe touched the ground");
        want(!stopped || (stop_along<field.length_m && std::abs(stop_right)<.5*field.width_m),"ran off");
        want(worn<.01,"damaged");
        return s;
    }
};
std::string part_name(int id){
    constexpr const char* names[]{"keel","nose","tail","left wing root","right wing root","left wing","right wing","left engine","right engine",
        "left stabilizer","right stabilizer","left fin","right fin","nose gear","left gear","right gear"};
    if(id<int(std::size(names)))return names[id];
    if(id>=AuxGear0)return "gear "+std::to_string(gear_index(id));
    return (id<Pylon0?"engine "+std::to_string(id-ExtraMotor+2):"pylon "+std::to_string(id-Pylon0));
}
Result fly(Terrain& ground,const std::string& model,const Case& c,double limit,bool trace=false){
    Mission m;m.scenario=Scenario::formation;m.weather=Weather::clear;m.fuel=.35;
    const Runway& field=runways()[m.runway];
    Participant own;own.aircraft=model;own.control=Control::computer;own.fuel=.35;
    Participant other;other.aircraft="B737-800";other.right_m=12000.;other.up_m=2500.;
    m.participants={own,other};
    m.initial_health=c.health;
    auto& start=m.airborne.emplace();
    start.location=field.point(c.along,c.right,c.height);
    start.heading=wrap_deg(field.heading_deg+c.course);
    start.height=start.location->alt;start.sea_level=true;start.speed=c.speed;
    World w("data/fdm",ground,m);
    Result r;r.model=model;r.start=&c;
    auto& a=w.at(0);
    bool down=false;double sinking=0.;
    const double whole=a.structure.integrity();
    std::array<double,part_count> sound{};
    std::array<bool,part_count> hurt{};
    for(int i=0;i<part_count;++i)sound[i]=a.structure.section_health(i);
    const int dead=c.dead_engine?a.spec.engine_count>1?a.spec.engine_count-1:-1:-1;
    for(double t=0.;t<limit;t+=.25){
        if(int(t*4.)%40==0)w.assign(0,Intent::return_home,60.);
        if(dead>=0)a.commands.run[dead]=false;
        if(!trace || (!a.flight.wow && a.flight.agl_m>6.))w.advance(m.physics_hz/4);
        else for(int k=0;k<m.physics_hz/4;++k){
            // The three frames nearest to their strength, and the legs.
            w.step();
            if(!w.history.empty() && w.history.back().name=="scrape" && w.history.back().tick>=w.tick-1){
                const auto& e=w.history.back();
                const Vec at=a.frame().body(Vec::between(a.geo(),e.point));
                std::printf("   scrape of part %d at right %.2f up %.2f back %.2f, pitch %.2f\n",e.part,at.x,at.y,at.z,a.flight.pitch_deg);
            }
            std::array<std::pair<double,int>,Structure::hull_cuts> near;
            for(int i=0;i<Structure::hull_cuts;++i){
                const auto& c=a.structure.hull_sections()[i];const auto& h=a.structure.hull_shell().cut[i];
                near[i]={std::max({c.moment.x/h.sag,-c.moment.x/h.hog,-c.moment.x/h.sag,std::abs(c.moment.y)/h.side,std::hypot(c.force.x,c.force.y)/h.shear+std::abs(c.moment.z)/h.torque}),i};
            }
            std::ranges::sort(near,std::greater{});
            if(k%10 && near[0].first<.9)continue;
            std::printf("   %7.3f s nz %5.2f pitch %5.2f q %6.2f stick %5.2f tail %5.2f brake %4.2f %4.2f nose wheel %5.0f kN",t+double(k)/w.hz,a.flight.nz,a.flight.pitch_deg,a.flight.q_rad_s*57.3,a.commands.stick.pitch,a.systems.state().controls.pitch,a.commands.brake,a.systems.state().controls.speed_brake,a.flight.wheels[0].load_n/1e3);
            for(int n=0;n<2;++n){
                const int i=near[n].second;const auto& c=a.structure.hull_sections()[i];const auto& h=a.structure.hull_shell().cut[i];
                std::printf("  cut %2d z %6.2f  F %6.0f %6.0f of %6.0f  M %7.0f %7.0f of %7.0f %7.0f %7.0f  T %6.0f of %6.0f tear %.2f",i,h.station,c.force.x/1e3,c.force.y/1e3,h.shear/1e3,c.moment.x/1e3,c.moment.y/1e3,h.sag/1e3,h.hog/1e3,h.side/1e3,c.moment.z/1e3,h.torque/1e3,a.structure.hull_tears()[i]);
            }
            std::printf("\n");
        }
        r.time=t;r.end=int(a.end);
        if(!a.alive())break;
        const auto& f=a.flight;
        if(!r.touched && !f.wow)for(int i=0;i<a.spec.engine_count;++i)
            if(i!=dead && a.commands.run[i] && a.systems.state().engines[i].blocked==Inhibit::fuel)
                r.starved=true;
        const auto line=field.position(a.geo());
        const double above=f.altitude_m-field.threshold.alt-std::max(0.,-line.north*.053);
        if(trace && int(t*4.)%(f.agl_m<120.?4:20)==0)std::printf("   %6.1f s  along %7.0f right %6.0f above slope %6.0f agl %6.0f cas %5.1f alpha %5.1f beta %5.1f el %5.2f nz %4.2f climb %6.1f pitch %5.1f off %6.1f roll %6.1f stick %5.2f %5.2f gear %.2f thr %.2f N %.0f run %d brake %.2f fuel %.0f health %.2f %s\n",
            t,line.north,line.east,above,f.agl_m,f.cas_mps,f.alpha_deg,f.beta_deg,a.systems.state().controls.pitch,f.nz,f.climb_mps,f.pitch_deg,signed_deg(f.heading_deg-field.heading_deg),f.roll_deg,a.commands.stick.roll,a.commands.stick.yaw,a.systems.state().gear_selected,a.commands.stick.throttle,f.engines[0].thrust_n,int(f.engines[0].running),a.systems.state().controls.speed_brake,f.fuel_kg,a.structure.integrity(),a.task.behavior.c_str());
        for(int i=0;i<part_count;++i)if(!hurt[i] && a.structure.section_health(i)<sound[i]-.02){
            hurt[i]=true;
            char note[96];std::snprintf(note,sizeof note,"%s%s at %.0f m, %.0f m/s, sink %.1f",r.harm.empty()?"":"; ",part_name(i).c_str(),line.north,f.cas_mps,f.wow?sinking:-f.climb_mps);
            r.harm+=note;
        }
        if(a.commands.gear_down && !f.wow && !r.touched){
            if(!down){
                ++r.lowerings;
                r.out_cas=std::max(r.out_cas,f.cas_mps);r.out_sink=std::max(r.out_sink,-f.climb_mps);
                r.out_above=std::max(r.out_above,above);r.out_right=std::max(r.out_right,std::abs(line.east));
                r.out_line=std::max(r.out_line,std::abs(signed_deg(f.heading_deg-field.heading_deg)));
            }
            r.lowered=true;
            r.worst_sink=std::max(r.worst_sink,-f.climb_mps);r.worst_cas=std::max(r.worst_cas,f.cas_mps);
            r.worst_above=std::max(r.worst_above,above);r.worst_pitch=std::min(r.worst_pitch,f.pitch_deg);
            r.worst_line=std::max(r.worst_line,std::abs(signed_deg(f.heading_deg-field.heading_deg)));
            r.final_s+=.25;
        }
        down=a.commands.gear_down;
        if(f.wow && !r.touched){
            r.touched=true;r.touch_sink=sinking;r.touch_cas=f.cas_mps;r.touch_along=line.north;r.touch_right=line.east;
        }
        sinking=-f.climb_mps;
        if(r.touched && f.wow && std::hypot(f.north_mps,f.east_mps)<18.){
            r.stopped=true;r.stop_along=line.north;r.stop_right=line.east;r.worn=whole-a.structure.integrity();break;
        }
    }
    if(trace)for(const auto& e:w.history)std::printf("   event %6.2f s  %s part %d  %.3f\n",double(e.tick)/w.hz,e.name.c_str(),e.part,e.value);
    // A quarter-second pilot sample can miss the peak before the first
    // wheel load and can miss skin contact altogether. Keep both checks.
    bool first=true;
    for(const auto& event:w.history)if(event.actor==0){
        if(first && event.name=="touchdown"){r.wheel_sink=event.value;first=false;}
        if(event.name=="scrape")r.scraped=true;
    }
    return r;
}
void print(const Result& r){
    std::printf("%-12s %-20s %5.0f s  %-8s gear %d x, %4.0f s  sink %5.1f cas %5.1f above %5.0f pitch %5.1f off %4.0f  touch along %5.0f right %5.0f sink %4.1f cas %5.1f  %s\n",
        r.model.c_str(),r.start->name,r.time,r.stopped?"stopped":r.end?"lost":r.touched?"rolling":"airborne",
        r.lowerings,r.final_s,r.worst_sink,r.worst_cas,r.worst_above,r.worst_pitch,r.worst_line,
        r.touch_along,r.touch_right,r.touch_sink,r.touch_cas,r.fault().empty()?"good":("BAD "+r.fault()).c_str());
    if(!r.harm.empty())std::printf("%-12s %-20s weakened: %s\n",r.model.c_str(),r.start->name,r.harm.c_str());
}
std::vector<Result> run(const std::vector<std::pair<std::string,const Case*>>& jobs,double limit){
    std::vector<Result> out(jobs.size());
    std::atomic<size_t> next{0};
    std::vector<std::thread> team;
    const unsigned n=std::clamp(std::thread::hardware_concurrency(),1u,8u);
    std::mutex paper;
    for(unsigned i=0;i<n;++i)team.emplace_back([&]{
        Terrain ground("data/terrain/strait.acd");
        for(size_t k;(k=next++)<jobs.size();){
            try{out[k]=fly(ground,jobs[k].first,*jobs[k].second,limit);}
            catch(const std::exception& e){out[k].model=jobs[k].first+" "+e.what();out[k].start=jobs[k].second;out[k].end=-1;}
            const std::scoped_lock hold(paper);
            print(out[k]);std::fflush(stdout);
        }
    });
    for(auto& t:team)t.join();
    return out;
}
} // namespace
int main(int argc,char** argv){
    std::filesystem::current_path(argc>1?argv[1]:".");
    const std::string mode=argc>2?argv[2]:"check";
    std::vector<std::pair<std::string,const Case*>> jobs;
    if(mode=="trace"){
        Terrain ground("data/terrain/strait.acd");
        print(fly(ground,argv[3],cases[std::stoi(argv[4])],900.,true));
        return 0;
    }
    // Include the long delta's straight and asymmetric approaches, the
    // vulnerable ventral tail, and the high-aspect wing on short final.
    constexpr std::pair<const char*,int> quick[]{
        {"F-15C",3},{"Mirage-2000-5",7},{"Su-15TM",5},{"B737-800",4},{"B-52H",5},{"C-130H",8},{"J-7G",9},{"MiG-29A",10},
        {"Tu-144D",0},{"Tu-144D",10},{"B-1B",0},{"J-8I",0},{"U-2S",0},
        {"MiG-31B",10},{"SR-71A",10},
        // Nose-first on a light wing, roll lost to the brakes, slow roll
        // trim, and a run along the runway on one engine.
        // A long nose that must be flown onto its wheel.
        {"SH-5",0},{"B-52H",4},{"F-111F",10},{"Su-15TM",10},{"A380-841",8}};
    if(mode=="check")for(const auto& [id,start]:quick)jobs.emplace_back(id,&cases[start]);
    else for(const auto id:airframe_ids())
        if(argc<4 || std::string(argv[3])=="all" || (","+std::string(argv[3])+",").find(","+std::string(id)+",")!=std::string::npos)
            for(const auto& c:cases)if((!c.dead_engine || airframe(id).engine_count>1) && (argc<5 || &c==&cases[std::stoi(argv[4])]))
                jobs.emplace_back(std::string(id),&c);
    int good=0;
    for(const auto& r:run(jobs,900.))good+=r.fault().empty();
    std::printf("%d of %zu came home well\n",good,jobs.size());
    return mode=="check" && good<int(jobs.size());
}
