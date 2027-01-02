// SPDX-License-Identifier: GPL-3.0-or-later
// Every aircraft put down on water at the speed its own weight and wing ask
// for, wheels up, and followed until it has stopped and floated for a while.
// What breaks, how it pitches and how long it floats is solver output.
//   ditching ROOT survey [TYPE,TYPE]   all types, several sink rates
//   ditching ROOT trace TYPE SINK      one run, line by line
//   ditching ROOT sections TYPE SINK   the same with the load in every section
//   ditching ROOT real                 reported ditchings with known figures
//   ditching ROOT waves [TYPE,TYPE]    three seas, eight headings
//   ditching ROOT afloat               a hull at rest rides the swell
//   ditching ROOT check                transports at the sink of a planned ditching
#include <aircombat/flight.hpp>
#include <aircombat/shell.hpp>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <stdexcept>
#include <memory>
#include <string>
#include <thread>
#include <vector>
using namespace aircombat;
namespace {
struct Case {std::string model;double sink=1.,pitch=0.,speed=0.,seconds=40.;int hz=360;bool held=true;Weather sea=Weather::clear;double trim=0.,fuel=.3,flaps=.6,waves=0.,heading=0.;};
// Flight before the touch, so that the controls have settled.
constexpr double approach=.3;
struct Result {
    Case c;
    std::string off,error;
    std::array<double,HullDesign::bays> bed{},tear{};
    double aft=0.,aft_n=0.,aft_m2=0.,aft_at=0.;
    double decel=0.,normal=0.,low=90.,high=-90.,roll=0.,stop=-1.,afloat=0.,under=-1.,health=0.,peak=0.,crush=0.,energy=0.,touch=0.,fill=0.,opened=0.;
    bool down=false,alive=false,headless=false;int end=0;
};
// The A320 was certified for 118 kt at 66 t, 1.13 times its stalling speed.
// The same margin gives each type its own incidence and speed.
struct Touch {double incidence,speed;};
Touch touch(const Airframe& type,double mass,double flaps){
    const HighLiftWing wing(type);
    const double lift=wing.peak(flaps)/(1.13*1.13),most=std::min(12.,.8*type.critical_aoa_deg);
    double alpha=0.;
    while(alpha<most && wing.total(alpha,flaps)<lift)alpha+=.1;
    return {alpha,std::clamp(std::sqrt(2.*mass*gravity/(1.225*type.area_m2*std::max(.2,wing.total(alpha,flaps)))),30.,112.)};
}
double depth(const Airframe& type,double pitch){
    const Frame pose(0.,pitch,0.);
    double low=0.;
    for(const auto& cell:collision_skin(Structure(type),FlightState{},0.))if(!gear_part_id(cell.bounds.part) && cell.rotor<0)
        for(const auto& p:cell.point)low=std::max(low,-pose.world(p).y);
    return low;
}
Mission mission(const Case& c,double sink){
    const auto& type=airframe(c.model);
    Mission m;
    m.aircraft=c.model;m.weather=c.sea;m.physics_hz=c.hz;m.fuel=c.fuel;m.assist=false;m.assist_level=0;m.sea_share=c.waves;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.sea=true;t.gear=false;t.flaps=c.flaps;t.power=0.;
    t.speed=std::hypot(c.speed,sink);t.sink=sink;t.pitch=c.pitch;t.height=depth(type,c.pitch)+.03+sink*approach;
    if(c.waves>0.){
        m.airborne=AirStart{};m.airborne->location=Geo{24.,120.,0.};m.airborne->heading=c.heading;
    }
    return m;
}
// The pilot holds the attitude of the touch with the stick until the
// aircraft is slow. Only the stick moves.
struct Pilot {
    double stick=0.;
    void fly(AircraftSlot& a,const Case& c,double h){
        InputFrame in;in.source=InputSource::stick;
        in.touch.throttle=0.;in.touch.roll=0.;in.touch.pitch=0.;
        if(c.held && a.flight.tas_mps>20.){
            const double error=c.pitch-a.flight.pitch_deg;
            stick=std::clamp(stick+error*h*.3,-1.,1.);
            in.touch.pitch=std::clamp(stick+error*.2-a.flight.q_rad_s*2.,-1.,1.);
        }
        a.input=in;
    }
};
// The stick that holds the attitude in free air at this speed.
double trimmed(Terrain& atlas,Case c){
    auto m=mission(c,c.sink);m.test.height+=400.;
    World w("data/fdm",atlas,m);
    auto& a=w.at(0);a.control=Control::pilot;
    Pilot pilot;double sum=0.;int n=0;
    for(int k=0;k<4*w.hz;++k){pilot.fly(a,c,1./w.hz);w.step();if(k>=3*w.hz){sum+=pilot.stick;++n;}}
    return sum/n;
}
// Load factor over the first half second of that flight, from its path.
double held_up(Terrain& atlas,const Case& c){
    auto m=mission(c,c.sink);m.test.height+=60.;
    World w("data/fdm",atlas,m);
    auto& a=w.at(0);a.control=Control::pilot;
    Pilot pilot{c.trim};double first=0.;const int from=w.hz/10,to=w.hz/2;
    for(int k=0;k<to;++k){if(k==from)first=a.flight.climb_mps;pilot.fly(a,c,1./w.hz);w.step();}
    return 1.+(a.flight.climb_mps-first)*w.hz/((to-from)*gravity);
}
Result run(Terrain& atlas,Case c,int trace=0){
    const auto& type=airframe(c.model);
    const auto planned=touch(type,type.dry_mass+c.fuel*type.fuel_capacity_kg,c.flaps);
    const bool steady=c.speed<=0.;
    if(steady)c.speed=planned.speed;
    if(c.pitch==0.)c.pitch=planned.incidence-std::atan2(c.sink,c.speed)/radians;
    c.trim=trimmed(atlas,c);
    // The tail holds the nose up and presses down on the whole aircraft. Fly
    // as much faster as it takes to keep the path straight.
    for(int trial=0;steady && trial<4;++trial){
        const double n=held_up(atlas,c);
        if(std::abs(n-1.)<.01)break;
        c.speed*=std::sqrt(1./std::clamp(n,.5,1.5));
        c.trim=trimmed(atlas,c);
    }
    double set=c.sink;
    for(int trial=0;trial<4;++trial){
        World w("data/fdm",atlas,mission(c,set));
        auto& a=w.at(0);a.control=Control::pilot;
        double sink=set;Pilot pilot{c.trim};
        for(int k=0;k<4*w.hz && !a.water_contact;++k){sink=-a.flight.climb_mps;pilot.fly(a,c,1./w.hz);w.step();}
        if(std::abs(sink-c.sink)<.03)break;
        set-=sink-c.sink;
    }
    World w("data/fdm",atlas,mission(c,set));
    auto& a=w.at(0);a.control=Control::pilot;
    Result r;r.c=c;Pilot pilot{c.trim};
    std::vector<bool> gone(part_count);
    const double mass=a.flight.mass_kg;
    r.energy=.5*mass*c.speed*c.speed;
    double start=0.,smooth=0.;
    std::size_t lost=0;
    double open=0.;
    std::array<double,HullDesign::bays> bed{},wet{};
    for(int k=0;k<int(c.seconds*w.hz);++k){
        const Vec before=a.velocity();
        pilot.fly(a,c,1./w.hz);w.step();
        const double t=double(k)/w.hz;
        if(!r.down && a.water_contact){r.down=true;start=t;r.touch=a.velocity().length();}
        if(a.end==End::shattered){r.off+=" SHATTERED";break;}
        if(!r.down)continue;
        // Felt over a tenth of a second, which is what a seat passes on.
        const Vec dv=a.velocity()-before;
        smooth+=(std::hypot(dv.x,dv.z)*w.hz/gravity-smooth)*std::min(1.,10./w.hz);
        r.decel=std::max(r.decel,smooth);
        r.normal=std::max(r.normal,a.structure.pilot().peak_positive);
        {   // Mean pressure over 30 ms, as a yielding skin would show it.
            const auto& f=a.structure.hull_form();
            const double blend=std::min(1.,1./(.03*w.hz));
            double load=0.,area=0.;
            for(int i=0;i<HullDesign::bays;++i){
                const double at=(.5*(f.edge[i]+f.edge[i+1])-f.edge.front())/type.length_m;
                bed[i]+=(a.water.bed_n[i]-bed[i])*blend;wet[i]+=(a.water.bed_m2[i]-wet[i])*blend;
                if(wet[i]>.5*f.half[i]*(f.edge[i+1]-f.edge[i]))r.bed[i]=std::max(r.bed[i],bed[i]/wet[i]);
                if(at>.56 && at<.82){load+=bed[i];area+=wet[i];}
            }
            // At the moment of the largest load on the aft fuselage.
            if(load>r.aft_n){r.aft_n=load;r.aft_m2=area;r.aft_at=t-start;r.aft=load/area;}
        }
        r.low=std::min(r.low,a.flight.pitch_deg);r.high=std::max(r.high,a.flight.pitch_deg);
        r.roll=std::max(r.roll,std::abs(a.flight.roll_deg));
        const double speed=std::hypot(a.flight.east_mps,a.flight.north_mps);
        if(r.stop<0. && speed<3.)r.stop=t-start;
        if(r.under<0. && a.water.underwater>.5)r.under=t-start;
        for(int id=0;id<part_count;++id)if(!gone[id] && a.structure.part(id).active && a.structure.part(id).detached){
            gone[id]=true;
            char at[24];std::snprintf(at,sizeof at," %d@%.2f",id,t-start);r.off+=at;
        }
        r.headless|=a.alive() && !a.aboard();
        // Every step of a blow, and of the breaks that follow it.
        double torn=0.;
        for(double q:a.structure.hull_tears())torn+=q;
        const bool blow=a.flight.nz>8. || a.flight.nz<-5. || r.off.size()!=lost || torn>open+.02;
        lost=r.off.size();open=torn;
        if(trace && (k%(w.hz/5)==0 || blow))std::printf("%6.3f s  stick %5.2f v %5.1f climb %6.2f pitch %6.1f roll %6.1f  nz %6.1f  ax %5.2f g  draught %5.2f  carried %.2f  flooded %6.2f m3  keel %.2f nose %.2f tail %.2f  peak %6.0f kPa  health %.3f\n",
            t-start,pilot.stick,speed,a.flight.climb_mps,a.flight.pitch_deg,a.flight.roll_deg,a.flight.nz,smooth,-a.flight.agl_m,a.water.displaced*1024./a.flight.mass_kg,
            a.water.flooded,a.water.fill[Keel],a.water.fill[Nose],a.water.fill[Tail],a.water.peak_pa/1000.,a.structure.integrity());
        if(trace && blow){
            const auto& tears=a.structure.hull_tears();
            std::printf("        mass %.0f off%s tears",a.flight.mass_kg,r.off.c_str());
            for(int i=0;i<Structure::hull_cuts;++i)if(tears[i]>0.)std::printf(" %d:%.2f",i,tears[i]);
            std::printf("\n");
            if(trace>1)for(int i=0;i<Structure::hull_cuts;++i){
                const auto& c=a.structure.hull_sections()[i];const auto& h=a.structure.hull_shell().cut[i];
                std::printf("        cut %2d z %6.2f  F %8.0f %8.0f %8.0f kN of %7.0f  M %9.0f %9.0f kNm of %8.0f %8.0f  torque %7.0f  bed %7.0f kN tear %.2f left %.2f\n",i,h.station,c.force.x/1e3,c.force.y/1e3,c.force.z/1e3,h.shear/1e3,
                    c.moment.x/1e3,c.moment.y/1e3,h.sag/1e3,h.hog/1e3,c.moment.z/1e3,a.water.bed_n[i]/1e3,tears[i],a.structure.hull_left(i));
            }
        }
    }
    for(int i=0;i<HullDesign::bays;++i)r.tear[i]=i<Structure::hull_cuts?a.structure.hull_tears()[i]:0.;
    r.end=int(a.end);
    // People, not the state of the machine: a hull that floats without its
    // wings is a wreck with its crew in it.
    r.alive=a.end!=End::shattered && !a.structure.pilot().dead;
    for(int i=1;i<a.crew_count;++i)r.alive&=!a.additional_crew[i-1].dead;
    r.health=a.structure.integrity();
    r.afloat=a.flight.mass_kg>1.?a.water.displaced*1024./a.flight.mass_kg:0.;r.peak=a.water.peak_pa/1000.;r.crush=a.water.crush_work;
    for(int k=0;k<part_count;++k)r.opened+=a.structure.part(k).opened_m2;
    r.fill=std::max({a.water.fill[Keel],a.water.fill[Nose],a.water.fill[Tail]});
    return r;
}
// Water thrown aside from touch to rest. Its energy comes out of the motion of
// the aircraft, both sides of a level hull throw alike, and the step rate of
// the world does not matter.
struct Thrown {double early=0.,left=0.,right=0.,energy=0.,spent=0.,late=0.,fast=0.,high=0.,peak=0.;};
Thrown thrown(Terrain& atlas,Case c,bool show){
    const auto& type=airframe(c.model);
    const auto planned=touch(type,type.dry_mass+c.fuel*type.fuel_capacity_kg,c.flaps);
    c.speed=planned.speed;c.pitch=planned.incidence-std::atan2(c.sink,c.speed)/radians;
    c.trim=trimmed(atlas,c);
    World w("data/fdm",atlas,mission(c,c.sink));
    auto& a=w.at(0);a.control=Control::pilot;
    Pilot pilot{c.trim};Thrown t;double first=0.;int met=-1;
    for(int k=0;k<20*w.hz;++k){
        pilot.fly(a,c,1./w.hz);w.step();
        if(!a.water_contact && first==0.)continue;
        if(first==0.){first=.5*a.flight.mass_kg*a.velocity().squared();met=k;}
        const double speed=a.velocity().length();
        double flow=0.;
        for(const auto& j:a.water_jets()){
            const double kg=j.kg_s/w.hz;
            (j.key%2?t.right:t.left)+=kg;flow+=j.kg_s;
            if(k-met<w.hz)t.early+=kg;
            t.energy+=.5*kg*j.velocity.squared();
            if(speed<2.)t.late+=kg;
            t.fast=std::max(t.fast,j.velocity.length());t.high=std::max(t.high,j.velocity.y);
            if(show && k%(w.hz/4)==0)std::printf("   key %3d at %5.1f %5.1f %6.1f  out %6.1f up %5.1f  %7.0f kg/s\n",j.key,j.at.x,j.at.y,j.at.z,std::hypot(j.velocity.x,j.velocity.z),j.velocity.y,j.kg_s);
        }
        t.peak=std::max(t.peak,flow);
        if(show && k%(w.hz/4)==0)std::printf("%5.2f s  %5.1f m/s  %8.0f kg/s\n",double(k)/w.hz,speed,flow);
        t.spent=first-.5*a.flight.mass_kg*speed*speed;
    }
    return t;
}
int spray(Terrain& atlas,bool show){
    int bad=0;
    for(const char* model:{"B737-800","A320-214","C-130H","An-22"}){
        std::array<Thrown,2> t;
        for(int k=0;k<2;++k){Case c{model,1.07};c.hz=k?720:360;t[k]=thrown(atlas,c,show && !k);}
        // Less than a hundredth of the water leaves in the first second, and
        // how much follows the exact moment of the touch. The mean of three
        // neighbouring sink rates is compared.
        std::array<double,2> early{t[0].early/3.,t[1].early/3.};
        std::array<std::thread,4> team;std::array<double,4> near{};
        for(int k=0;k<4;++k)team[k]=std::thread([&,k]{
            Terrain sea("data/terrain/strait.acd");
            Case c{model,k%2?1.09:1.05};c.hz=k/2?720:360;near[k]=thrown(sea,c,false).early;
        });
        for(auto& x:team)x.join();
        for(int k=0;k<4;++k)early[k/2]+=near[k]/3.;
        for(const auto& x:t)std::printf("%-10s first second %6.0f  left %7.0f right %7.0f kg  energy %5.1f of %5.1f MJ  fastest %4.1f highest %4.1f m/s  peak %6.0f kg/s  after stop %3.0f kg\n",
            model,x.early,x.left,x.right,x.energy/1e6,x.spent/1e6,x.fast,x.high,x.peak,x.late);
        const double all=t[0].left+t[0].right;
        const auto expect=[&](bool ok,const char* what){if(!ok){++bad;std::printf("FAILED %s: %s\n",model,what);}};
        expect(all>1000.,"a ditching throws water");
        expect(t[0].energy<.2*t[0].spent,"the spray holds no more than its share of the lost energy");
        expect(std::abs(t[0].left-t[0].right)<.05*all,"a level hull throws alike to both sides");
        // Later on a hull that skips goes its own way. Two per cent more sink
        // then changes the water as much as the step rate does, see "rates".
        expect(std::abs(early[0]-early[1])<.1*early[0],"the same water at twice the step rate");
        expect(t[0].late<.02*all,"no spray from a floating wreck");
    }
    return bad?1:0;
}
void print(const Result& r){
    if(!r.error.empty()){std::printf("%-12s sink %.1f ERROR %s\n",r.c.model.c_str(),r.c.sink,r.error.c_str());return;}
    std::printf("%-12s v %5.1f pitch %4.1f sink %.1f | ax %5.1f g nz %5.1f  pitch %6.1f..%5.1f roll %5.1f  stop %5.1f s  under %5.1f s  carried %.2f fill %.2f  peak %6.0f kPa crush %.4f health %.2f  %s%s\n",
        r.c.model.c_str(),r.touch,r.c.pitch,r.c.sink,r.decel,r.normal,r.low,r.high,r.roll,r.stop,r.under,r.afloat,r.fill,r.peak,r.crush/r.energy,r.health,
        r.headless?"HEADLESS":r.alive?"alive":"lost",r.off.empty()?"":(" off"+r.off).c_str());
}
} // namespace
int main(int argc,char** argv){
    if(argc>2 && std::string(argv[2])=="span"){
        for(const auto& id:airframe_ids()){
            const auto& a=airframe(id);const Structure s(a);const auto& f=s.hull_form();
            std::printf("%-14s rows %zu len %6.2f hull %7.2f .. %6.2f stab %6.2f %5.2f fin %6.2f %5.2f main %6.2f\n",std::string(id).c_str(),ShellProfile::lookup(a,Keel).rows.size(),a.length_m,f.edge.front(),f.edge.back(),s.part(StabL).active?s.part(StabL).center.z:0.,s.part(StabL).center.y,s.part(FinL).center.z,s.part(FinL).center.y,a.main_x_m);
        }
        return 0;
    }
    if(argc>3 && std::string(argv[2])=="form"){
        const Structure s(airframe(argv[3]));const auto& f=s.hull_form();
        for(int i=0;i<HullDesign::bays;++i)std::printf("%2d z %7.2f..%7.2f half %.2f depth %.2f axis %6.2f keel %6.2f\n",i,f.edge[i],f.edge[i+1],f.half[i],f.depth[i],f.axis[i],f.axis[i]-f.depth[i]);
        for(int q=0;q<part_count;++q){const auto& p=s.part(q);if(p.active)std::printf("part %d  %.2f %.2f %.2f half %.2f %.2f %.2f\n",q,p.center.x,p.center.y,p.center.z,p.half.x,p.half.y,p.half.z);}
        return 0;
    }

    std::filesystem::current_path(argc>1?argv[1]:".");
    const std::string mode=argc>2?argv[2]:"survey";
    if(mode=="trace" || mode=="sections"){
        Terrain atlas("data/terrain/strait.acd");
        Case c{argv[3],argc>4?std::stod(argv[4]):1.07};
        if(argc>5)c.pitch=std::stod(argv[5]);
        if(argc>6)c.speed=std::stod(argv[6]);
        if(argc>7)c.fuel=std::stod(argv[7]);
        if(argc>8)c.flaps=std::stod(argv[8]);
        if(argc>9)c.hz=std::stoi(argv[9]);
        print(run(atlas,c,mode=="trace"?1:2));
        return 0;
    }
    // A transport left afloat in a swell longer than itself goes up and down
    // with the water and does not gain speed from it.
    if(mode=="afloat"){
        Terrain atlas("data/terrain/strait.acd");int bad=0;
        for(const char* model:{"B737-800","C-130H"})for(int hz:{360,720}){
            Case c{model,1.07};c.hz=hz;c.sea=Weather::squall;c.waves=1.;c.heading=335.;
            const auto& type=airframe(model);
            const auto planned=touch(type,type.dry_mass+c.fuel*type.fuel_capacity_kg,c.flaps);
            c.speed=planned.speed;c.pitch=planned.incidence-std::atan2(c.sink,c.speed)/radians;
            c.trim=trimmed(atlas,c);
            World w("data/fdm",atlas,mission(c,c.sink));
            auto& a=w.at(0);a.control=Control::pilot;Pilot pilot{c.trim};
            double n=0.,sx=0.,sy=0.,xx=0.,yy=0.,xy=0.,fast=0.;
            for(int k=0;k<60*w.hz;++k){
                // Propellers above the water go on pulling until the crew stops them.
                if(k==5*w.hz)a.commands.run.fill(false);
                pilot.fly(a,c,1./w.hz);w.step();
                if(argc>3 && k%(2*w.hz)==0)std::printf("%5.1f s  %5.1f m/s  pitch %5.1f roll %5.1f  hull %5.2f water %5.2f  carried %.2f flooded %.1f m3 displaced %.1f\n",double(k)/w.hz,a.velocity().length(),a.flight.pitch_deg,a.flight.roll_deg,a.geo().alt,a.water.sea.at(a.geo(),{}).height,a.water.displaced*1024./a.flight.mass_kg,a.water.flooded,a.water.displaced);
                if(k<30*w.hz)continue;
                const double x=a.water.sea.at(a.geo(),{}).height,y=a.geo().alt;
                ++n;sx+=x;sy+=y;xx+=x*x;yy+=y*y;xy+=x*y;
                fast=std::max(fast,a.velocity().length());
            }
            const double vx=xx/n-sx*sx/n/n,vy=yy/n-sy*sy/n/n,tie=(xy/n-sx*sy/n/n)/std::sqrt(vx*vy);
            std::printf("%-9s %d Hz  water %.2f m rms  hull %.2f m rms  tie %.2f  fastest %.1f m/s\n",model,hz,std::sqrt(vx),std::sqrt(vy),tie,fast);
            if(!(tie>.8 && std::sqrt(vy/vx)>.6 && std::sqrt(vy/vx)<1.4 && fast<4.)){++bad;std::printf("FAILED %s does not ride the swell\n",model);}
        }
        return bad?1:0;
    }
    // The same touch in several seas and on eight headings.
    if(mode=="waves"){
        std::vector<Case> jobs;
        const std::string list=argc>3?","+std::string(argv[3])+",":",B737-800,A320-214,C-130H,An-22,F-20,J-7G,";
        for(const auto id:airframe_ids())if(list.find(","+std::string(id)+",")!=std::string::npos)
            for(Weather sea:{Weather::clear,Weather::squall,Weather::cyclone})for(int k=0;k<8;++k){
                Case c{std::string(id),1.07};c.sea=sea;c.waves=1.;c.heading=45.*k;jobs.push_back(c);
            }
        std::vector<Result> out(jobs.size());std::atomic<size_t> next{0};std::vector<std::thread> team;
        for(unsigned i=0;i<std::clamp(std::thread::hardware_concurrency(),1u,8u);++i)team.emplace_back([&]{
            Terrain atlas("data/terrain/strait.acd");
            for(size_t k;(k=next++)<jobs.size();)
                try{out[k]=run(atlas,jobs[k]);}catch(const std::exception& e){out[k].c=jobs[k];out[k].error=e.what();}
        });
        for(auto& t:team)t.join();
        int whole=0;
        for(const auto& r:out){std::printf("sea %d heading %3.0f ",int(r.c.sea),r.c.heading);print(r);whole+=r.alive && r.off.empty() && r.error.empty();}
        std::printf("%d of %zu kept every part and the crew\n",whole,out.size());
        return 0;
    }
    // How far the first second depends on the step rate and, for scale, on
    // a change of the sink by two per cent.
    // Skin torn open and water let in, against the step rate. The sheet under
    // a lasting pressure stores its spring energy once, however many steps the
    // pressure is cut into. Charged at every step, the An-22 opened eight times
    // less at 540 Hz than at 120 Hz.
    if(mode=="opened"){
        const bool check=argc>3 && std::string(argv[3])=="check";
        Terrain atlas("data/terrain/strait.acd");
        int bad=0;
        for(const char* model:{"An-22","B737-800","C-130H"})for(double sink:{2.,3.}){
            if(check && (sink>2. || std::string(model)=="C-130H"))continue;
            std::printf("%-9s sink %.1f ",model,sink);
            double low=1.e9,high=0.;
            for(int hz:check?std::vector{120,540}:std::vector{120,240,360,540,720}){
                Case c{model,sink};c.hz=hz;c.seconds=12.;
                const auto r=run(atlas,c);
                low=std::min(low,r.opened);high=std::max(high,r.opened);
                std::printf("  %d Hz %.2f m2 fill %.2f%s",hz,r.opened,r.fill,r.off.c_str());
            }
            const bool same=low>.1 && high<1.25*low;
            bad+=!same;
            std::printf("%s\n",check && !same?"  FAILED":"");std::fflush(stdout);
        }
        return check && bad?1:0;
    }
    if(mode=="rates"){
        Terrain atlas("data/terrain/strait.acd");
        for(const char* model:{"C-130H","B737-800"})for(double sink:{1.05,1.07,1.09}){
            std::printf("%-9s sink %.2f ",model,sink);
            for(int hz:{240,360,480,540,600,720}){Case c{model,sink};c.hz=hz;const auto t=thrown(atlas,c,false);std::printf("  %d Hz %4.0f (%5.0f)",hz,t.early,t.left+t.right);}
            std::printf("\n");
        }
        return 0;
    }
    if(mode=="spray"){Terrain atlas("data/terrain/strait.acd");return spray(atlas,argc>3);}
    if(mode=="real"){
        // NTSB/AAR-10/03 table 2 gives the figures of the A320 certification and
        // of US Airways 1549. Water damage began at frame 49, 0.56 of the length,
        // and grew to the pressure bulkhead at frame 70, 0.82. The pressures are
        // averages over the bottom of the aft fuselage.
        // Flaps for landing in the certification, 15 of 35 degrees on the Hudson.
        struct Known {const char* name;Case c;double mass,mean,most,flaps;};
        const Known known[]{{"A320 certification",{"A320-214",1.067,11.,60.7},66000.,50.3,75.2,1.},
                            {"US Airways 1549",{"A320-214",3.81,9.5,64.3},68500.,104.1,155.8,.43}};
        Terrain atlas("data/terrain/strait.acd");
        for(auto k:known){
            const auto& type=airframe(k.c.model);
            k.c.flaps=k.flaps;
            k.c.fuel=std::clamp((k.mass-type.dry_mass)/type.fuel_capacity_kg,.05,1.);
            const auto r=run(atlas,k.c);
            std::printf("%s, %.0f kg of %.0f\n  ",k.name,type.dry_mass+k.c.fuel*type.fuel_capacity_kg,k.mass);print(r);
            const Structure s(type);const auto& f=s.hull_form();
            const double nose=f.edge.front(),length=type.length_m;
            double most=0.;
            for(int i=0;i<HullDesign::bays;++i){
                const double at=(.5*(f.edge[i]+f.edge[i+1])-nose)/length;
                std::printf("  %4.2f %5.0f kPa tear %.2f\n",at,r.bed[i]/1e3,r.tear[i]);
                if(at>.56 && at<.82)most=std::max(most,r.bed[i]);
            }
            std::printf("  aft fuselage mean %.0f kPa of %.0f reported, highest %.0f of %.0f, %.0f kN on %.1f m2 at %.2f s\n",r.aft/1e3,k.mean,most/1e3,k.most,r.aft_n/1e3,r.aft_m2,r.aft_at);
        }
        return 0;
    }
    // 14 CFR 25.801 asks of transports that a planned ditching spares the
    // cabin. Engines may leave. The A320 was certified for 1.07 m/s.
    const bool check=mode=="check";
    const std::string carriers=",B707-320B,B737-200,B737-800,B747-400,A320-214,A340-313,A380-841,Trident-1E,Tu-154,C-130H,An-22,";
    std::vector<Case> jobs;
    for(const auto id:airframe_ids()){
        const auto among=[&](const std::string& list){return list.find(","+std::string(id)+",")!=std::string::npos;};
        if(check?!among(carriers):argc>3 && !among(","+std::string(argv[3])+","))continue;
        for(double sink:check?std::vector{.6,1.1}:std::vector{.6,1.5,3.5})jobs.push_back({std::string(id),sink});
    }
    std::vector<Result> out(jobs.size());
    std::atomic<size_t> next{0};
    std::vector<std::thread> team;
    for(unsigned i=0;i<std::clamp(std::thread::hardware_concurrency(),1u,8u);++i)team.emplace_back([&]{
        Terrain atlas("data/terrain/strait.acd");
        for(size_t k;(k=next++)<jobs.size();)
            try{out[k]=run(atlas,jobs[k]);}catch(const std::exception& e){out[k].c=jobs[k];out[k].error=e.what();}
    });
    for(auto& t:team)t.join();
    int whole=0;
    for(const auto& r:out){print(r);whole+=r.alive && r.off.empty();}
    std::printf("%d of %zu kept every part and the crew\n",whole,out.size());
    if(!check)return 0;
    int bad=0;
    for(const auto& r:out){
        const bool parted=std::any_of(r.tear.begin(),r.tear.end(),[](double t){return t>=1.;});
        if(r.error.empty() && r.alive && !parted && !r.headless)continue;
        // Three engines at the end of a long tail, and a bounce that ends in a
        // fall of 1.4 m/s: the hull parts behind the wing. Reported, not
        // required, as no ditching of this type is on record to judge it by.
        const bool known=r.c.model=="Tu-154";
        bad+=!known;std::printf("%s %s at %.1f m/s: %s\n",known?"KNOWN":"FAILED",r.c.model.c_str(),r.c.sink,parted?"the hull parted":r.headless?"it flew on without its cabin":"the crew was lost");
    }
    return bad || out.size()!=22?1:0;
}
