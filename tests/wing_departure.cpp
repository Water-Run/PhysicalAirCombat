// SPDX-License-Identifier: GPL-3.0-or-later
// Offline initial-value test. No command or event is injected after t=0.
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include "wing_response.hpp"

using namespace aircombat;
namespace {
void check(bool value,const char* text){if(!value)throw std::runtime_error(text);}
constexpr double reference=10.93; // span station, not a failure threshold
constexpr double height=11277.6;
constexpr double speed=232.8;

Mission cruise(int hz,double tas){
    Mission m;
    m.aircraft="B737-800";m.weather=Weather::clear;m.loadout=3;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;m.physics_hz=hz;
    auto& start=m.airborne.emplace();
    start.height=height-runways()[m.runway].threshold.alt;start.speed=tas;
    return m;
}

using wing_response::prepare;

// Pressure can change with an opening, a released surface or a deflection.
// Losing long truss diagonals to an already missing tip does not pierce
// the unbroken strips inboard of the cut.
void residual_pressure(Terrain& terrain,int hz,int side){
    World w("data/fdm",terrain,cruise(hz,speed));
    auto& a=w.at(0);
    const auto& wing=a.structure.wing_state(side);
    const auto& opposite=a.structure.wing_state(1-side);
    prepare(a.structure,side,reference);
    const auto before=wing_response::area(a.structure,side);
    const auto revision=wing.revision;
    w.step();
    const auto first=wing_response::area(a.structure,side);
    w.step();
    const auto second=wing_response::area(a.structure,side);
    check(wing.revision==revision && before.holes==second.holes &&
          first.material==second.material,"initial wing changed between pressure samples");
    check(std::abs(first.effective-second.effective)<1.e-6 &&
          second.effective>0. && second.effective<second.material,"lost pressure on intact residual wing");
    int sealed=0,open=0,partial=0;
    for(int k=0;k<section_count;++k){
        const auto& force=wing.strip[k];
        if(wing.area_loss[k]==0.){
            check(force.fraction==1. && force.normal>0.,"intact inboard band lost pressure");
            ++sealed;
        }else if(wing.area_loss[k]>1.-1.e-8){
            check(force.fraction==0. && force.normal==0.,"missing tip carried lift");
            ++open;
        }else{
            check(force.fraction>0. && force.fraction<1.,"residual pressure at cut");
            ++partial;
        }
        check(opposite.strip[k].fraction==1.,"transverse cut vented the other wing");
    }
    check(sealed && open && partial,"test needs sealed, cut and missing bands");
    // A surviving patch of trailing edge can carry an aerodynamic load
    // even if its hinge can no longer respond to a new control input.
    check(wing.aileron.jammed && !opposite.aileron.jammed,"unexpected roll hinge support");
    const auto angle=wing.aileron.angle;
    a.input.touch.roll=side?-1.:1.;
    for(int k=0;k<hz/5;++k)w.step();
    check(wing.aileron.angle==angle && std::abs(opposite.aileron.angle)>radians,
          "roll command did not distinguish surviving and lost hinges");
}

void material_paths(Terrain& terrain){
    constexpr int outer=span_cells/2+7;
    // The row and quantity of missing sheet are identical. The remaining
    // chord station decides whether the outboard island can take load.
    double same_stock=0.;
    for(int web:{2,3}){
        World w("data/fdm",terrain,cruise(540,speed));
        auto& frame=w.at(0).structure;
        wing_response::pierce(frame,0,outer,web,false);
        const auto before=wing_response::area(frame,0);
        if(web==2)same_stock=before.material;
        check(before.holes==depth_cells-1 && before.material==same_stock,"different initial sheet area");
        w.step();
        w.step();
        const auto& wing=frame.wing_state(0);
        const auto after=wing_response::area(frame,0);
        const auto& tip=wing.strip.back();
        if(web==2)check(after.holes>before.holes && tip.fraction==0. && tip.normal==0.,
                        "isolated sheet carried pressure");
        else check(after.holes==before.holes && tip.fraction==1. && tip.normal>0.,
                   "continuous spar lost its outboard load");
    }
    for(int row:{outer,span_cells/2-7}){
        World w("data/fdm",terrain,cruise(540,speed));
        auto& frame=w.at(0).structure;
        wing_response::pierce(frame,0,row,6,true);
        w.step();
        w.step();
        const auto& wing=frame.wing_state(0);
        check(wing_response::area(frame,0).holes==1,"single-hole fixture propagated");
        for(int k=0;k<section_count;++k){
            const auto f=wing.strip[k].fraction;
            check(k==row/5?f>0. && f<1.:f==1.,"local opening changed another strip's pressure");
        }
    }
}

struct Result {
    double roll{},rate{},pressure{},height_m{},loss_kg{},mass_error{},momentum_error{},speed_error{};
    double angular_error{},energy_error{};
    unsigned cuts{};
};

// A completely opened wing box can lose its last dry material through
// the sheet grid before the frame detaches. Keep an independent inventory
// of the released liquid and check again after JSB has run another tick.
void empty_wing_box(Terrain& terrain,int hz,double fill,int side){
    Mission m;
    m.aircraft="H-6N";m.weather=Weather::clear;m.physics_hz=hz;m.fuel=fill;m.loadout=3;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    m.test={TestConditions::Kind::flight,3000.,175.,0.,0.,3.};
    m.test.power=.74;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    auto& frame=a.structure;
    const auto& f=a.flight;
    const auto initial=f;
    const auto path=a.velocity().normalized();
    const auto tank=a.dynamics.tank_position(side);
    const int id=RootL+side;
    const auto& panel=frame.part(id);
    const double work=panel.mass*section_material(a.spec,id).specific_work()*frame.compressive_fraction(id);
    frame.crush(id,panel.center,{},.7*panel.half.length(),work);
    check(panel.detached && panel.mass<1.e-6,"wing box fixture retained a dry frame");
    double loose=0.,burn=0.,first=0.,discharged=0.;
    for(int i=0;i<hz/3;++i){
        const auto before=f.mass_kg;
        const auto origin=a.geo();
        const auto velocity=Motion::flight(f).point_velocity({});
        w.step();
        const auto displacement=(velocity+Motion::flight(f).point_velocity({}))*(.5/hz);
        check((Vec::between(origin,a.geo())-displacement).length()<.005,
              "aircraft datum jumped to the new mass centre");
        check(f.tanks_kg[side]==0. && f.mass_kg<=before+.0001,"fuel returned through the released tank");
        for(int j=0;j<a.spec.engine_count;++j)burn+=f.engines[j].fuel_kg_h/3600./hz;
        if(!i){
            first=f.mass_kg;
            discharged=a.fuel_released_kg;
            const auto body=Motion::flight(f);
            Vec momentum=body.velocity*body.mass+body.point_velocity(tank)*discharged;
            for(const auto& d:w.debris){
                check(d.part!=id || !d.cluster.empty(),"fuel alone created a rigid wing");
                loose+=d.mass;
                momentum+=d.vel*d.mass;
            }
            for(const auto& group:w.wreckage){loose+=group.mass();momentum+=group.momentum();}
            double inner=0.,outer=0.;
            for(const auto& e:w.history)if(e.name=="spill" && e.part==id){
                if((Vec::between(a.geo(),e.point)-a.frame().world(tank)).length()<.01)outer+=e.value;
                else inner+=e.value;
            }
            check(std::abs(discharged-initial.tanks_kg[side])<.01 &&
                  std::abs(w.wake.incoming-outer)<.01 && std::abs(inner+outer-discharged)<.01,
                  "fuel release including coupling charge");
            const auto reference=body.point_velocity(initial.mass_center);
            check((momentum/initial.mass_kg-reference).length()<.01,"inherited velocity of the departing wing");
            if(fill>0.){
                check(!w.wake.parcels.empty(),"uncontained fuel vanished");
                const auto& drop=w.wake.parcels.front();
                check(drop.part==id && (drop.velocity-body.point_velocity(tank)).length()<.01 &&
                      (Vec::between(a.geo(),drop.position)-a.frame().world(tank)).length()<.01,
                      "liquid parcel did not leave its own tank station");
            }
        }
        check(std::abs(initial.mass_kg-f.mass_kg-loose-a.fuel_released_kg-burn)<.01 &&
              std::abs(initial.fuel_kg-f.fuel_kg-a.fuel_released_kg-burn)<.01,"wet wing mass ledger");
    }
    const double sign=side?1.:-1.;
    check(a.velocity().dot(path)>.94*initial.tas_mps && f.p_rad_s*sign>.1 && f.mass_center.x*sign<0.,
          "lost forward inertia, mirrored roll, or opposite CG motion");
    std::cerr<<hz<<" Hz open wing "<<side<<", fill "<<fill<<", first "<<first<<" kg, loose "<<loose
             <<" kg, released "<<discharged<<" kg, CG "<<f.mass_center.x<<" m, roll "<<f.roll_deg
             <<" deg, p "<<f.p_rad_s<<" rad/s, forward "<<a.velocity().dot(path)<<" m/s\n";
}

// Integrate the boxes independently of WingFeed::moment. The host cavity
// must lose the insert's first moment, not just its volume. JSB already
// carries the nominal arm of the inner/outer groups at the current load.
Vec liquid_station(const WingFeed& w,const FuelTanks& layout,int side){
    Vec first{},uniform[2]{};
    double volume[2]{},mass=0.;
    const auto geo=w.plan->cells();
    for(std::size_t i=0;i<geo.size();++i){
        const auto& box=geo[i];
        Vec integrated=box.center*box.volume_m3;
        if(box.recess>=0){
            const auto& well=geo[box.recess];
            integrated+=(box.center-well.center)*well.volume_m3;
        }
        if(!side)integrated.x=-integrated.x;
        volume[box.auxiliary]+=box.volume_m3;
        uniform[box.auxiliary]+=integrated;
        first+=integrated*(w.cells[i].kg/box.volume_m3);
        mass+=w.cells[i].kg;
    }
    if(mass<=1.e-7)return layout.tank[side].center;
    const double outer=layout.auxiliary.mass(w.rated_kg,mass);
    first-=uniform[0]*((mass-outer)/volume[0]);
    if(volume[1]>0.)first-=uniform[1]*(outer/volume[1]);
    return layout.tank[side].center+layout.wing_shift(side,w.rated_kg,mass)+first/mass-w.initial_offset;
}

void coupling_inventory(){
    int trials=0;
    for(const auto id:airframe_ids()){
        const auto& spec=airframe(id);
        const auto& layout=fuel_tanks(spec);
        const double limit=layout.tank[1].share*spec.fuel_capacity_kg;
        if(limit<=0.)continue;
        for(int side:{0,1})for(double fill:{0.,.35,.75,1.}){
            WingFeed initial;
            for(auto& p:initial.pumps)p.open=true;
            initial.fill(layout,limit,fill*limit);
            initial.equilibrate(layout,side,{0.,-1.,0.});
            initial.step(layout,side,{.2,-1.,.14},1.,1./120.);
            const auto taps=initial.plan->pickups();
            for(int mode:{0,1,2}){
                // Shut all branches, open all, then isolate alternating
                // branches after one metered withdrawal from the first.
                auto line=initial;
                for(std::size_t j=0;j<taps.size();++j)
                    line.pumps[j].open=mode==1 || (mode==2 && j%2==0);
                const int i=taps[0].cell;
                const double paid=mode==2?.4*line.cells[i].riser_kg:0.;
                line.pumps[0].rate_kg_s=paid*120.;
                auto expected=line;
                expected.cells[i].kg-=paid;
                expected.cells[i].riser_kg-=paid;
                const auto attached=liquid_station(expected,layout,side);
                double spill=0.;
                for(std::size_t j=0;j<taps.size();++j)if(line.pumps[j].open){
                    auto& cell=expected.cells[taps[j].cell];
                    spill+=cell.riser_kg;
                    cell.kg-=cell.riser_kg;
                }
                const auto cut=line.uncouple(layout,side,initial.accounted_kg-paid);
                check(std::abs(cut.discharge_kg-spill)<1.e-8,"open column debit");
                check((cut.attached-attached).length()<1.e-7 &&
                      (cut.carried-liquid_station(expected,layout,side)).length()<1.e-7,
                      "wing first moment across separation");
                check(line.cells[i].kg==initial.cells[i].kg && line.accounted_kg==initial.accounted_kg,
                      "separation snapshot debited live tank");
                ++trials;
            }
        }
    }
    std::cerr<<trials<<" mirrored wing inventory and coupling trials\n";
}

// Leave a small connected frame, so its liquid and its rib material
// have different centres. The released sheet is another independent body.
void retained_tank(Terrain& terrain,int side){
    Mission m;
    m.aircraft="J-8I";m.physics_hz=540;m.weather=Weather::clear;m.fuel=.75;m.loadout=3;
    m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
    m.test={TestConditions::Kind::flight,3000.,175.,0.,0.,3.};
    m.test.power=.74;
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);
    const auto& plan=a.spec.plan;
    constexpr int row=2;
    const auto spacing=(plan.ribs[plan.division].span-plan.ribs[0].span)/(span_cells/2);
    const auto rib=plan.at(plan.ribs[0].span+(row+.5)*spacing);
    const int part=RootL+side;
    for(int j=0;j<depth_cells;++j){
        const auto point=rib.point(side,(j+.5)/depth_cells);
        for(int pass=0;pass<100 && !a.structure.wing_state(side).hole(row,j);++pass)
            a.structure.crush(part,point,{},.05,45000.,row/5);
    }
    w.step();
    const auto held=std::find_if(w.debris.begin(),w.debris.end(),[&](const auto& d){
        return d.part==part && d.cluster.empty() && d.fuel>0.;
    });
    check(held!=w.debris.end() && held->mass>held->fuel,"retained tank fixture lost its dry carrier");
    auto sample=*held;
    const auto first=a.flight.mass_center;
    const auto center=sample.source_center+sample.removed_center;
    check((a.frame().world(center)-Vec::between(a.geo(),sample.pos)).length()<.001 &&
          (sample.source_center+sample.tank_center-a.dynamics.tank_position(side)).length()<1.e-6,
          "wing tank and released assembly used different origins");
    check(a.dynamics.refill(side,1.)==0.,"detached tank took fuel");
    w.step();
    check((a.flight.mass_center-first).length()<.001 && a.flight.tanks_kg[side]==0.,
          "JSB reclaimed an offset load or changed the CG twice");

