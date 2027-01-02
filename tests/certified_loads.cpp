// SPDX-License-Identifier: GPL-3.0-or-later
// Every type at the loads it is certified for. The structure must come back
// whole from the limit load factor, from pushing over, from a full rudder
// kick and full stick to one side and the other at manoeuvring speed, and from
// a landing at 3.05 m/s, and each fuselage section is compared with its own strength.
//   certified_loads ROOT [check|survey] [TYPE,TYPE]
#include <aircombat/flight.hpp>
#include <aircombat/terrain.hpp>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <string>
#include <thread>
#include <vector>
using namespace aircombat;
namespace {
enum Kind {pull,push,kick,roll,landing,kinds};
constexpr const char* names[]{"pull","push","kick","roll","landing"};
struct Result {
    std::string type,parts,error;Kind kind=pull;
    double reached=0.,ratio=0.,station=0.,cabin=0.;int cut=-1,links=0;
    double worst=0.;int part=-1;bool whole=true;
};
double share(const Structure& s,int i){
    const auto& c=s.hull_sections()[i];const auto& k=s.hull_shell().cut[i];
    return std::hypot(c.moment.x/(c.moment.x>0.?k.sag:k.hog),c.moment.y/k.side)+0.*k.area;
}
double low(const Airframe& type,double pitch){
    const Frame pose(0.,pitch,0.);
    double depth=0.;
    for(int i:{0,1,2}){
        const double side=i?(i==1?-1.:1.)*type.main_y_m:0.;
        depth=std::max(depth,-pose.world({side,-type.gear_height_m,i?type.main_x_m:type.nose_x_m}).y);
    }
    return depth;
}
Result run(Terrain& ground,const std::string& id,Kind kind,double show=-1.,double pace=1.){
    const auto& type=airframe(id);
    Mission m;m.aircraft=id;m.weather=Weather::clear;m.physics_hz=360;m.assist=false;m.assist_level=0;m.bare_controls=true;
    m.fuel=kind==landing?.35:.6;
    if(kind==landing){
        auto& t=m.test;t.kind=TestConditions::Kind::flight;t.gear=true;t.flaps=.67;t.power=.25;t.pitch=type.role==Role::fighter?6.:4.;
        const double mass=type.dry_mass+.35*type.fuel_capacity_kg;
        t.speed=std::clamp(std::sqrt(2.*mass*gravity/(1.225*type.area_m2*std::max(.3,1.2*type.plan.lift(std::min(9.,.7*type.critical_aoa_deg))))),45.,100.);
        t.speed*=pace;
        t.sink=3.05;t.height=low(type,t.pitch)+.1;
    }else{
        // Slow enough that the limit load needs most of the lift there is.
        double best=0.;
        for(double alpha=4.;alpha<=type.critical_aoa_deg;alpha+=1.)best=std::max(best,type.plan.lift(alpha));
        const double mass=type.dry_mass+.6*type.fuel_capacity_kg,height=3000.,rho=.909;
        auto& t=m.test;t.kind=TestConditions::Kind::flight;t.height=height;t.sink=0.;
        t.speed=std::min(.82*328.,std::sqrt(2.*mass*gravity*type.limit_g*(kind==kick || kind==roll?1.:1.5)/(rho*type.area_m2*best)));
        t.power=type.role==Role::fighter?.8:.7;
        const double lift=2.*mass*gravity/(rho*t.speed*t.speed*type.area_m2);
        double alpha=-4.;while(alpha<12. && type.plan.lift(alpha)<lift)alpha+=.1;
        t.pitch=alpha;
    }
    World w("data/fdm",ground,m);
    auto& a=w.at(0);a.control=Control::pilot;
    if(kind==landing && pace==1.){
        // 25.473: the lift equals the weight. Find the speed for it. The rear
        // wheels of a hanging truck may touch already, and they carry no lift.
        w.step();
        double wheels=0.;
        for(int i=0;i<type.leg_count;++i)wheels+=a.flight.wheels[i].load_n*tyre_count(type,i);
        const double lift=a.flight.nz-wheels/(a.flight.mass_kg*gravity);
        return run(ground,id,kind,show,std::clamp(std::sqrt(1./std::max(.3,lift)),.8,1.4));
    }
    Result r;r.type=id;r.kind=kind;
    InputFrame in;in.source=InputSource::stick;in.touch.throttle=kind==landing?.25:a.initial.starting_power*.84;
    in.touch.pitch=in.touch.roll=0.;
    const double target=kind==pull?type.limit_g:-.4*type.limit_g;
    double stick=0.;
    // 14 CFR 25.341(a): a gust of 50 ft/s from the side at this speed.
    const double slip=std::min(15.,15.24/std::max(60.,m.test.speed)/radians);
    const auto note=[&]{
        for(int i=0;i<Structure::hull_cuts;++i)if(const double q=share(a.structure,i);q>r.ratio){r.ratio=q;r.cut=i;r.station=a.structure.hull_shell().cut[i].station;}
        for(int k=0;k<part_count;++k){const auto& p=a.structure.part(k);if(p.active && p.bending_ratio>r.worst){r.worst=p.bending_ratio;r.part=k;}}
    };
    const double length=kind==landing?3.5:kind==roll?3.5:9.;
    for(int k=0;k<int(length*w.hz);++k){
        const double t=double(k)/w.hz;
        if(kind!=landing){
            // A slow ramp to the load factor, held by rate and load feedback.
            const double want=t<1.5 || kind==kick || kind==roll?1.:1.+(target-1.)*std::min(1.,(t-1.5)/4.);
            const double miss=(want-a.flight.nz)/type.limit_g;
            stick=std::clamp(stick+miss*fixed_dt*1.1,-1.,1.);
            in.touch.pitch=std::clamp(stick+miss*.12-a.flight.q_rad_s*.25+(want-1.)*gravity/std::max(60.,a.flight.tas_mps)*.25,-1.,1.);
            if(kind==kick && t>1.5)in.touch.yaw=std::min(1.,(t-1.5)/.4)*.5;
            // 14 CFR 25.349(a): the stick goes to its stop at once. It stays
            // until the roll has settled and comes back to the middle.
            if(kind==roll)in.touch.roll=t>1.5 && t<2.7?1.:0.;
        }
        a.input=in;w.step();
        if(t<1.45 && t>1. && kind==pull)for(int i=0;i<Structure::hull_cuts;++i)r.cabin=std::max(r.cabin,share(a.structure,i));
        if(kind==landing)r.reached=std::max(r.reached,a.flight.nz);
        else r.reached=kind==push?std::min(r.reached,a.flight.nz):kind==kick?std::max(r.reached,std::abs(a.flight.beta_deg)):kind==roll?std::max(r.reached,std::abs(a.flight.p_rad_s)):std::max(r.reached,a.flight.nz);
        if(show>=0. && (k%18==0 || a.structure.broken_links()>r.links)){
            int top=0;
            const auto worst=[&](int i){
                const auto& c=a.structure.hull_sections()[i];const auto& h=a.structure.hull_shell().cut[i];
                return a.structure.hull_tears()[i]*10.+std::max(share(a.structure,i),std::hypot(c.force.x,c.force.y)/h.shear+std::abs(c.moment.z)/h.torque);
            };
            for(int i=0;i<Structure::hull_cuts;++i)if(worst(i)>worst(top))top=i;
            const auto& cut=a.structure.hull_sections()[top];const auto& shell=a.structure.hull_shell().cut[top];
            std::printf("t %.3f agl %6.2f climb %5.2f pitch %5.1f nz %6.2f beta %5.1f section %.2f at %2d tear %.2f shear %.2f torque %.2f z %.1f links %d |",t,a.flight.agl_m,a.flight.climb_mps,a.flight.pitch_deg,a.flight.nz,a.flight.beta_deg,
                share(a.structure,top),top,a.structure.hull_tears()[top],std::hypot(cut.force.x,cut.force.y)/shell.shear,std::abs(cut.moment.z)/shell.torque,shell.station,a.structure.broken_links());
            for(int q=0;q<part_count;++q){const auto& p=a.structure.part(q);if(p.active && (p.detached || p.mount<.985))std::printf(" %d:%.2f",q,p.detached?0.:p.mount);}
            std::printf(" |");
            for(int q:{9,10,11,12}){const auto& p=a.structure.part(q);if(p.active && !p.detached)std::printf(" air%d %.1f %.1f kN m%.1f r%.2f",q,p.air_force.x/1e3,p.air_force.y/1e3,p.air_moment.length()/1e3,p.bending_ratio);}
            for(int q=0;q<airframe(id).leg_count;++q)if(a.flight.wheels[q].load_n>0.)std::printf(" leg%d %.0f kN %.2f",q,a.flight.wheels[q].load_n/1e3,a.flight.wheels[q].compression_m);
            const auto& hits=a.structure.contact_impulses();
            for(int q=0;q<part_count;++q)if(hits[q].length()>50.)std::printf(" hit%d %.0f",q,hits[q].length()*w.hz/1e3);
            std::printf("\n");r.links=a.structure.broken_links();
        }
        if(show>=0. && std::abs(t-show)<.5/w.hz){
            std::printf("t %.3f nz %.2f q %.3f mass %.0f tanks %.0f %.0f %.0f links %d\n",t,a.flight.nz,a.flight.q_rad_s,a.flight.mass_kg,a.flight.tanks_kg[0],a.flight.tanks_kg[1],a.flight.tanks_kg[2],a.structure.broken_links());
            for(int i=0;i<Structure::hull_cuts;++i){
                const auto& c=a.structure.hull_sections()[i];const auto& k=a.structure.hull_shell().cut[i];
                std::printf("  %2d z %7.2f  shear %8.1f kN  M %9.1f kNm side %8.1f  need sag %9.1f hog %9.1f  has %9.1f %9.1f  skin %.2f stringer %.2f half %.2f depth %.2f tear %.2f\n",i,k.station,c.force.y/1e3,c.moment.x/1e3,c.moment.y/1e3,k.need_sag/1e3,k.need_hog/1e3,k.sag/1e3,k.hog/1e3,k.skin*1e3,k.stringer*1e3,k.half,k.depth,a.structure.hull_tears()[i]);
            }
            for(int q=0;q<part_count;++q){const auto& p=a.structure.part(q);if(p.active)std::printf("  part %2d kg %8.0f air %9.1f %9.1f %9.1f kN  z %.2f half %.2f mount %.2f%s\n",q,p.mass,p.air_force.x/1e3,p.air_force.y/1e3,p.air_force.z/1e3,p.center.z,p.half.z,p.mount,p.detached?" off":"");}
        }
        note();
        if(a.end==End::shattered)break;
        // The certified load is met once. Beyond it the airframe may yield.
        if((kind==pull && a.flight.nz>=target) || (kind==push && a.flight.nz<=target) || (kind==kick && r.reached>=slip))break;
    }
    r.links=a.structure.broken_links();
    for(int k=0;k<part_count;++k){
        const auto& p=a.structure.part(k);
        if(!p.active)continue;
        char text[40];
        if(p.detached)std::snprintf(text,sizeof text," %d:off",k);
        else if(p.mount<.985)std::snprintf(text,sizeof text," %d:%.2f",k,p.mount);
        else continue;
        r.parts+=text;
    }
    r.whole=r.links==0 && r.parts.empty();
    return r;
}
} // namespace
int main(int argc,char** argv){
    std::filesystem::current_path(argc>1?argv[1]:".");
    const bool check=argc<3 || std::string(argv[2])=="check";
    if(argc>5 && std::string(argv[2])=="trace"){
        Terrain ground("data/terrain/strait.acd");
        run(ground,argv[3],Kind(std::stoi(argv[4])),std::stod(argv[5]));
        return 0;
    }
    std::vector<std::pair<std::string,Kind>> jobs;
    for(const auto id:airframe_ids())
        if(argc<4 || (","+std::string(argv[3])+",").find(","+std::string(id)+",")!=std::string::npos)
            for(int k=0;k<kinds;++k)jobs.emplace_back(std::string(id),Kind(k));
    std::vector<Result> out(jobs.size());
    std::atomic<size_t> next{0};
    std::vector<std::thread> team;
    for(unsigned i=0;i<std::clamp(std::thread::hardware_concurrency(),1u,8u);++i)team.emplace_back([&]{
        Terrain ground("data/terrain/strait.acd");
        for(size_t k;(k=next++)<jobs.size();)
            try{out[k]=run(ground,jobs[k].first,jobs[k].second);}
            catch(const std::exception& e){out[k].type=jobs[k].first;out[k].kind=jobs[k].second;out[k].error=e.what();out[k].whole=false;}
    });
    for(auto& t:team)t.join();
    int bad=0;
    for(const auto& r:out){
        if(!r.whole)++bad;
        if(!check || !r.whole)std::printf("%-14s %-8s limit %4.1f reached %6.2f | level %.2f of %.2f section %.2f at cut %2d z %6.2f | part %2d at %.2f | links %3d%s %s\n",
            r.type.c_str(),names[r.kind],airframe(r.type).limit_g,r.reached,r.cabin,1./1.5/airframe(r.type).limit_g,r.ratio,r.cut,r.station,r.part,r.worst,r.links,r.parts.c_str(),r.error.c_str());
    }
    std::printf("%d of %zu certified loads damaged the airframe\n",bad,out.size());
    return check && bad?1:0;
}
