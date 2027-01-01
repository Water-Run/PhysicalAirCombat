// SPDX-License-Identifier: GPL-3.0-or-later
// The wakes of wings and what they do to the aircraft that meet them.
//   wing_wake ROOT check     the cases CTest runs
//   wing_wake ROOT curve     wake of a few types against distance
//   wing_wake ROOT cost      time the field takes
#include <aircombat/flight.hpp>
#include <aircombat/terrain.hpp>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <iostream>
#include <cstdio>
#include <numbers>
#include <stdexcept>
#include <string>
using namespace aircombat;
namespace {
constexpr double pi=std::numbers::pi;
int failed=0;
void require(bool good,const std::string& what){
    if(good)return;
    ++failed;std::cout<<"FAILED  "<<what<<'\n';
}
// A wing flown along a straight line north, without any flight model.
struct Line {
    WingWake wake;
    WingWake::Source wing;
    double now=0.;
    Line(double span,double lift,double speed,double height=3000.){wing.span=span;wing.lift_n=lift;wing.speed=speed;wing.height=height;
        wing.right={1.,0.,0.};wing.up={0.,1.,0.};}
    void fly(double seconds,double dt,double dissipation=1.e-5){
        for(double end=now+seconds;now<end-1.e-9;now+=dt){
            wing.at={0.,0.,-wing.speed*now};
            wake.advance(now,wing,{},dissipation);
        }
        now-=dt; // the time of the last sample
    }
    double circulation()const{return wing.lift_n/(wing.density*wing.speed*pi/4.*wing.span);}
    // The trail this far behind the wing, and the air of a follower there.
    WakeAir behind(double distance,double span,double aside=0.,double above=0.)const{
        const double age=distance/wing.speed,gap=pi/4.*wing.span;
        const double down=circulation()/(2.*pi*gap)*age;
        std::vector<WingWake::Piece> pieces;
        const Vec at{aside,above-down,wing.at.z+distance};
        wake.near(now,at,0.,pieces);
        return wake_across(pieces,at,Frame{0.,0.,0.},span,span);
    }
};
// Two closed expressions: the wash halfway between the vortices, and the
// speed at which the pair sinks.
void theory(){
    Line b(40.,1.2e6,140.);
    b.fly(60.,1./60.);
    const double gap=pi/4.*40.,circulation=b.circulation();
    require(std::abs(b.wake.circulation()/circulation-1.)<1.e-9,"circulation from the lift");
    const auto middle=b.behind(1500.,4.);
    const double expected=-2.*circulation/(pi*gap);
    std::printf("  wash between the pair %.2f m/s, expected %.2f\n",middle.centre.y,expected);
    require(std::abs(middle.centre.y/expected-1.)<.1,"wash between the vortices");
    // The first station, sixty seconds old, has sunk by its own field.
    const auto& s=b.wake.stations().front();
    const double sink=-(s.at.y+s.motion.y*(b.now-s.stamp))/b.now;
    std::printf("  descent %.2f m/s, %.2f at first\n",sink,circulation/(2.*pi*gap));
    require(sink<circulation/(2.*pi*gap)*1.01 && sink>circulation/(2.*pi*gap)*.6,"descent of the pair");
    // Ahead of the wing the air rises a little, and far away it rests.
    require(b.behind(-6000.,10.).centre.length()<.01 && b.behind(1500.,10.,900.).centre.length()<1.e-9,"still air far away");
    // No lift, no wake. Negative lift turns the pair over.
    Line none(40.,0.,140.);none.fly(20.,1./60.);
    require(none.wake.stations().empty() && none.behind(300.,10.).centre.length()==0.,"wake without lift");
    Line push(40.,-1.2e6,140.);push.fly(30.,1./60.);
    std::vector<WingWake::Piece> pieces;
    push.wake.near(push.now,{0.,9.,push.wing.at.z+1000.},0.,pieces);
    require(WingWake::velocity(pieces,{0.,9.,push.wing.at.z+1000.}).y>1.,"wake of a push");
    // The clock of the sortie does not matter.
    Line slow(40.,1.2e6,140.);slow.fly(60.,1./30.);
    Line fast(40.,1.2e6,140.);fast.fly(60.,1./720.);
    for(double d:{300.,1500.,6000.}){
        const double x=slow.behind(d,11.,15.).gradient.lateral.y,y=fast.behind(d,11.,15.).gradient.lateral.y;
        require(std::abs(x-y)<.05*std::abs(y)+1.e-4,"rate of the clock at "+std::to_string(int(d))+" m: "+std::to_string(x)+" "+std::to_string(y));
    }
    // Rough air ends a wake early, and the ground spreads it.
    Line calm(40.,1.2e6,140.),rough(40.,1.2e6,140.);
    calm.fly(90.,1./60.,eddy_dissipation(Weather::clear));rough.fly(90.,1./60.,eddy_dissipation(Weather::thunder));
    // Both are compared sixty seconds behind the wing.
    const auto old=[](const Line& x){for(const auto& s:x.wake.stations())if(x.now-s.born<60.)return std::abs(s.strength/s.first);return 0.;};
    std::printf("  strength left after a minute %.2f in calm air, %.2f in a storm\n",old(calm),old(rough));
    require(old(calm)>.5 && old(rough)<.6*old(calm),"decay in rough air");
    Line low(40.,1.2e6,80.,15.);low.fly(40.,1./60.);
    require(low.wake.stations().front().spacing>1.5*low.wake.stations().back().spacing &&
            low.wake.stations().front().height>0.,"wake near the ground");
}
void curve(const char* name,double span,double mass,double speed,double density){
    std::printf("%s, %.0f t at %.0f m/s. Followed by an 11 m wing:\n",name,mass/1000.,speed);
    for(double distance:{200.,500.,1000.,2000.,4000.,8000.,12000.,16000.,24000.}){
        Line line(span,mass*gravity,speed);line.wing.density=density;
        line.fly(distance/speed+20.,1./60.);
        const double half=pi/8.*span;
        double wash=0.,roll=0.;
        // The trail sinks a little slower than the closed form, so search.
        for(double up=-5.;up<=.4*distance*.05+30.;up+=1.5){
            wash=std::min(wash,line.behind(distance,11.,0.,up).carried.y);
            for(double aside:{.9*half,half,1.1*half})roll=std::max(roll,std::abs(line.behind(distance,11.,aside,up).gradient.lateral.y));
        }
        std::printf("  %6.0f m  wash %6.2f m/s   roll %6.1f deg/s\n",distance,wash,roll*57.2958);
    }
}
struct Met {double roll=0.,rate=0.,nz_high=1.,nz_low=1.,sink=0.,across=0.,up=0.;Geo at{};bool alive=true;};
// A hands-off pilot behind, beside or across the path of a heavy aircraft.
Met meet(const std::string& root,Terrain& ground,const std::string& own,const std::string& other,bool wakes,int hz,
         double ahead,double aside,double above,double seconds){
    Mission m;m.scenario=Scenario::formation;m.weather=Weather::clear;m.physics_hz=hz;m.assist=true;m.assist_level=4;
    m.wing_wakes=wakes;
    Participant a;a.aircraft=own;a.control=Control::pilot;a.fuel=.5;
    Participant b;b.aircraft=other;b.fuel=.5;b.trail_m=-ahead;b.right_m=aside;b.up_m=above;
    a.speed_mps=b.speed_mps=170.;
    m.participants={a,b};
    auto& start=m.airborne.emplace();start.height=2500.;start.speed=170.;
    World w(root+"/data/fdm",ground,m);
    InputFrame in;in.source=InputSource::keyboard;in.touch.throttle=w.at(0).initial.starting_power;
    in.touch.roll=0.;in.touch.pitch=0.;
    Met out;
    const double height=w.at(0).flight.altitude_m;
    for(int i=0;i<int(seconds*hz);++i){
        w.issue(0,in);w.step();
        const auto& f=w.at(0).flight;
        out.roll=std::max(out.roll,std::abs(f.roll_deg));out.rate=std::max(out.rate,std::abs(f.p_rad_s)*57.2958);
        out.nz_high=std::max(out.nz_high,f.nz);out.nz_low=std::min(out.nz_low,f.nz);
        out.across=std::max(out.across,std::abs(w.at(0).wake_air.gradient.lateral.y)*w.at(0).spec.span_m);
        out.up=std::min(out.up,w.at(0).wake_air.carried.y);
        if(!w.at(0).alive()){out.alive=false;break;}
    }
    out.sink=height-w.at(0).flight.altitude_m;out.at=w.at(0).geo();
    return out;
}
void report(const char* name,const Met& m){
    std::printf("  %-26s roll %5.1f deg, %6.1f deg/s  load %.2f..%.2f  lost %6.1f m  wash %5.2f m/s, across the span %5.2f m/s\n",
        name,m.roll,m.rate,m.nz_low,m.nz_high,m.sink,m.up,m.across);
}
void flights(const std::string& root){
    Terrain ground(root+"/data/terrain/strait.acd");
    // Alone in the air nothing changes: an aircraft never meets the field of
    // its own wing. The other one is twelve kilometres away.
    const auto alone=meet(root,ground,"F-20","B-52H",true,540,0.,12000.,0.,6.);
    const auto still=meet(root,ground,"F-20","B-52H",false,540,0.,12000.,0.,6.);
    report("alone",alone);
    require(Vec::between(alone.at,still.at).length()==0. && alone.up==0.,"single aircraft left alone");
    // Behind, in the middle: pushed down. Under one vortex: rolled.
    const auto rest=meet(root,ground,"F-20","B-52H",false,540,1200.,0.,8.,22.);
    const auto middle=meet(root,ground,"F-20","B-52H",true,540,1200.,0.,8.,22.);
    const auto vortex=meet(root,ground,"F-20","B-52H",true,540,1200.,22.,8.,22.);
    report("behind, without wakes",rest);report("behind, in the middle",middle);report("behind, under one vortex",vortex);
    // The load drops on entry. Afterwards the trim holds one g again, so the
    // height says little about the strength of the wash.
    require(rest.up==0. && middle.up<-1. && middle.nz_low<rest.nz_low-.08 && middle.sink>rest.sink,"wash behind a heavy aircraft");
    require(vortex.rate>3.*std::max(1.,rest.rate) && vortex.roll>rest.roll+10.,"roll in one vortex");
    // A light aircraft leaves little behind for a heavy one.
    const auto heavy=meet(root,ground,"B-52H","F-20",true,540,1200.,0.,2.,22.);
    report("heavy behind light",heavy);
    require(heavy.roll<3. && heavy.up>.4*middle.up,"heavy behind light");
    // The same meeting at other rates of the simulation.
    for(int hz:{120,720}){
        const auto other=meet(root,ground,"F-20","B-52H",true,hz,1200.,0.,8.,22.);
        report(hz==120?"middle at 120 Hz":"middle at 720 Hz",other);
        require(std::abs(other.up-middle.up)<.15*std::abs(middle.up) && std::abs(other.sink-middle.sink)<.2*std::abs(middle.sink)+3.,
            "wash at "+std::to_string(hz)+" Hz");
    }
}
// Two aircraft meet head on, the heavy one a little higher. The light one
// then flies down the trail that the other has just left.
void opposing(const std::string& root){
    Terrain ground(root+"/data/terrain/strait.acd");
    const auto pass=[&](bool wakes){
        Mission m;m.scenario=Scenario::duel;m.weather=Weather::clear;m.physics_hz=540;m.assist=true;m.assist_level=4;
        m.wing_wakes=wakes;
        Participant a;a.aircraft="F-20";a.control=Control::pilot;a.fuel=.5;
        Participant b;b.aircraft="B-52H";b.fuel=.5;b.team=1;b.up_m=-170.+16.;b.right_m=0.;b.trail_m=0.;
        a.speed_mps=b.speed_mps=170.;
        m.participants={a,b};
        auto& start=m.airborne.emplace();start.height=2500.;start.speed=170.;start.separation=1700.;start.offset=0.;
        World w(root+"/data/fdm",ground,m);
        // Both keep straight on. Left to itself the heavy one would bank to
        // turn away, and lower an engine into the path of the other.
        w.at(1).control=Control::pilot;
        w.at(1).input.touch.throttle=w.at(1).initial.starting_power;
        Met before,after;
        double closest=1.e9;bool passed=false;
        for(int i=0;i<14*540;++i){
            InputFrame in;in.source=InputSource::keyboard;in.touch.throttle=w.at(0).initial.starting_power;in.touch.roll=in.touch.pitch=0.;
            w.issue(0,in);w.step();
            const double apart=Vec::between(w.at(0).geo(),w.at(1).geo()).length();
            if(apart<closest)closest=apart;
            passed=passed || apart>closest+20.;
            // Side by side the field of the wing itself is already there. The
            // air ahead of it is what the last 40 m before the meeting bound.
            if(!passed && apart<40.)continue;
            const auto& f=w.at(0).flight;
            auto& out=passed?after:before;
            out.nz_low=std::min(out.nz_low,f.nz);out.nz_high=std::max(out.nz_high,f.nz);
            out.up=std::min(out.up,w.at(0).wake_air.carried.y);out.alive=w.at(0).alive();
            out.across=std::max(out.across,std::abs(w.at(0).wake_air.gradient.lateral.y)*w.at(0).spec.span_m);
            out.roll=std::max(out.roll,std::abs(f.roll_deg));out.rate=std::max(out.rate,std::abs(f.p_rad_s)*57.2958);
        }
        std::printf("  meeting, closest %.0f m\n",closest);
        report(wakes?"before the meeting":"before, without wakes",before);report(wakes?"after the meeting":"after, without wakes",after);
        return std::pair{before,after};
    };
    const auto with=pass(true),without=pass(false);
    require(with.first.up>-.6,"air ahead of a wing at rest");
    require(with.second.up<-1. && with.second.nz_low<without.second.nz_low-.08 && without.second.up==0.,"trail after a meeting");
}
// The trail weakens with the distance from the wing that made it.
void distance(){
    double before=1.e9,first=0.,last=0.;
    Line b(56.4,150000.*gravity,170.);b.wing.density=1.;b.fly(190.,1./60.,eddy_dissipation(Weather::scattered));
    for(double d:{1000.,2000.,4000.,8000.,16000.,30000.}){
        double wash=0.;
        for(double up=-5.;up<=250.;up+=1.5)wash=std::min(wash,b.behind(d,11.,0.,up).carried.y);
        std::printf("  wash %.2f m/s at %.0f m\n",wash,d);
        require(-wash<=before*1.02,"wash grows with the distance at "+std::to_string(int(d))+" m");
        before=-wash;if(first==0.)first=-wash;last=-wash;
    }
    const double fresh=2.*b.circulation()/(pi*pi/4.*56.4);
    require(first>.9*fresh && last<.35*fresh,"decay with the distance");
}
// What the field costs: computing time for a second of flight. An airframe in
// moving air also costs more than one at rest, whatever moves the air.
void cost(const std::string& root){
    Line trail(56.4,150000.*gravity,170.);trail.fly(120.,1./60.);
    auto from=std::chrono::steady_clock::now();
    const auto spent=[&]{return std::chrono::duration<double>(std::chrono::steady_clock::now()-from).count()*1000.;};
    double sum=0.;
    for(int i=0;i<5400;++i)sum+=trail.behind(200.+.2*i,11.,i%40).carried.y;
    std::printf("  the field of one trail on one aircraft  %.2f ms, mean wash %.2f m/s\n",spent()*.1,sum/5400.);
    Terrain ground(root+"/data/terrain/strait.acd");
    struct Case {int aircraft;bool wakes;Weather weather;const char* name;};
    for(const auto& c:{Case{2,false,Weather::clear,"calm"},Case{2,true,Weather::clear,"calm, wakes"},Case{2,false,Weather::squall,"gusts"},
                       Case{8,false,Weather::clear,"calm"},Case{8,true,Weather::clear,"calm, wakes"}}){
        Mission m;m.scenario=Scenario::formation;m.weather=c.weather;m.wing_wakes=c.wakes;
        for(int i=0;i<c.aircraft;++i){
            Participant p;p.aircraft=i%2?"B-52H":"F-20";p.control=i?Control::computer:Control::pilot;p.speed_mps=170.;
            p.trail_m=-600.*i;p.right_m=i%2?30.:0.;p.up_m=12.*i;m.participants.push_back(p);
        }
        auto& start=m.airborne.emplace();start.height=2500.;start.speed=170.;
        World w(root+"/data/fdm",ground,m);
        InputFrame in;in.source=InputSource::keyboard;in.touch.throttle=w.at(0).initial.starting_power;
        for(int i=0;i<12*540;++i){w.issue(0,in);w.step();}
        from=std::chrono::steady_clock::now();
        for(int i=0;i<5*540;++i){w.issue(0,in);w.step();}
        std::printf("  %d aircraft, %-12s %.0f ms\n",c.aircraft,c.name,spent()*.2);
    }
}
// Passing under a wake at a right angle: up at the edges, down in the middle.
void crossing(){
    Line b(40.,1.2e6,140.);b.fly(40.,1./60.);
    std::vector<WingWake::Piece> pieces;
    double high=0.,low=0.;
    for(double x=-120.;x<=120.;x+=1.){
        pieces.clear();
        const Vec at{x,-2000./140.*b.circulation()/(2.*pi*pi/4.*40.),b.wing.at.z+2000.};
        b.wake.near(b.now,at,0.,pieces);
        const double up=wake_across(pieces,at,Frame{90.,0.,0.},8.,14.).carried.y;
        high=std::max(high,up);low=std::min(low,up);
    }
    std::printf("  crossing at a right angle %.1f to %.1f m/s\n",low,high);
    require(high>1.5 && low<-2.5,"gusts of a crossing");
}
} // namespace
int main(int argc,char** argv){
    if(argc<3){std::cerr<<"wing_wake ROOT check | curve | cost\n";return 2;}
    const std::string root=argv[1],mode=argv[2];
    try{
        if(mode=="cost"){cost(root);return 0;}
        if(mode=="curve"){
            curve("B-52H",56.4,150000.,170.,1.);
            curve("B737-800",34.3,60000.,140.,1.1);
            curve("F-15C",13.05,18000.,200.,1.);
            return 0;
        }
        theory();distance();crossing();flights(root);opposing(root);
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
    std::cout<<(failed?"wing wake checks failed\n":"wing wake checks passed\n");
    return failed?1:0;
}