    // Isolate the drain from flight and collision. Recentring during a
    // leak must not move a surviving material point or change its velocity.
    const auto initial=sample.fuel,dry=sample.mass-initial;
    sample.spray.vent_area=.005;
    sample.spin={.31,-.18,.79};
    Motion body{sample.pos,a.frame(),sample.vel,sample.spin,sample.inertia(),sample.mass};
    const auto corner=sample.contact_corner(1);
    const auto origin=body.basis.world(corner).added_to(body.pos);
    const auto velocity=body.point_velocity(corner);
    const auto inertia=body.inertia;
    for(int k=0;k<540;++k){
        sample.advance_spray(.88,1.,145.,false);
        sample.balance_discharge(body);
    }
    const auto point=sample.contact_corner(1);
    check(sample.fuel<initial && body.inertia.x<inertia.x &&
          std::abs(body.mass-sample.fuel-dry)<1.e-8,"wrong inertia or dry mass after discharge");
    check(Vec::between(origin,body.basis.world(point).added_to(body.pos)).length()<.001 &&
          (velocity-body.point_velocity(point)).length()<1.e-7,"liquid loss moved the material datum");
    std::cerr<<"J-8I wing tank "<<side<<", dry "<<dry<<" kg, liquid "<<initial
             <<" kg, drained "<<initial-sample.fuel<<" kg, CG jump "<<(a.flight.mass_center-first).length()<<" m\n";
}

