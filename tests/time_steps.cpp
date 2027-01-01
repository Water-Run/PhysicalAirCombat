// SPDX-License-Identifier: GPL-3.0-or-later
// The same flight on several outer clocks. Initial state, input times and seed
// are equal, so whatever differs was made by the length of the step.
//   time_steps ROOT CASE HZ[,HZ...]   one CSV row per sample
//   time_steps ROOT list              names of the cases
//   time_steps ROOT CASE HZ FROM:TO   also every outer step between two times
//   time_steps ROOT check             pass or fail, for the automatic tests
// STEP_SHIFT_MM moves the second aircraft, or the height of a drop, so that a
// spread from the start can be told from a spread made by the step.
// Inputs and samples fall on multiples of 1/60 s, a whole number of steps at
// every rate offered by the game (120, 240, 360, 480, 540 and 720 Hz). A rate
// above that is a whole fraction of it with every interval divided again.
#include <aircombat/flight.hpp>
#include <aircombat/scenery.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <functional>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

using namespace aircombat;
namespace {
constexpr int grid=60; // samples and inputs per second
double shift_m=0.;

struct Case {
    std::string name;
    double seconds=0.;
    int every=15;      // grid steps between two printed samples
    std::function<Mission()> plan;
    std::function<void(World&)> prepare=[](World&){};
    std::function<void(World&,int)> input=[](World&,int){}; // called at each grid time
};

Mission calm(const char* id){
    Mission m;
    m.aircraft=id;m.weather=Weather::clear;m.seed=20;m.fuel=.75;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    return m;
}
Mission airborne(const char* id,double height,double speed,double pitch,double sink=0.,double bank=0.){
    auto m=calm(id);
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;
    t.height=height;t.speed=speed;t.sink=sink;t.bank=bank;t.pitch=pitch;
    return m;
}
Mission crossing(const char* id,const char* peer,double height,double own,double other,double offset,double lead){
    auto m=airborne(id,height,own,1.);
    m.test.crossing=true;m.test.offset=offset+shift_m;
    m.test.peer=TestConditions::Peer{peer,other,0.,90.,0.,1.,lead};
    return m;
}
// Lowest skin, or the free wheels, .2 m over the surface.
double resting(const char* id,double pitch,double bank,bool gear){
    const auto& type=airframe(id);
    const Frame pose(0.,pitch,bank);
    FlightState frame;
    if(gear)frame.leg_fraction.fill(1.);
    const Structure whole(type);
    double low=0.;
    for(const auto& cell:collision_skin(whole,frame,gear?1.:0.))if(!gear_part_id(cell.bounds.part) && cell.rotor<0)
        for(const auto& p:cell.point)low=std::max(low,-pose.world(p).y);
    if(gear)for(int i:{0,1,2}){
        const double side=i?(i==1?-1.:1.)*type.main_y_m:0.;
        low=std::max(low,-pose.world({side,-type.gear_height_m,i?type.main_x_m:type.nose_x_m}).y);
    }
    return low+.2;
}
Mission arrival(const char* id,double speed,double sink,double pitch,double bank,bool gear,bool sea=false){
    auto m=airborne(id,resting(id,pitch,bank,gear),std::hypot(speed,sink),pitch,sink,bank);
    m.test.gear=gear;m.test.sea=sea;m.test.flaps=.5;m.test.power=0.;m.fuel=.3;
    return m;
}
void fly(World& w){for(auto& a:w.slots)a->control=Control::pilot;}

std::vector<Case> cases(){
    std::vector<Case> all;
    const auto add=[&](Case c){all.push_back(std::move(c));};
    add({"cruise",4.,30,[]{return airborne("F-15C",3000.,230.,1.);},fly});
    add({"cruise737",4.,30,[]{return airborne("B737-800",3000.,180.,2.);},fly});
    // Stick back, then sideways, then free. Steps of the demand at fixed times.
    const auto stick=[](World& w,int k){
        auto& t=w.at(0).input.touch;
        t.throttle=.7;
        t.pitch=k>=30 && k<90?.5:0.;
        t.roll=k>=90 && k<150?.6:0.;
    };
    add({"stick",4.,15,[]{return airborne("F-15C",3000.,230.,1.);},fly,stick});
    add({"stick_level5",4.,15,[]{auto m=airborne("F-15C",3000.,230.,1.);m.assist=true;m.assist_level=5;return m;},fly,stick});
    add({"stick737",4.,15,[]{return airborne("B737-800",3000.,180.,2.);},fly,stick});
    add({"land737",3.,6,[]{return arrival("B737-800",70.,3.05,4.,0.,true);},fly});
    add({"hard737",3.,6,[]{return arrival("B737-800",70.,5.,4.,0.,true);},fly});
    add({"hard340",3.,6,[]{return arrival("A340-313",75.,7.,4.,0.,true);},fly});
    add({"roll15",4.,15,[]{auto m=calm("F-15C");m.scenario=Scenario::runway;return m;},fly,[](World& w,int k){
        w.at(0).commands.parking=false;
        w.at(0).input.touch.throttle=k<120?.9:0.;
        w.at(0).input.brakes=k<120?0.:1.;
    }});
    add({"belly737",3.,6,[]{return arrival("B737-800",70.,2.,6.,0.,false);},fly}); // the pods stay on
    add({"pods737",3.,6,[]{return arrival("B737-800",70.,3.,6.,0.,false);},fly});  // they come off
    add({"ditch737",3.,6,[]{return arrival("B737-800",66.,3.,8.,0.,false,true);},fly});
    add({"flat12",1.5,3,[]{return calm("J-12");},[](World& w){
        auto& p=w.at(0);auto& f=p.flight;
        const auto level=runways().front().point(1200.,0.);
        f.latitude_deg=level.lat;f.longitude_deg=level.lon;f.ground_m=w.ground.elevation(level.lat,level.lon);
        f.north_mps=f.east_mps=0.;f.climb_mps=-20.;
        f.pitch_deg=f.roll_deg=0.;f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;f.wow=false;
        f.agl_m=resting("J-12",0.,0.,false)+shift_m;f.altitude_m=f.ground_m+f.agl_m;
        p.enter_wreck(End::wreck);
    }});
    add({"wreckfall",3.,15,[]{return airborne("F-15C",900.,180.,5.);},[](World& w){
        fly(w);
        auto& f=w.at(0).flight;
        f.p_rad_s=1.5;f.q_rad_s=.3;f.r_rad_s=.2;
        w.at(0).enter_wreck(End::wreck);
    }});
    for(double lag:{1./1080.,1./1440.,1./720.})for(double gap:{7.,7.3,8.}){
        char name[40];std::snprintf(name,sizeof name,"skim_%d_%g",int(std::lround(1./lag)),gap);
        add({name,1.5,3,[=]{return crossing("F-15C","J-12",1250.,230.,276.,gap,1.+lag);}});
    }
    // The same meeting from just before the first touch. The flight up to
    // there is too short to add an error of its own.
    for(double gap:{7.,7.3,8.}){
        char name[40];std::snprintf(name,sizeof name,"graze_%g",gap);
        add({name,.4,3,[=]{return crossing("F-15C","J-12",1250.,230.,276.,gap,.05+1./1440.);}});
    }
    // Wing tip along wing tip, pressed 2 mm into each other. One slides past.
    for(double slip:{8.,30.}){
        char name[40];std::snprintf(name,sizeof name,"rub_%g",slip);
        add({name,.2,3,[]{auto m=calm("J-7G");m.wing_wakes=false;m.loadout=3;return m;},[=](World& w){
            auto m=calm("J-7G");m.wing_wakes=false;m.loadout=3;m.physics_hz=w.hz;
            const Geo origin{26.,119.,3500.};
            w.slots.clear();
            double span=0.;
            for(int i=0;i<2;++i){
                const auto at=i?Vec{span-.002,0.,-.112}.added_to(origin):origin;
                Start start;
                start.aircraft=m.aircraft;start.latitude_deg=at.lat;start.longitude_deg=at.lon;start.altitude_m=at.alt;
                start.ground_m=w.ground.surface(at.lat,at.lon);start.tas_mps=155.+(i?0.:slip);
                w.slots.push_back(std::make_unique<AircraftSlot>(i,0,Control::pilot,"data/fdm",start,m));
                const auto& own=w.at(0);
                if(!i)for(const auto& cell:collision_skin(own.structure,own.flight,0.))
                    for(const auto v:cell.point)span=std::max(span,2.*std::abs(v.x));
            }
        }});
    }
    add({"low737",1.5,3,[]{return crossing("B737-800","F-15C",70.,130.,400.,-5.,.4);}});
    add({"four",3.,15,[]{
        auto m=calm("F-15C");m.scenario=Scenario::formation;
        for(int i=0;i<4;++i){
            auto& member=m.participants.emplace_back();
            member.aircraft=m.aircraft;member.control=i?Control::computer:Control::pilot;
        }
        return m;
    }});
    return all;
}

// Energy and momentum of the aircraft and of everything that came off it.
struct Sum {double kg=0.,kinetic=0.,potential=0.;Vec momentum{};double largest=0.;int pieces=0;};
Sum tally(const World& w,double floor){
    Sum s;
    const auto add=[&](double kg,Vec v,double spin,double height){
        s.kg+=kg;s.kinetic+=.5*kg*v.squared()+spin;s.potential+=kg*gravity*(height-floor);s.momentum+=v*kg;
    };
    for(const auto& p:w.slots)if(p->end!=End::shattered){
        const auto q=Motion::flight(p->flight);
        add(q.mass,q.velocity,q.kinetic_energy()-.5*q.mass*q.velocity.squared(),
            p->flight.altitude_m+q.basis.world(q.mass_center).y);
    }
    for(const auto& d:w.debris){
        const Vec j=d.inertia(),o=d.spin;
        add(d.mass,d.vel,.5*(j.x*o.x*o.x+j.y*o.y*o.y+j.z*o.z*o.z),d.pos.alt);
        s.largest=std::max(s.largest,d.mass);++s.pieces;
    }
    for(const auto& set:w.wreckage)for(const auto& p:set.shards)
        add(p.mass,p.velocity,.5*p.inertia()*p.omega.squared(),set.origin.alt+p.center.y);
    return s;
}

using Result=std::map<std::string,std::vector<double>>; // every sample of each quantity
Result run(Terrain& ground,const Case& c,int fine,double from,double to,bool quiet=false){
    Result result;
    auto m=c.plan();
    const int parts=(fine+max_physics_hz-1)/max_physics_hz,hz=fine/parts;
    if(hz*parts!=fine)throw std::invalid_argument("No whole division of a game rate");
    m.physics_hz=hz;
    World w("data/fdm",ground,m);
    w.divisions=parts;
    c.prepare(w);
    const int per=hz/grid;
    if(per*grid!=hz || w.hz!=hz)throw std::invalid_argument("Rate does not divide into 1/60 s");
    const auto start=w.at(0).geo();
    const double floor=w.at(0).flight.ground_m;
    double touch=-1.,skin=-1.,parted=-1.,peak_leg=0.,stroke=0.,peak_nz=-99.,low_nz=99.,work=0.,peak_bend=0.;
    int first=-1;
    double strut_heat=0.,pushed=0.,legs_ns=0.;
    const double climb=w.at(0).flight.climb_mps*w.at(0).flight.mass_kg;
    const auto print=[&](double t,const char* key,double value){
        result[key].push_back(value);
        if(!quiet)std::printf("%s,%d,%.6f,%s,%.12g\n",c.name.c_str(),fine,t,key,value);
    };
    const auto sample=[&](double t){
        for(const auto& p:w.slots){
            const auto& f=p->flight;
            const std::string at=w.slots.size()>1?std::to_string(p->id)+".":"";
            const auto put=[&](const char* key,double value){print(t,(at+key).c_str(),value);};
            put("end",int(p->end));
            if(p->end==End::shattered)continue;
            const Vec moved=Vec::between(start,p->geo());
            put("x",moved.x);put("y",moved.y);put("z",moved.z);
            put("vx",f.east_mps);put("vy",f.climb_mps);put("vz",-f.north_mps);
            put("pitch",f.pitch_deg);put("roll",f.roll_deg);put("heading",f.heading_deg);
            put("p",f.p_rad_s);put("q",f.q_rad_s);put("r",f.r_rad_s);
            put("nz",f.nz);put("alpha",f.alpha_deg);
            put("mass",f.mass_kg);put("fuel",f.fuel_kg);
            put("n1",f.engines[0].n1);put("thrust",f.engines[0].thrust_n);
            put("tip",p->elastic.state().wing[0].bend_m);put("root",p->elastic.state().wing[0].root_moment_nm);
            double load=0.;
            for(const auto& wheel:f.wheels)load+=wheel.load_n;
            put("legs",load);
            put("aileron",p->structure.wing_state(0).aileron.angle);
            put("elevator",p->structure.wing_state(0).elevator.angle);
            put("hydraulic",p->systems.state().hydraulic[0]);
            double warm=0.,worn=0.;
            for(int i=0;i<part_count;++i){warm+=p->structure.part(i).rub_heat_j;worn+=p->structure.part(i).rub_work_j;}
            put("rub_heat",warm);put("rub_work",worn);
            put("broken",p->structure.broken_links());put("intact",p->structure.integrity());
        }
        const auto sum=tally(w,floor);
        print(t,"all.kg",sum.kg);print(t,"all.kinetic",sum.kinetic);print(t,"all.potential",sum.potential);
        print(t,"all.px",sum.momentum.x);print(t,"all.py",sum.momentum.y);print(t,"all.pz",sum.momentum.z);
        print(t,"all.pieces",sum.pieces);print(t,"all.largest",sum.largest);print(t,"all.contact_work",work);
    };
    for(int k=0;k<int(std::lround(c.seconds*grid));++k){
        c.input(w,k);
        for(int i=0;i<per;++i){
            const int before=w.event_sequence;
            w.step();
            const auto& a=w.at(0);
            work+=a.contact_energy;
            if(a.end!=End::shattered){peak_nz=std::max(peak_nz,a.nz_high);low_nz=std::min(low_nz,a.nz_low);}
            for(int side:{0,1})peak_bend=std::max(peak_bend,std::abs(a.elastic.state().wing[side].root_moment_nm));
            double total=0.;
            for(const auto& wheel:a.flight.wheels){total+=wheel.load_n;stroke=std::max(stroke,wheel.compression_m);}
            peak_leg=std::max(peak_leg,total);
            // Books as an observer on the outer clock keeps them.
            for(const auto& wheel:a.flight.wheels)strut_heat+=wheel.dissipation_w/hz;
            const auto& now_f=a.flight;
            const Frame pose(now_f.heading_deg,now_f.pitch_deg,now_f.roll_deg);
            double push=pose.world(now_f.aero_force).y-now_f.mass_kg*gravity;
            for(int e=0;e<a.spec.engine_count;++e)push+=pose.world({0.,0.,-now_f.engines[e].thrust_n}).y;
            pushed+=push/hz;legs_ns+=total/hz;
            for(auto e=w.history.rbegin();e!=w.history.rend() && e->sequence>before;++e){
                if(e->actor)continue;
                const double stamp=(e->tick+e->fraction)/hz;
                if(e->name=="touchdown" && (touch<0. || stamp<touch))touch=stamp;
                if((e->name=="collision" || e->name=="impact" || e->name=="scrape" || e->name=="water") && (skin<0. || stamp<skin))skin=stamp;
                if(e->name=="separation" && (parted<0. || stamp<parted)){parted=stamp;first=e->part;}
            }
            const double now=(k*per+i+1)/double(hz);
            if(now>=from-1.e-9 && now<=to+1.e-9 && ((k+1)%c.every || i+1<per))sample(now);
        }
        if((k+1)%c.every)continue;
        const double t=double(k+1)/grid;
        sample(t);
    }
    print(c.seconds,"first.touch",touch);print(c.seconds,"first.skin",skin);
    print(c.seconds,"first.parted",parted);print(c.seconds,"first.part",first);
    const double gained=w.at(0).flight.climb_mps*w.at(0).flight.mass_kg-climb;
    print(c.seconds,"book.strut_heat",strut_heat);print(c.seconds,"book.legs_ns",legs_ns);
    print(c.seconds,"book.vertical",(gained-pushed-legs_ns)/std::max(1.,legs_ns));
    print(c.seconds,"peak.legs",peak_leg);print(c.seconds,"peak.stroke",stroke);
    print(c.seconds,"peak.nz",peak_nz);print(c.seconds,"low.nz",low_nz);print(c.seconds,"peak.root",peak_bend);
    print(c.seconds,"peak.crew",w.at(0).structure.pilot().peak_positive);
    return result;
}

// The rate must not decide what happens. In smooth flight the error of a step
// is of first order, so rate times error stays under one bound. A hull that
// breaks up is compared with the spread from starts within 2 mm of each other.
void compare(Terrain& ground,const std::vector<Case>& all){
    const auto pick=[&](std::string_view name)->const Case&{
        return *std::find_if(all.begin(),all.end(),[&](const Case& c){return c.name==name;});
    };
    const auto check=[](bool pass,const std::string& note){if(!pass)throw std::runtime_error(note);};
    struct Bound {const char* key;double scale;};
    const auto smooth=[&](const char* name,std::initializer_list<Bound> bounds){
        const auto reference=run(ground,pick(name),2880,1.,0.,true);
        for(int hz:{120,240,360,480,540,720}){
            const auto now=run(ground,pick(name),hz,1.,0.,true);
            for(const auto& b:bounds){
                // The largest over the run. At a single moment the error can
                // just be changing its sign.
                const auto& seen=now.at(b.key);const auto& truth=reference.at(b.key);
                check(seen.size()==truth.size(),std::string(name)+" "+b.key+" was not sampled alike");
                double error=0.;
                for(size_t i=0;i<seen.size();++i)error=std::max(error,std::abs(seen[i]-truth[i])*hz);
                std::printf("%s %s %d Hz: error times rate %.4g of %.4g\n",name,b.key,hz,error,b.scale);
                check(error<b.scale,std::string(name)+" "+b.key+" depends on the rate at "+std::to_string(hz)+" Hz");
            }
        }
    };
    // A lag behind an even movement is exact, in one step or in many.
    double fine=.2;
    for(int i=0;i<64;++i)fine=follow(fine,i/64.,(i+1)/64.,.05/64.,.09);
    check(std::abs(fine-follow(.2,0.,1.,.05,.09))<1.e-12,"a lag depends on the step");
    // Level flight settles. A lattice on a clock of its own kept it swinging
    // by 0.012 g at 240 Hz, and was off by as much at 360 Hz in the airliner.
    // A load factor one step old put the height times the rate off by 13. An
    // attitude to first order put it off by 21 in the airliner and by 32 when
    // the airliner follows the stick.
    smooth("cruise",{{"nz",.15},{"low.nz",.005},{"y",7.}});
    // With pressures of a wing shape one step old the airliner was off by 15.
    smooth("cruise737",{{"nz",.35},{"low.nz",.35},{"tip",.55},{"y",9.}});
    // With pressures of a rotation one step old both rolled early, by 88 and
    // 23 degrees times the rate.
    // Links and actuators that took the last command for the whole step
    // answered early, and the pitch and height were off by 20 and 45.
    smooth("stick",{{"roll",20.},{"pitch",8.},{"y",12.}});
    smooth("stick737",{{"nz",.8},{"y",18.},{"roll",12.}});
    // A hard landing. The struts carried a first-order error of their own.
    // A start without the strip loads left out the lift of the flaps for one
    // step, and the time of the first touch times the rate was off by .024.
    smooth("hard737",{{"first.touch",.003},{"peak.nz",2.},{"peak.legs",1.e6}});
    // A wing root with a bite out of it holds 1 g at half its strength or
    // more. Anything that kept the lattice awake, such as a tail on the
    // runway, held it at 3840 Hz for as long as that lasted. The load at rest
    // is no blow, and the root still parts at the same pull.
    {
        Mission m;m.aircraft="B737-800";m.physics_hz=480;m.weather=Weather::clear;m.assist=false;
        World w("data/fdm",ground,m);
        for(int k=0;k<w.hz/2;++k)w.step();
        const auto& a=w.at(0);
        FlightState f=a.flight;f.angular_accel={};f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;
        double parted[2]{},fine[2]{};
        for(int touched:{0,1}){
            Structure s=a.structure;
            const auto& root=s.part(RootL);
            s.hit(RootL,{root.center+root.half*.45,{.41,-.74,.38},.9,false,.71*root.half.length()});
            for(int k=0;k<7*w.hz && !s.part(RootL).detached;++k){
                const double t=double(k)/w.hz,g=1.+std::max(0.,t-3.)*1.5;
                FlightState now=f;now.nz=g;now.acceleration={0.,g*gravity,0.};
                auto bend=a.elastic.state();
                for(auto& x:bend.wing){x.root_moment_nm*=g;x.load_n*=g;}
                if(touched && k%(w.hz/10)==0)s.strike(Tail,s.part(Tail).center,{0.,1.,0.},1.);
                s.update(now,a.systems.state(),bend);
                parted[touched]=t;
                if(t>1. && t<3. && s.lattice_hz()>500.)fine[touched]+=1./w.hz;
            }
            check(s.part(RootL).detached,"a bitten wing root outlasted 7 g");
        }
        std::printf("bitten root parts at %.4f s, touched %.4f s, solved finely for %.3f s, touched %.3f s\n",parted[0],parted[1],fine[0],fine[1]);
        check(fine[0]+fine[1]<.02,"a load at rest was solved as a blow");
        check(std::abs(parted[1]-parted[0])<.05,"a touch on the tail moved the failure of the wing root");
    }
    // Wheels up on the runway, resting on the engine pods. All these rates but
    // 480 Hz divide the contact clock of 2160 Hz and must reach it. 480 Hz runs
    // it at 2400. Looking only one step ahead, 240 Hz and above met the ground
    // in a full step and the peak was off by 0.025 to 0.13 g.
    // Once a hull had lost one cell, a quarter of its depth had to stop the
    // rest. Folds that deep already went from 5 kPa to the yield stress of the
    // alloy, 88 to 117 g within one interval of the contact clock.
    const auto belly=run(ground,pick("belly737"),120,1.,0.,true);
    for(int hz:{240,360,480,540,720}){
        const auto now=run(ground,pick("belly737"),hz,1.,0.,true);
        const auto off=[&](const char* key){return std::abs(now.at(key).back()-belly.at(key).back());};
        std::printf("belly737 %d Hz: peak %.5f g, %g ties, %.1f kg, at 120 Hz %.5f, %g, %.1f\n",hz,now.at("peak.nz").back(),
                    now.at("broken").back(),now.at("mass").back(),belly.at("peak.nz").back(),
                    belly.at("broken").back(),belly.at("mass").back());
        check(off("peak.nz")<(hz==480?.05:.005) && off("broken")<=3. && off("mass")<20.,
              "the rate decided how a belly landing is resolved at "+std::to_string(hz)+" Hz");
    }
    // Sinking at 3 m/s both pods use up their pylons 0.2 s after they touch. At
    // every rate from 120 to 5760 Hz that is between 0.456 and 0.467 s. The
    // hull then slides on, and how many of its 100 kg pieces it grinds off is
    // open: 40.0 to 40.3 t remain.
    const auto parting=[&](int hz){
        const auto r=run(ground,pick("pods737"),hz,0.,.6,true); // every step up to 0.6 s
        const auto& kg=r.at("mass");
        std::size_t k=0;
        while(k<kg.size() && kg[k]>kg.front()-6500.)++k;
        check(k<.6*hz,"a pod outlasted its pylon at "+std::to_string(hz)+" Hz");
        const std::pair out{double(k+1)/hz,kg.back()};
        std::printf("pods737 %d Hz: both off at %.4f s, %.0f kg left\n",hz,out.first,out.second);
        return out;
    };
    const auto pods=parting(120);
    for(int hz:{240,360,480,540,720}){
        const auto now=parting(hz);
        check(std::abs(now.first-pods.first)<.01 && std::abs(now.second-pods.second)<.01*pods.second,
              "the rate decided when the pods part at "+std::to_string(hz)+" Hz");
    }
    // A wreck arrives flat on hard ground at 20 m/s. Which section gives way
    // first is open: starts within 2 mm of one another end with 479 to 1193
    // broken ties and 627 to 714 kJ, at any one rate. Rates with the same
    // contact clock still give the same crash, and the mean over five starts
    // does not depend on that clock.
    const auto crash=[&](int hz,double mm){
        shift_m=mm*.001;
        const auto r=run(ground,pick("flat12"),hz,1.,0.,true);
        shift_m=0.;
        return std::pair{r.at("all.contact_work").back(),r.at("broken").back()};
    };
    const auto flat=crash(120,0.);
    for(int hz:{240,360,540,720}){
        const auto now=crash(hz,0.);
        std::printf("flat12 %d Hz: %.1f kJ and %g ties, at 120 Hz %.1f and %g\n",hz,now.first/1e3,now.second,flat.first/1e3,flat.second);
        check(std::abs(now.first/flat.first-1.)<.001 && now.second==flat.second,"the rate decided the work of a crash at "+std::to_string(hz)+" Hz");
    }
    const auto mean=[&](int hz){
        double sum=0.;
        for(double mm:{0.,.5,1.,1.5,2.})sum+=crash(hz,mm).first/5.;
        return sum;
    };
    const double finer=mean(1440);
    for(int hz:{120,480}){
        const double ratio=mean(hz)/finer;
        std::printf("flat12 %d Hz: mean of five starts %.3f of %.0f kJ at 1440 Hz\n",hz,ratio,finer/1e3);
        check(std::abs(ratio-1.)<.06,"the rate decided the mean work of a crash at "+std::to_string(hz)+" Hz");
    }
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        const auto all=cases();
        const std::string_view pick=argc>2?argv[2]:"list";
        if(pick=="list"){for(const auto& c:all)std::cout<<c.name<<'\n';return 0;}
        double from=1.,to=0.;
        if(argc>4 && std::sscanf(argv[4],"%lf:%lf",&from,&to)!=2)throw std::invalid_argument("FROM:TO in seconds");
        if(const char* mm=std::getenv("STEP_SHIFT_MM"))shift_m=std::atof(mm)*.001;
        Terrain ground("data/terrain/strait.acd");
        if(pick=="check"){compare(ground,all);return 0;}
        std::printf("case,hz,t,key,value\n");
        bool found=false;
        for(const auto& c:all){
            if(pick!="all" && !(pick.back()=='*'?c.name.starts_with(pick.substr(0,pick.size()-1)):c.name==pick))continue;
            found=true;
            std::stringstream list(argc>3?argv[3]:"120,240,360,480,540,720");
            for(std::string hz;std::getline(list,hz,',');)run(ground,c,std::stoi(hz),from,to);
        }
        if(!found)throw std::invalid_argument("No such case");
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
