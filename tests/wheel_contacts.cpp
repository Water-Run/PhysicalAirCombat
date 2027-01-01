// SPDX-License-Identifier: GPL-3.0-or-later
// Tails, wheel loads and the continuity of rolling support under a scrape.
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <numbers>
#include <string_view>

using namespace aircombat;
namespace {
void check(bool ok,const char* note){if(!ok)throw std::runtime_error(note);}
Mission approach(std::string_view type,int hz){
    Mission m;
    m.aircraft=type;m.weather=Weather::clear;m.fuel=.75;m.loadout=3;m.physics_hz=hz;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    auto& t=m.test;
    t.kind=TestConditions::Kind::flight;t.gear=true;t.flaps=.5;
    t.speed=68.;t.height=2.5;t.pitch=14.;t.sink=1.;
    const auto fields=runways();
    const auto chosen=std::find_if(fields.begin(),fields.end(),[](const auto& r){
        return r.airport=="ZSAM" && r.number=="05";
    });
    check(chosen!=fields.end(),"missing ZSAM 05");
    m.runway=int(chosen-fields.begin());
    return m;
}
struct Run {
    double touchdown=-1.,skin=-1.,fracture=-1.,peak=0.,stroke=0.,work=0.,normal=0.,slide=0.;
    double arrival=0.; // sink rate of the aircraft in the step before the first tyre load, m/s
    double mass=0.,loss=0.,ratio=0.,retained=1.,heat=0.;
    int part=-1,broken=0,hits=0;
    bool rolling=false;
    End end=End::flying;
};
Run execute(Terrain& terrain,const Mission& m,double seconds){
    World w("data/fdm",terrain,m);
    const auto& a=w.at(0);
    const auto& f=a.flight;
    Run r;
    const auto start=a.velocity();
    const double energy=Motion::flight(f).kinetic_energy();
    r.mass=f.mass_kg-f.fuel_kg;
    const int steps=std::lround(seconds*w.hz);
    for(int k=0;k<steps;++k){
        const auto life=a.life;
        const bool live=a.alive();
        const double sinking=-a.velocity().y;
        w.step();
        if(live && a.alive())check(std::abs(a.life-life-w.step_dt)<1.e-10,"extra motion step");
        check(std::abs(fixed_dt-w.step_dt)<1.e-12,"substep escaped tick");
        r.work+=a.contact_energy;
        for(int i=0;i<a.spec.leg_count;++i){
            const auto& wheel=f.wheels[i];
            if(wheel.load_n>0. && !r.arrival)r.arrival=sinking;
            r.peak=std::max(r.peak,wheel.load_n);
            r.stroke=std::max(r.stroke,wheel.compression_m);
            if(a.contact_energy>0. && wheel.load_n>0.)r.rolling=true;
        }
        if(a.contact_energy>0.)++r.hits;
        if(a.structure.broken_links() && r.fracture<0.)r.fracture=w.time();
        if(a.end==End::shattered)break;
    }
    for(const auto& e:w.history){
        const auto stamp=(e.tick+e.fraction)/w.hz;
        if(e.name=="touchdown" && r.touchdown<0.)r.touchdown=stamp;
        if((e.name=="scrape" || e.name=="impact") && r.skin<0.){r.skin=stamp;r.part=e.part;}
    }
    r.end=a.end;r.broken=a.structure.broken_links();
    r.loss=r.mass-(f.mass_kg-f.fuel_kg);
    r.ratio=a.structure.integrity();
    r.retained=a.velocity().dot(start)/start.squared();
    r.normal=a.surface_work.normal_j;r.slide=a.surface_work.sliding_j;
    r.heat=a.surface_work.friction_heat_j;
    check(r.heat>=0. && r.heat<=r.slide+.001,"thermal work outside sliding budget");
    check(std::isfinite(r.peak+r.loss+r.work+r.retained) && r.work>=0.,"nonfinite contact");
    check(r.normal+r.slide<=r.work+.01 && r.work<energy*1.1,"ground work ledger");
    std::cout<<m.aircraft<<" hz "<<w.hz<<" pitch "<<m.test.pitch<<" sink "<<m.test.sink<<" at contact "<<r.arrival
             <<" wheel "<<r.touchdown<<" skin "<<r.skin<<" part "<<r.part<<" n "<<r.hits
             <<" loaded "<<r.rolling<<" t_fail "<<r.fracture<<" peak "<<r.peak<<" stroke "<<r.stroke
             <<" normal "<<r.normal<<" slide "<<r.slide<<" heat "<<r.heat<<" loss "<<r.loss<<" links "<<r.broken
             <<" end "<<int(r.end)<<" health "<<r.ratio<<" forward "<<r.retained<<std::endl;
    return r;
}

// A legacy truck has a single reaction in body coordinates. Its local
// strut stroke must make up the change in height of a bending carrier.
// In contrast, a clearance-sensitive outrigger already solves in that
// carrier frame and must keep the motion of the wing as well.
void bearing_motion(){
    for(auto id:{"H-6N","Tu-154","Trident-1E","B-52H"}){
        const auto& spec=airframe(id);
        Structure s(spec);
        const bool outrigger=spec.id=="B-52H";
        const int leg=outrigger?4:1;
        const auto& fit=*gear_leg(id,leg);
        const auto& mount=s.part(gear_part(leg));
        check(fit.transverse_count && fit.support.active()==outrigger,"missing wheel group");
        for(double bend:{-.35,0.,.35}){
            FlightState f;
            f.leg_fraction.fill(1.);
            ElasticState e;
            e.wing[0].bend_m=bend;
            e.wing[0].twist_rad=bend*.03;
            Actuators a;
            s.aerodynamics(f,{},e,a,{},0.);
            const auto offset=s.wing_state(0).offset(spec.plan,outrigger?fit.pivot:mount.center);
            if(bend!=0.)check(std::abs(offset.y)>.005,"missing support displacement");
            for(double measured:{0.,.1675}){
                f.wheels[leg].compression_m=measured;
                double low=1.e3;
                for(const auto& cell:collision_skin(s,f,1.))if(cell.bounds.part==gear_part(leg))
                    for(auto point:cell.point)low=std::min(low,point.y);
                const double rise=(outrigger || !measured)?offset.y+measured:std::max(measured,offset.y);
                const auto pose=gear_pose(spec,leg,1.,measured);
                double rest=1.e3;
                for(int row=0;row<fit.axles;++row)rest=std::min(rest,pose.axle(fit,row).y-fit.radius);
                check(std::abs(low-rest-rise)<1.e-6,"support motion counted twice at tyre");
            }
        }
    }
}

// One main leg of the banked bomber takes the first contact alone, and part of
// the weight is not carried by lift. Both are harder than 14 CFR 25.473, which
// asks for no damage at 10 ft/s, and 25.723, no failure at 12 ft/s. The wheel
// starts just above the runway, so the sink rate set is the one at contact.
void neighbouring_sinks(Terrain& terrain){
    constexpr double limit=3.048,reserve=3.6576;
    // Computed with this model, not published. On every clock the leg is whole
    // at 7.25 m/s, at twice the load of the limit case, loses its first tie at
    // 7.5 and parts at 8.5. See docs/structural-validation.md.
    constexpr double held=7.2,parted=8.7;
    const auto& spec=airframe("H-6N");
    for(int hz:{30,60,120,240,360,480,540,720}){
        auto m=approach("H-6N",hz);
        m.runway=0;m.hour=14.4958333333333;
        auto& t=m.test;
        t.speed=82.;t.bank=-9.;t.pitch=3.;
        constexpr double radian=std::numbers::pi/180.;
        const double roll=t.bank*radian,pitch=t.pitch*radian;
        t.height=.02+(spec.gear_height_m*std::cos(pitch)+spec.main_x_m*std::sin(pitch))*std::cos(roll)+
            spec.main_y_m*std::sin(std::abs(roll));
        const auto drop=[&](double sink){
            t.sink=sink;
            const auto r=execute(terrain,m,1.1);
            check(r.touchdown>0. && std::abs(r.arrival-sink)<.2,"tyre met the runway at another sink rate");
            return r;
        };
        for(const double rate:{limit,reserve,held}){
            const auto lower=drop(rate),higher=drop(rate+.01);
            for(const auto& r:{lower,higher}){
                // The first leg down carries more than the whole aircraft. The gas
                // strut peaks at 0.87 MN at 3.05 m/s and 0.97 MN at 3.66, so the
                // 1 MN of the stiffer linear spring is kept for the hard cases.
                const double weight=(spec.dry_mass+.75*spec.fuel_capacity_kg)*gravity;
                check(r.peak>(rate<held?weight:1.e6) && r.stroke>.35,"wheel failed to absorb landing");
                check(r.end==End::flying && r.skin<0. && std::abs(r.loss)<.01,"spurious single-wheel collapse");
                check(r.broken==0,"leg damaged below its limit");
            }
            check(std::abs(higher.peak/lower.peak-1.)<.05 && std::abs(higher.stroke-lower.stroke)<.01,
                  "discontinuous response to small sink change");
        }
        check(drop(parted).broken>100,"failure sink rate depends on the flight clock");
    }
}

// Same touchdown and one second of opposite pedal inputs, with and
// without braking. The pressure limit must act through the loaded tyre.
void brake_rollout(Terrain& terrain){
    for(int hz:{360,540})for(double pedal:{-1.,1.}){
        double coast=0.,coast_load=0.;
        for(double brake:{0.,1.}){
            auto m=approach("MiG-29A",hz);
            m.assist=true;m.assist_level=2;m.fuel=1.;
            m.test.height=2.23;m.test.pitch=1.;m.test.sink=.8;m.test.speed=60.;m.test.power=.12;
            World w("data/fdm",terrain,m);
            auto& a=w.at(0);
            const auto* fit=gear_leg(m.aircraft,0);
            check(fit && fit->stroke>0.,"missing nose oleo");
            double peak=0.,steer=0.,lever=0.,travel=0.;
            for(int k=0;k<4*hz;++k){
                a.input.touch.throttle=0.;
                a.input.brakes=k>=hz?brake:0.;
                a.input.touch.yaw=k>=2*hz && k<3*hz?pedal:0.;
                w.step();
                const auto& f=a.flight;
                const auto& front=f.wheels[0];
                peak=std::max(peak,front.load_n);
                travel=std::max(travel,front.piston_m);
                lever=std::max(lever,a.systems.state().controls.brake);
                steer=std::max(steer,pedal*front.steer_rad);
                check(std::abs(front.compression_m-front.piston_m-front.tyre_m-front.buffer_m)<1.e-6 &&
                      front.piston_m<=fit->stroke+1.e-7,"strut exceeded travel or lost compression");
                check(f.pitch_deg>-5. && std::abs(f.roll_deg)<5. && a.alive() && !a.structure.broken_links(),
                      "rolling support lost during braking");
            }
            check(steer>0. && steer<radians && lever==brake,"missing or excessive ground control");
            if(!brake){coast=a.flight.tas_mps;coast_load=peak;}
            else check(a.flight.tas_mps<coast-5. && peak>coast_load && travel>=.99*fit->stroke,
                       "braking did not load the nose strut");
        }
    }
}

void scrape(Terrain& terrain){
    for(int hz:{360,480,540,720}){
        auto m=approach("MiG-29A",hz);
        // Hanging free the main wheels are 0.31 m below their parked height,
        // so the tail needs 16 degrees to reach the runway with them.
        m.test.pitch=16.;
        m.test.speed=64.; // slow enough not to float with the flaps out
        m.test.sink=.5;
        const auto wheels=execute(terrain,m,.7);
        m.test.sink=1.;
        const auto brush=execute(terrain,m,.7);
        m.test.sink=7.;
        const auto hard=execute(terrain,m,.7);
        check(wheels.touchdown>0. && wheels.peak>0. && wheels.work==0.,"tyres scraped the skin");
        check(brush.touchdown>0. && brush.skin>brush.touchdown && brush.rolling && brush.hits>1 &&
              brush.normal>0. && brush.slide>0.,"missing rolling contact or dissipation");
        check(brush.end==End::flying && brush.broken==0 && brush.ratio>.98 && brush.retained>.9,
              "minor scrape retired an airworthy support");
        check(brush.heat>0. && brush.heat/brush.slide>hard.heat/hard.slide,
              "scrape indentation did not affect heat partition");
        check(hard.skin>0. && hard.skin<hard.touchdown && hard.fracture>0. &&
              hard.loss>brush.loss && hard.normal>brush.normal && hard.broken>brush.broken,
              "hard tail strike failed to load the attachment");
    }
}

// A prescribed transverse cut isolates the motion after failure from
// the force required to open the cut. Give no launch impulse or spin.
struct Cut {
    double released=0.,cg=0.,inertia=0.,distance=0.,tail_mass=0.,tail_work=0.;
    double tail_contact=-1.,touchdown=-1.,joint_load=0.;
    int fittings=0,children=0;
};
void lose_bearing(Debris child,Debris support){
    // Remove just the contact material on a copy. A surviving centre
    // of mass alone must not retain the original joint.
    std::erase_if(support.cluster,[&](const LooseCell& cell){
        return std::any_of(child.fasteners.begin(),child.fasteners.end(),
            [&](const auto& fit){return fit.tile==cell.tile;});
    });
    support.measure_cluster();
    check(support.mass>0.,"eroded the entire support in the fitting comparison");
    const Vec before=child.vel;
    child.constrain(support,fixed_dt);
    check(!child.carrier && child.fasteners.empty() && !child.joint_load &&
          (child.vel-before).squared()<1.e-12,"missing backing continued to transmit load");
}

Cut aft_section(Terrain& terrain,int hz,int row){
    auto m=approach("B737-800",hz);
    m.test.height=10.;m.test.pitch=5.;m.test.sink=6.;m.test.speed=72.;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    const auto& f=a.flight;
    const auto& tail=a.structure.part(Tail);
    const auto initial=Motion::flight(f);
    const double stock=initial.mass-f.fuel_kg;
    const double energy=tail.mass*section_material(a.spec,Tail).specific_work()/MaterialGrid::size;
    for(int j=0;j<4;++j)for(int k=0;k<4;++k){
        const auto at=MaterialGrid::point(tail,row+.5,j+.5,k+.5);
        a.structure.crush(Tail,at,{},.04,energy);
    }
    Cut result;
    unsigned carrier=0;
    for(int step=0;step<std::lround(2.2*hz);++step){
        w.step();
        if(!step){
            for(const auto& d:w.debris)if(d.owner==0){
                result.released+=d.mass;
                if(d.part==Tail && !d.cluster.empty() && d.mass>result.tail_mass){
                    result.tail_mass=d.mass;carrier=d.serial;
                }
            }
            check(carrier && !tail.detached,"cut lost the stump or the isolated section");
            const auto support=std::find_if(w.debris.begin(),w.debris.end(),
                [&](const auto& d){return d.serial==carrier;});
            for(const auto& d:w.debris)if(d.owner==0 &&
                (d.part==StabL || d.part==StabR || d.part==FinL)){
                ++result.children;
                if(!d.carrier)continue;
                check(d.carrier==carrier && !d.fasteners.empty(),"fitting attached to a different fragment");
                for(const auto& fit:d.fasteners)
                    check(fit.tile>=0 && fit.limit>0. && fit.stiffness>0.,"joint lost its material support");
                lose_bearing(d,*support);
                ++result.fittings;
            }
            for(const auto& cloud:w.wreckage)if(cloud.owner==0)result.released+=cloud.mass();
            check(std::abs(f.mass_kg-f.fuel_kg+result.released-stock)<.001,"partial tail release lost mass");
            result.cg=f.mass_center.z;
            result.inertia=Motion::flight(f).inertia.x;
        }
        if(f.wow && result.touchdown<0.)result.touchdown=w.time();
        for(const auto& d:w.debris){
            if(d.carrier==carrier && w.time()<.5)
                result.joint_load=std::max(result.joint_load,d.joint_load);
            if(d.serial!=carrier)continue;
            result.distance=Vec::between(a.geo(),d.pos).length();
            result.tail_work=d.surface_work.normal_j+d.surface_work.sliding_j;
            if(result.tail_work>0. && result.tail_contact<0.)result.tail_contact=w.time();
        }
    }
    std::cout<<"barrel "<<hz<<" row "<<row<<" free "<<result.tail_mass<<" total "<<result.released
             <<" cg "<<result.cg<<" inertia "<<result.inertia<<" carried "<<result.fittings
             <<" load "<<result.joint_load<<" tail contact "<<result.tail_contact<<" work "<<result.tail_work
             <<" body contact "<<result.touchdown<<" gap "<<result.distance<<std::endl;
    check(result.tail_contact>0. && result.touchdown>result.tail_contact && result.distance>30. &&
          result.tail_work>0. && Vec::between(initial.pos,a.geo()).length()>120. &&
          a.velocity().dot(initial.velocity)>.80*initial.velocity.squared(),
          "independent motion or secondary impact stopped at the cut");
    return result;
}

void released_fittings(Terrain& terrain){
    for(int hz:{120,540}){
        const auto aft=aft_section(terrain,hz,8);
        const auto through=aft_section(terrain,hz,6);
        const auto forward=aft_section(terrain,hz,1);
        check(aft.tail_mass<through.tail_mass && through.tail_mass<forward.tail_mass &&
              aft.cg>through.cg && through.cg>forward.cg &&
              aft.inertia>through.inertia && through.inertia>forward.inertia,
              "inertia or release snapped to a fixed break");
        check(aft.children==0 && through.children>0 && through.fittings==0 &&
              forward.children==3 && forward.fittings==3 && forward.joint_load>0.,
              "lost supported tail surfaces or retained a cut fitting");
    }
}

// Match an initial tail clearance using each aircraft's own surviving
// shell and the unloaded wheel height. The aircraft then flies freely.
// This is an optional synthetic sweep, not an operating clearance limit.
void fleet(Terrain& terrain,int hz){
    for(auto id:{"F-20","MiG-29A","F-15C","J-7G","J-10A","J-8I","F-CK-1A","H-6N",
                 "J-12","B737-800","B-52H","Mirage-2000-5","Su-15TM","Lightning-F6",
                 "F-5A","A340-313","Tu-154","An-22","Trident-1E"}){
        auto m=approach(id,hz);
        auto& t=m.test;
        FlightState frame;
        frame.leg_fraction.fill(1.);
        Structure intact(airframe(id));
        const auto shell=collision_skin(intact,frame,1.);
        double angle=0.,bottom=0.;
        t.touchdown=true;
        for(int i=0;i<=160;++i){
            t.pitch=i*.25;
            const auto d=departure(m,terrain);
            const double tyre=d.point.alt-d.ground-.55;
            const Frame pose(0.,t.pitch,0.);
            double skin=0.;
            for(const auto& cell:shell)if(!gear_part_id(cell.bounds.part) && cell.rotor<0)
                for(auto p:cell.point)if(p.z>0.)skin=std::max(skin,-pose.world(p).y);
            if(skin>tyre+.03){angle=t.pitch;bottom=skin;break;}
        }
        check(angle>0.,"no aft contact orientation");
        t.touchdown=false;
        t.height=bottom+.06;
        for(double sink:{.8,3.,8.}){
            t.sink=sink;
            execute(terrain,m,.35);
        }
    }
}
// A parked aircraft starts on all its wheels, each strut in by its own travel.
// An offset of one leg that is counted twice lifts the nose or buries a tyre.
void standing(){
    double worst=0.;
    for(const auto id:airframe_ids()){
        const auto& a=airframe(id);
        if(a.leg_count!=3)continue;
        Start setup;
        setup.aircraft=id;setup.airborne=setup.hot=false;setup.gear_down=true;setup.pitch_deg=0.;
        Dynamics model("data/fdm",setup);
        Actuators controls;
        controls.gear=controls.brake=1.;
        const auto& f=model.step(controls,0.);
        for(int i=0;i<3;++i){
            const double gap=f.wheels[i].compression_m-parked_travel(a,i);
            worst=std::max(worst,std::abs(gap));
            if(std::abs(gap)>.02)std::cerr<<id<<" leg "<<i<<" starts "<<gap<<" m off its static travel\n";
            check(std::abs(gap)<=.02,"parked aircraft does not start on its wheels");
        }
    }
    std::cout<<"parked start, largest strut error "<<worst<<" m\n";
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        if(argc>2 && std::string_view(argv[2])=="fleet")fleet(terrain,argc>3?std::stoi(argv[3]):540);
        else if(argc>2 && std::string_view(argv[2])=="cut")
            for(int row:{1,3,6,8})aft_section(terrain,argc>3?std::stoi(argv[3]):540,row);
        else{standing();bearing_motion();neighbouring_sinks(terrain);scrape(terrain);brake_rollout(terrain);released_fittings(terrain);}
    }catch(const std::exception& ex){std::cerr<<ex.what()<<'\n';return 1;}
}