// The two equal and opposite impulses spin a loaded reference aircraft
// without translating it. Compare one material point across the change of
// origin. The new centre of mass is explicitly allowed to move faster.
void spinning_release(double rate){
    set_physics_hz(540);
    Start setup;
    setup.aircraft="H-6N";setup.altitude_m=3000.;setup.tas_mps=175.;setup.pitch_deg=3.;
    Dynamics d("data/fdm",setup);
    Structure frame(airframe(setup.aircraft));
    const auto& root=frame.part(RootL);
    const auto& state=d.state();
    Actuators controls;
    controls.gear=0.;
    for(auto& e:controls.engines){e.cutoff=false;e.power=.7;}
    for(double sign:{-1.,1.})d.impulse(state.mass_center+Vec{4.*sign,0.,0.},
                                        {0.,-sign*rate*state.inertia_kg_m2[0]/8.,0.});
    const auto before=Motion::flight(d.step(controls,0.));
    const auto fuel=state.tanks_kg[0];
    const auto first=before.mass_center*before.mass-root.center*root.mass-d.tank_position(0)*fuel;
    d.shed(root.mass,root.center,root.half);
    d.release_tank(0);
    const auto after=Motion::flight(d.step(controls,0.));
    const auto v=before.point_velocity({}),next=after.point_velocity({});
    check((after.mass_center-first/after.mass).length()<1.e-5,"loaded centre of mass lost a transfer");
    check((before.velocity-after.velocity).length()>.35 && (v-next).length()<.03,
          "release dropped or doubled the rotational velocity");
    check((Vec::between(before.pos,after.pos)-(v+next)*(.5*fixed_dt)).length()<.005,
          "rotating datum not continuous");
}

// All velocities refer to the same integrated pose. External forces have
// already acted during the step. Compare with the velocity of the old CG
// at that pose, not the velocity before the force integration.
void balance(const World& world,const Motion& original,double fuel,Result& result){
    const auto& actor=*world.slots[0];
    const auto body=Motion::flight(actor.flight);
    const double burned=fuel-actor.flight.fuel_kg-actor.fuel_released_kg;
    const auto reference_velocity=body.point_velocity(original.mass_center);
    const double expected=original.mass-burned-actor.fuel_released_kg;
    const auto spin=[&](Vec inertia,Vec omega){
        return body.basis.world({inertia.x*omega.x,inertia.y*omega.y,inertia.z*omega.z});
    };
    const auto reference_spin=spin(original.inertia,body.omega);
    const auto reference_energy=.5*expected*reference_velocity.squared()+
        .5*reference_spin.dot(body.basis.world(body.omega));
    const auto offset=body.basis.world(original.mass_center);
    Vec momentum=body.velocity*body.mass;
    Vec angular=spin(body.inertia,body.omega)+
        (body.basis.world(body.mass_center)-offset).cross((body.velocity-reference_velocity)*body.mass);
    double energy=body.kinetic_energy();
    double loose=0.;
    for(const auto& d:world.debris)if(d.owner==0){
        loose+=d.mass;
        momentum+=d.vel*d.mass;
        const auto inertia=d.inertia();
        const auto own_spin=spin(inertia,d.spin);
        angular+=own_spin+(body.basis.world(d.source_center)-offset).cross((d.vel-reference_velocity)*d.mass);
        energy+=.5*(d.mass*d.vel.squared()+own_spin.dot(body.basis.world(d.spin)));
        if(d.cluster.empty())continue;
        check(d.age==0.,"new wing island advanced twice");
        result.speed_error=std::max(result.speed_error,(d.vel-body.point_velocity(d.source_center)).length());
    }
    for(const auto& cloud:world.wreckage)if(cloud.owner==0){
        loose+=cloud.mass();
        momentum+=cloud.momentum();
        energy+=cloud.energy();
        for(const auto& chip:cloud.shards)
            angular+=chip.omega*chip.inertia()+
                (chip.center-offset).cross((chip.velocity-reference_velocity)*chip.mass);
    }
    result.loss_kg=loose;
    result.mass_error=std::abs(body.mass+loose-expected);
    result.momentum_error=(momentum-reference_velocity*expected).length()/expected;
    result.angular_error=(angular-reference_spin).length();
    result.energy_error=std::abs(energy-reference_energy);
    check(result.mass_error<.015 && result.momentum_error<.001 && result.speed_error<.01,
          "unexplained mass or linear momentum at initial separation");
    check(result.angular_error<1.e-5*original.inertia.z && result.energy_error<1.e-8*reference_energy,
          "unexplained rotational or kinetic energy at initial separation");
}

void trace(const World& w,const AircraftSlot& a){
    const auto& f=a.flight;
    const auto& s=a.structure;
    std::cout<<w.time()<<','<<a.id<<','<<int(a.end)<<','<<f.mass_kg<<','<<f.fuel_kg<<','<<a.fuel_released_kg
             <<','<<f.altitude_m<<','<<f.tas_mps<<','<<f.climb_mps<<','<<f.east_mps<<','<<f.north_mps
             <<','<<f.nz<<','<<f.roll_deg<<','<<f.pitch_deg<<','<<f.heading_deg
             <<','<<f.p_rad_s/radians<<','<<f.q_rad_s/radians<<','<<f.r_rad_s/radians
             <<','<<f.qbar_pa<<','<<f.aero_roll_nm<<','<<f.aero_pitch_nm<<','<<f.aero_yaw_nm
             <<','<<f.mass_center.x<<','<<f.mass_center.y<<','<<f.mass_center.z<<','<<f.inertia_kg_m2[0]
             <<','<<s.broken_links()<<','<<s.integrity();
    for(int side=0;side<2;++side){
        const auto& wing=s.wing_state(side);
        const auto& pod=s.part(engine_part(side));
        const auto& drive=f.engines[side];
        const auto body=Motion::flight(f);
        const auto r=pod.center-body.mass_center;
        const auto rotation=f.angular_accel.cross(r)+body.omega.cross(body.omega.cross(r));
        const double q=f.qbar_pa*pod.incident.squared()/std::max(1.,f.tas_mps*f.tas_mps);
        std::cout<<','<<wing.fraction<<','<<wing.normal<<','<<s.missing(WingL+side)
                 <<','<<q<<','<<pod.incident.x<<','<<pod.incident.y<<','<<pod.incident.z
                 <<','<<rotation.length()<<','<<pod.applied_load.length()<<','<<pod.load_factor
                 <<','<<pod.mount<<','<<s.effects().engine_health[side]<<','<<drive.thrust_n
                 <<','<<drive.n2<<','<<pod.fire<<','<<pod.detached;
    }
    std::cout<<'\n';
}

Result run(Terrain& terrain,int hz,double tas,double station,double duration,bool log=false,bool paired=false){
    auto m=cruise(hz,tas);
    if(paired){
        // Symmetric civilian surrogate. The second aircraft is deliberately
        // the same airframe. There is no Legacy 600 model in this fleet.
        auto& t=m.test;
        t.kind=TestConditions::Kind::flight;t.crossing=true;
        t.height=height-runways()[0].threshold.alt;t.speed=tas;t.sink=0.;t.pitch=2.5;
        t.offset=station;t.power=.9;
        t.peer=TestConditions::Peer{m.aircraft,tas,0.,180.,0.,t.pitch,.65};
        m.airborne.reset();
    }
    World w("data/fdm",terrain,m);
    auto& a=w.at(0);const auto& f=a.flight;
    const auto before=Motion::flight(f);
    const double fuel=f.fuel_kg;
    if(log){
        std::cout<<std::setprecision(12)<<"s,actor,end,kg,fuel_kg,lost_kg,alt_m,tas_mps,climb_mps,east_mps,north_mps,"
                 <<"nz,bank_deg,pitch_deg,heading_deg,p_dps,q_dps,r_dps,Pa,roll_Nm,pitch_Nm,yaw_Nm,"
                 <<"cg_x,cg_y,cg_z,Ixx,breaks,integrity";
        for(const char* side:{"L","R"})for(const char* key:{"area","lift_N","outer_loss","inlet_Pa","vx","vy","vz",
            "rotation_mps2","force_N","load_ratio","mount","health","thrust_N","n2","fire","detached"})
            std::cout<<','<<side<<'_'<<key;
        std::cout<<'\n';
        for(const auto& actor:w.slots)trace(w,*actor);
    }
    if(station!=0. && !paired)prepare(a.structure,station<0.,std::abs(station));
    Result result;
    for(int k=0;k<std::lround(hz*duration);++k){
        const int prior=w.event_sequence;
        w.step();
        if(k==0 && !paired)balance(w,before,fuel,result);
        bool changed=false;
        if(log){
            auto begin=w.history.end();
            while(begin!=w.history.begin() && (begin-1)->sequence>prior)--begin;
            for(auto e=begin;e!=w.history.end();++e){
                if(e->name=="shedding" || e->name=="part_impact")continue;
                const double stamp=(e->tick+e->fraction)*w.step_dt;
                std::cerr<<stamp<<" s "<<e->name<<" actor "<<e->actor<<" part "<<e->part
                         <<" received_J "<<e->deposited<<'\n';
                changed=true;
            }
        }
        if(log && (k<2 || (k+1)%std::max(1,hz/10)==0 || changed))
            for(const auto& actor:w.slots)trace(w,*actor);
        check(std::isfinite(f.altitude_m+f.tas_mps+f.roll_deg+f.p_rad_s),"invalid residual trajectory");
        if(a.end==End::shattered)break;
    }
    result.roll=f.roll_deg;
    result.rate=f.p_rad_s/radians;
    result.pressure=f.qbar_pa;
    result.height_m=f.altitude_m;
    result.cuts=a.structure.broken_links();
    std::cerr<<hz<<" Hz, "<<(paired?"offset ":"section ")<<station<<" m, roll "<<result.roll
             <<" deg, p "<<result.rate<<" deg/s";
    if(!paired)std::cerr<<", initial release "<<result.loss_kg<<" kg, balance "<<result.mass_error
             <<" kg / "<<result.momentum_error<<" m/s, separation dv "<<result.speed_error
             <<" m/s, angular residual "<<result.angular_error<<" N m s, energy residual "<<result.energy_error<<" J";
    std::cerr<<'\n';
    return result;
}
}

int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        Terrain terrain("data/terrain/strait.acd");
        if(argc>2){
            const std::string mode=argv[2];
            if(mode=="response"){
                const int hz=argc>3?std::stoi(argv[3]):540;
                const auto duration=argc>5?std::stod(argv[5]):53.;
                check(hz>=min_physics_hz && hz<=max_physics_hz && duration>0. && duration<=120.,
                      "invalid response parameters");
                wing_response::run(terrain,cruise(hz,speed),argc>4?argv[4]:"port",duration,reference,prepare);
                return 0;
            }
            check(mode=="trace" || mode=="pair","expected trace or pair");
            const int hz=argc>3?std::stoi(argv[3]):540;
            const double at=argc>4?std::stod(argv[4]):(mode=="pair"?-28.:reference);
            const double duration=argc>5?std::stod(argv[5]):12.;
            const double tas=argc>6?std::stod(argv[6]):speed;
            check(hz>=min_physics_hz && hz<=max_physics_hz && duration>0. && duration<=120. &&
                  std::isfinite(at) && tas>0. && tas<300.,"invalid trace parameters");
            run(terrain,hz,tas,at,duration,true,mode=="pair");
            return 0;
        }
        for(int hz:{360,480,540,720})for(int side:{0,1})residual_pressure(terrain,hz,side);
        material_paths(terrain);
        coupling_inventory();
        for(int side:{0,1})retained_tank(terrain,side);
        for(double spin:{-.7,.7})spinning_release(spin);
        for(int hz:{120,540})for(double fill:{0.,.75})for(int side:{0,1})
            empty_wing_box(terrain,hz,fill,side);
        const auto clean=run(terrain,540,speed,0.,1.);
        const auto partial=run(terrain,540,speed,13.4,1.);
        const auto left=run(terrain,540,speed,reference,1.);
        const auto again=run(terrain,540,speed,reference,1.);
        const auto right=run(terrain,540,speed,-reference,1.);
        const auto slower=run(terrain,540,220.,reference,1.);
        check(std::abs(clean.roll)<.2 && partial.rate<0. && left.rate<partial.rate &&
              right.rate>0. && std::abs(left.rate+right.rate)<1.,"asymmetric lift or mirror response");
        check(left.loss_kg>partial.loss_kg && partial.loss_kg>0. && left.cuts>clean.cuts,
              "section boundary did not change released material");
        check(left.rate==again.rate && left.height_m==again.height_m && left.cuts==again.cuts,
              "same sample, different trajectory");
        check(slower.pressure<left.pressure && slower.rate<0.,"dynamic pressure comparison");
        for(int rate:{30,60,120,240,360,480,720}){
            const auto other=run(terrain,rate,speed,reference,1.);
            check(other.roll<0. && std::abs(other.rate-left.rate)<1.2 &&
                  std::abs(other.loss_kg-left.loss_kg)<.01,"coarse clock changed the first response");
            if(rate<360)continue;
            check(std::abs(other.roll-left.roll)<.25 && std::abs(other.loss_kg-left.loss_kg)<.01,
                  "wing departure diverged across integration rates");
        }
    }catch(const std::exception& e){std::cerr<<e.what()<<'\n';return 1;}
}
