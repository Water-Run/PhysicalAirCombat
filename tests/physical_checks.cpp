// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/gear.hpp>
#include "../src/reservoir.hpp"
#include <cmath>
#include <filesystem>
#include <iostream>
#include <stdexcept>
using namespace aircombat;
namespace {
void check(bool ok,const char* why){if(!ok)throw std::runtime_error(why);}
Start mig(){
    Start start;
    start.aircraft="MiG-29A";start.hot=start.airborne=true;start.fuel=.45;
    return start;
}
FlightState steady(){
    FlightState f;
    f.mass_kg=12800.;f.fuel_kg=1500.;f.tanks_kg={337.5,337.5,825.};
    f.nz=1.;f.qbar_pa=14000.;f.tas_mps=160.;f.agl_m=1900.;f.altitude_m=2100.;
    for(int i=0;i<2;++i){f.engines[i].running=true;f.engines[i].n2=91.;}
    return f;
}
double inverted(double flow,double load) {
    auto start=mig();
    Systems s(start);
    auto cmd=Systems::initial(start);
    auto f=steady();
    f.roll_deg=180.;f.nz=load;
    for(int k=0;k<120*60;++k){
        const auto& output=s.update(f,cmd);
        if(output.engines[0].cutoff){
            const double elapsed=k*fixed_dt;
            check(s.state().engines[0].blocked==Inhibit::fuel,"incorrect fuel failure");
            check(f.fuel_kg>900.,"uncovered pickup confused with dry tank");
            f.nz=1.;cmd.stick.throttle=0.;
            for(int j=0;j<360;++j)s.update(f,cmd);
            check(s.state().feed[0]>.65 && s.state().tanks[2].wet>.95,"feed pressure did not recover");
            return elapsed;
        }
        for(int i=0;i<2;i++){
            f.engines[i].fuel_kg_h=flow*3600.;
            int tank=output.tank_priority[i]>0?i:2;
            f.tanks_kg[tank]-=flow*fixed_dt;
            f.fuel_kg-=flow*fixed_dt;
        }
    }
    return 60.;
}
void tanks() {
    const double high=inverted(2.,0.),low=inverted(.42,0.),positive=inverted(2.,1.),negative=inverted(2.,-1.);
    check(negative==60.,"second boost pump did not take over");
    std::cout<<"negative-g "<<negative<<" s, zero-g feed, high burn "<<high<<" low burn "<<low<<" positive load "<<positive<<" s\n";
    check(high>1. && high<low && low<60. && positive==60.,"collector endurance must depend on draw and loading");
    auto start=mig();auto cmd=Systems::initial(start);
    auto f=steady();
    DamageEffects leak;
    leak.fuel_path={0.,1.,0.};
    Systems s(start);
    for(int i=0;i<180;i++)s.update(f,cmd,leak);
    check(s.state().controls.engines[0].cutoff && !s.state().controls.engines[1].cutoff,"damaged feed crossed sides");
    leak.generator_health.fill(0.);
    cmd.battery=false;
    for(int i=0;i<600;i++)s.update(f,cmd,leak);
    check(!s.state().powered && !s.state().generator && s.state().bus_volts==0.,"unpowered circuit");
}
void wet_walls(){
    set_physics_hz(360);
    const auto start=mig();
    const auto cmd=Systems::initial(start);
    auto f=steady();
    const auto& spec=airframe(start.aircraft);
    const auto* fit=installation(start.aircraft,"tank1");
    check(fit!=nullptr,"missing wet-wall envelope");
    const double base=f.tanks_kg[0]=fuel_tanks(spec).tank[0].share*spec.fuel_capacity_kg*.5;
    f.fuel_kg=f.tanks_kg[1]+f.tanks_kg[2]+base;
    const auto measure=[&](double y,double kg,double area,double load=1.){
        Systems sys(start);
        DamageEffects damage;
        damage.apertures.push_back({0,{0.,y,0.},area});
        auto state=f;
        state.tanks_kg[0]=kg;
        state.nz=load;
        for(int i=0;i<720;++i)sys.update(state,cmd,damage);
        const auto& s=sys.state();
        check(s.controls.leak_kg_s[1]==0. && s.controls.leak_kg_s[2]==0.,"leak jumped tanks");
        return s.tanks[0].outflow_kg_s;
    };
    const auto h=fit->half.y;
    const double flow=measure(-h,base,.001);
    check(flow>0. && measure(h,base,.001)==0. && measure(-h,0.,.001)==0.,
          "dry outlet or empty tank flowed");
    check(std::abs(measure(-h,base,.002)/flow-2.)<1.e-7,"discharge vs area");
    check(std::abs(measure(-h,base*.5,.001)/flow-std::sqrt(.5))<.0001,"discharge vs head");
    check(measure(-h,base,.001,-1.)==0. && measure(h,base,.001,-1.)>0.,"apparent load did not uncover outlet");
    check(measure(-h,.01,100.)*fixed_dt<=.01000001,"released more than available");
    // These are game material coupons. Hold work, radius and stock fixed,
    // changing only the sheet position relative to the equipment envelope.
    for(auto id:{"MiG-29A","J-7G","F-20","F-15C","F-5A","J-12","B737-800"}){
        const auto& type=airframe(id);
        // The F-20 has all its fuel in the body.
        const bool wing=fuel_tanks(type).tank[0].share>0.;
        const int tank=wing?0:2,part=wing?RootL:Keel;
        const auto* wall=installation(id,wing?"tank1":"tank3");
        check(wall!=nullptr && wall->carrier==part,"unmapped tank in active roster");
        Structure target(type),adjacent(type);
        Vec site=wall->center-Vec{0.,wall->half.y,0.};
        // Further cells may lie under the one with the pump. Open the bottom of the stack.
        if(!wing)for(int pass=0;pass<4;++pass)for(const auto& c:fuel_tanks(type).cells())
            if(std::abs(site.x-c.center.x)<c.half.x && std::abs(site.z-c.center.z)<c.half.z &&
               std::abs(c.center.y+c.half.y-site.y)<.01)site.y=c.center.y-c.half.y;
        // Beside the tank. Further cells or bays may stand fore and aft of the pump.
        double clear=0.;
        for(const auto& c:fuel_tanks(type).cells())clear=std::max(clear,c.center.z+c.half.z);
        for(const auto& b:fuel_tanks(type).bays()){
            const auto rib=type.plan.at(std::abs(wall->center.x));
            if(b.tank==0)clear=std::max(clear,rib.leading+b.back*rib.chord());
        }
        const auto offset=Vec{0.,0.,clear-wall->center.z+.12};
        target.crush(part,site,{0.,5.,0.},.044,800.);
        adjacent.crush(part,site+offset,{0.,5.,0.},.044,800.);
        SystemsState state{};
        target.update(f,state,{});adjacent.update(f,state,{});
        check(!target.effects().apertures.empty() && adjacent.effects().apertures.empty(),"nonlocal tank rupture");
        const auto hole=target.effects().apertures.front();
        check(hole.tank==tank && hole.area_m2>0. && hole.area_m2<=target.part(part).opened_m2+1.e-8,
              "allocated more wall than was removed");
        check(!target.part(part).detached && !adjacent.part(part).detached,"coupon removed an assembly");
        check(target.part(part).fire==0. && adjacent.part(part).fire==0.,"unheated spill ignited");
        std::cout<<"wet wall "<<id<<" "<<hole.area_m2<<" m2 vs 0\n";
    }
    // The real FDM and the free wreck use separate integrators. Check
    // actual fuel rather than attributing propulsion draw to an opening.
    for(int hz:{120,360}){
        set_physics_hz(hz);
        for(int mode:{0,1,2}){
            const bool wreck=mode!=0;
            Terrain terrain("data/terrain/strait.acd");
            Mission mission;
            mission.aircraft="MiG-29A";mission.fuel=.5;mission.physics_hz=hz;
            mission.weather=Weather::clear;mission.loadout=3;
            World w("data/fdm",terrain,mission);
            auto& a=w.at(0);
            const auto hit=fit->center-Vec{0.,h,0.};
            a.structure.crush(RootL,hit,{0.,5.,0.},.044,850.);
            if(wreck)a.enter_wreck(End::wreck);
            if(mode==1)a.commands.run.fill(false);
            double debit=0.,consumed=0.;
            const double initial=a.flight.fuel_kg;
            for(int j=0;j<hz/4;++j){
                w.step();
                const auto& sys=a.systems.state();
                const auto& tanks=a.flight.tanks_kg;
                const double total=tanks[0]+tanks[1]+tanks[2];
                check(std::abs(a.flight.fuel_kg-total)<1.e-5,"fuel sum does not match reservoirs");
                debit+=sys.tanks[0].outflow_kg_s*fixed_dt;
                for(const auto& engine:a.flight.engines)
                    consumed+=engine.fuel_kg_h*fixed_dt/3600.;
                check(!a.structure.part(RootL).detached && !a.structure.part(RootR).detached,
                      "tank wall damage detached wing");
                check(sys.tanks[1].outflow_kg_s==0. && sys.tanks[2].outflow_kg_s==0.,"other tank draining");
            }
            check(debit>.005 && std::abs(a.fuel_released_kg-debit)<1.e-5,"duplicate or missing leak debit");
            check(a.flight.fuel_kg+debit<=initial+.001,"FDM added fuel back");
            if(mode==1)check(std::abs(a.flight.fuel_kg+debit-initial)<.001 && consumed==0.,
                              "double leak on unpowered wreck");
            if(mode==2)check(std::abs(a.flight.fuel_kg+debit+consumed-initial)<.001 && consumed>0.,
                              "running engine and breach drew from different inventories");
            check(a.structure.part(RootL).mist>0. && a.structure.part(RootL).fire==0.,
                  "cold liquid was invisible or ignited directly");
            std::cout<<"wet debit "<<hz<<" wreck "<<wreck<<" "<<debit<<" kg, engine "<<consumed<<" kg\n";
        }
    }
    std::cout<<"flow for 10 cm2 at half fill "<<flow<<" kg/s\n";
}
void crosswind_section(){
    for(const char* id:{"B737-800","MiG-29A","J-12","B-52H","Mirage-2000-5"}){
        const auto& spec=airframe(id);
        auto load=[&](double beta){
            Structure model(spec);
            auto f=steady();f.alpha_deg=4.;f.beta_deg=beta;
            f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;
            SystemsState sys;sys.hydraulic={1.,1.};
            Actuators controls;
            model.aerodynamics(f,sys,{},controls,{},0.);
            const auto& l=model.wing_state(0);
            const auto& r=model.wing_state(1);
            return std::array<double,3>{l.normal,r.normal,controls.aero.roll_delta};
        };
        const auto level=load(0.),left=load(-52.),right=load(52.);
        const double normal=level[0]+level[1];
        check(normal>10. && std::isfinite(left[2]) && std::isfinite(right[2]),"invalid section baseline");
        check(std::abs(left[0]-right[1])+std::abs(left[1]-right[0])<normal*.004,"sideslip symmetry");
        check(std::abs(left[0]+left[1])<.68*normal,"spanwise flow counted as lift");
    }
}

void gradient_loads(){
    const auto& spec=airframe("F-15C");
    auto loads=[&](double sign){
        Structure airframe_(spec);
        auto f=steady();
        f.alpha_deg=3.;
        f.aero_normal_n=158000.;
        f.aero_force={0.,f.aero_normal_n,4500.};
        SystemsState sys;sys.hydraulic={1.,1.};
        AirGradient gradient{};
        gradient.lateral.y=.47*sign;
        gradient.longitudinal.x=.55*sign;
        gradient.longitudinal.y=.12*sign;
        Actuators controls;
        airframe_.aerodynamics(f,sys,{},controls,gradient,0.);
        ElasticAirframe spar(spec);
        f.aero_roll_nm=controls.aero.roll_delta*f.qbar_pa*spec.area_m2*spec.span_m;
        spar.step(f,controls);
        airframe_.update(f,sys,spar.state());
        Vec net{},moment{};
        for(const auto& p:airframe_.parts()){
            net+=p.air_force;
            moment+=(p.center-f.mass_center).cross(p.air_force)+p.air_moment;
        }
        check((net-f.aero_force).length()<1.e-5 && (moment-Vec{0.,0.,-f.aero_roll_nm}).length()<1.e-5,
              "gradient force or moment counted twice");
        const double diff=airframe_.wing_state(0).strip.back().normal-airframe_.wing_state(1).strip.back().normal;
        const double fin=airframe_.part(FinL).air_force.x;
        return Vec{diff,fin,controls.aero.roll_delta};
    };
    const auto calm=loads(0.),plus=loads(1.),minus=loads(-1.);
    check(calm.length()<.001 && plus.x*minus.x<0. && plus.y*minus.y<0. && plus.z*minus.z<0.,
          "reversing local flow did not reverse roll and fin side load");
}

void ventral_contact(){
    Structure model(airframe("J-7G"));
    const auto mass=model.part(Tail).mass;
    auto depth=[&](double x,double pitch){
        double low=0.;
        for(const auto& cell:collision_skin(model,{},0.)){
            if(cell.bounds.part!=Tail)continue;
            for(const Vec& v:cell.point)if(std::abs(v.x)<x)
                low=std::min(low,v.y*std::cos(pitch)-v.z*std::sin(pitch));
        }
        return low;
    };
    const auto level=depth(.08,0.);
    const auto tilted=depth(.08,.20);
    check(level<-.85 && level>-.90 && tilted<level-.6,"ventral blade missing from tail strike envelope");
    check(model.part(Tail).mass==mass,"contact loft changed structural mass");
}
void local_clock(){
    // The lattice has one interval in quiet flight, in a roll and just above
    // the ground. When it followed the flight clock or the activity, each
    // rate had a lattice of its own and level flight could start to swing.
    const auto& spec=airframe("J-7G");
    double stress=0.;
    for(int hz:{120,240,360,480,540,720}){
        set_physics_hz(hz);
        Structure quiet(spec),low(spec),rolling(spec);
        auto f=steady();f.agl_m=1800.;
        auto g=f,r=f;
        g.climb_mps=-130.;g.agl_m=spec.length_m+5.;r.p_rad_s=3.;
        for(int n=0;n<hz/4;++n){
            quiet.update(f,{},{});low.update(g,{},{});rolling.update(r,{},{});
        }
        check(quiet.solve_rate()==240. && low.solve_rate()==240. && rolling.solve_rate()==240.,
              "the lattice left its own clock");
        // The same quarter of a second at three times the load.
        f.nz=3.;
        for(int n=0;n<hz/4;++n)quiet.update(f,{},{});
        const double now=quiet.part(Tail).tie_stress;
        if(stress==0.)stress=now;
        check(now>.01 && std::abs(now/stress-1.)<.02,"the flight clock changed the load in the lattice");
    }
    set_physics_hz(120);
}
void low_fuel_and_pressure(){
    // With the same fuel mass, longitudinal acceleration on the order
    // of a tenth g must not uncover all the MiG feed pickups at once.
    const auto start=mig();
    auto f=steady();
    f.fuel_kg=139.63;f.tanks_kg={38.47,38.46,62.70};
    f.nz=.82;f.acceleration.z=-1.4;
    const auto command=Systems::initial(start);
    Systems feed(start);
    for(int k=0;k<12*120;++k){
        const auto& control=feed.update(f,command);
        check(!control.engines[0].cutoff && !control.engines[1].cutoff,"positive-g feed loss");
        f.tanks_kg[2]-=.4*fixed_dt;f.fuel_kg-=.4*fixed_dt;
    }
    check(feed.state().tanks[2].wet>.1,"feed compartment not wetted");
    auto discharge=[&](int hz,double demand,bool left){
        set_physics_hz(hz);
        Systems system(start);
        auto dead=steady();
        dead.engines[0].n2=left?68.:0.;dead.engines[1].n2=0.;
        double out=0.,stock=-1.;
        for(int k=0;k<hz*260;++k){
            system.actuator_flow(demand);
            system.update(dead,command);
            const auto& s=system.state();
            if(k==0)stock=s.reserve_l[0];
            else out+=(s.outlet_l_s[0]-s.pump_l_s[0])*fixed_dt;
            check(std::abs(s.reserve_l[0]+out-stock)<1.e-6,"hydraulic volume imbalance");
            check(std::abs(s.hydraulic[0]-s.hydraulic[1])<1.e-6,"common gearbox disagreement");
            if(s.hydraulic[0]<.055)return (k+1)*fixed_dt;
        }
        return 260.;
    };
    double still=discharge(120,0.,false),motion=discharge(120,.18,false),fine=discharge(360,.18,false);
    check(still>motion && motion>1. && std::abs(fine-motion)<.05,"actuator draw or timestep mismatch");
    check(discharge(30,.18,true)==260.,"one live drive lost both hydraulic circuits");
    set_physics_hz(120);
    std::cout<<"pressure drawdown, low demand "<<still<<" s, moving "<<motion<<" / "<<fine<<" s\n";
}
void joints(){
    const auto& spec=airframe("MiG-29A");
    auto position=[&](int i,double k){
        auto pose=gear_pose(spec,i,k);
        const auto rest=Vec{i?(i==1?-1.:1.)*spec.main_y_m:0.,-spec.gear_height_m+gear_wheel_radius(spec,i),i?spec.main_x_m:spec.nose_x_m};
        return pose.point(rest);
    };
    for(int i=0;i<3;i++){
        auto down=position(i,1.),up=position(i,0.);
        check(up.y>down.y+1.,"gear did not clear its ground station");
        check(i?up.z<down.z-1.:up.z>down.z+1.,"gear folded in wrong direction");
        check(gear_pose(spec,i,0.).door==0.,"stowed fairing not closed");
        if(i){
            const auto duct=std::abs(spec.units[i-1].point.x);
            check(std::abs(up.x)>duct-.12 && std::abs(up.x)+gear_wheel_radius(spec,i)<spec.plan.ribs[0].span,
                  "retracted main wheel outside intake shoulder");
            check(up.y>.11 && up.y<.22,"retracted tyre centre outside upper recess");
        }
        auto last=up;
        for(int n=1;n<=240;n++){
            const auto next=position(i,n/240.);
            check((next-last).length()<.042,"discontinuous linkage path");
            last=next;
        }
    }
    check(std::abs(gear_pose(spec,1,0.).swivel+gear_pose(spec,2,0.).swivel)<1.e-8,"wheel swivel mismatch");
    const auto& transport=airframe("Trident-1E");
    const Structure assembly(transport);
    const auto* front=gear_leg(transport.id,0);
    check(front && front->transverse_count==2 && std::abs(front->axle.x+.6096)<1.e-8,
          "Trident left-offset twin nose wheels");
    const auto stow=gear_pose(transport,0,0.).point(front->axle);
    check(stow.x>.7 && std::abs(stow.z-front->axle.z)<.001,"Trident nose gear must stow laterally");
    for(int leg:{1,2}){
        const auto* main=gear_leg(transport.id,leg);
        const auto folded=gear_pose(transport,leg,0.);
        check(main && main->transverse_count==4 && main->width<main->spacing,"Trident transverse axle");
        const auto centre=folded.point(main->axle);
        // Stowed length of the strut from the trunnion to the axle.
        const double stowed=main->pivot.y-main->axle.y-folded.shortening;
        check(std::abs(centre.x)>.46 && std::abs(centre.x)<.66 && std::abs(stowed-main->pivot.y-3.2579)<1.e-8,
              "Trident telescoping gear path");
        check(std::abs(std::cos(folded.swivel))<1.e-8,"Trident wheel row must turn fore/aft");
    }
    for(int slot:{MotorL,MotorR,ExtraMotor})check(assembly.part(slot).parent==Tail,"rear engine support");
    for(int slot:{StabL,StabR})check(assembly.part(slot).parent==FinL,"T-tail fin attachment");
    FlightState weight{};
    for(double stroke:{0.,.156}){
        for(auto& axle:weight.wheels)axle.compression_m=stroke;
        auto skin=collision_skin(assembly,weight,1.);
        for(int leg=0;leg<3;++leg){
            const auto* data=gear_leg(transport.id,leg);
            double bottom=0.,x0=100.,x1=-100.;
            for(const auto& cell:skin)if(cell.bounds.part==NoseGear+leg)
                for(const auto& q:cell.point){
                    bottom=std::min(bottom,q.y);
                    x0=std::min(x0,q.x);x1=std::max(x1,q.x);
                }
            check(std::abs(bottom+transport.gear_height_m-stroke)<.001,"wheel contact stroke");
            check(std::abs(.5*(x1+x0)-data->axle.x)<.001,"wheel footprint offset");
            const double row=leg?data->centre_spacing+2.*data->spacing:data->spacing;
            check(std::abs(x1-x0-data->width-row)<.001,
                  "missing transverse tyre");
        }
    }
    for(const auto& cell:collision_skin(assembly,weight,0.))
        check(cell.bounds.part<NoseGear || cell.bounds.part>GearR,"hidden wheel contact");
    auto deformed_tail=[&](double shift){
        Structure body(transport);
        ElasticState flex{};
        flex.tail_m=shift;
        auto state=steady();
        body.update(state,{},flex);
        std::vector<Vec> points;
        for(const auto& cell:collision_skin(body,state,0.))
            if(cell.bounds.part==StabL || cell.bounds.part==StabR)
                points.insert(points.end(),cell.point.begin(),cell.point.end());
        return points;
    };
    const auto high=deformed_tail(.036),low=deformed_tail(-.036);
    check(!high.empty() && high.size()==low.size(),"missing T-tail contact cells");
    for(size_t i=0;i<high.size();i++)
        check((high[i]-low[i]-Vec{0.,.072,0.}).length()<.00015,"fixed stabilizer and elevator disagree");
    const auto& soviet=airframe("Tu-154");
    const Structure tupolev(soviet);
    check(soviet.plan.flap_at(3.) && !soviet.plan.flap_at(5.75) && soviet.plan.flap_at(8.),
          "moving flap entered a fixed wheel pod");
    for(int i:{1,2}){
        const auto* leg=gear_leg(soviet.id,i);
        check(leg && leg->axles==3 && leg->transverse_count==2,"missing six-tyre bogie");
        std::array<Vec,3> previous{};
        double prior=0.;
        for(int step=0;step<=800;++step){
            const auto pose=gear_pose(soviet,i,1.-step/800.);
            const double angle=pose.pitch+pose.bogie_pitch;
            check(angle<=prior+.00001 && angle>=-std::numbers::pi-.00001,"folding linkage reversed");
            prior=angle;
            std::array<Vec,3> point{};
            for(int row=0;row<3;++row){
                point[row]=pose.point(pose.axle(*leg,row));
                if(step)check((point[row]-previous[row]).length()<.042,"jump in carrier path");
                if(row)check(std::abs((point[row]-point[row-1]).length()-leg->axle_spacing)<.00001,
                           "changing axle separation");
                if(!step)check(std::abs(point[row].y-leg->radius+soviet.gear_height_m)<.00001,
                             "one axle did not reach the ground");
            }
            if(step==800){
                check(std::abs(angle+std::numbers::pi)<.00001 && point[0].z>point[2].z &&
                      std::abs(point[0].y-point[2].y)<.00001,"rear bogie not inverted inside pod");
            }
            previous=point;
        }
    }
    for(double stroke:{0.,.129}){
        FlightState level{};
        for(auto& wheel:level.wheels)wheel.compression_m=stroke;
        const auto skin=collision_skin(tupolev,level,1.);
        for(int i=0;i<3;++i){
            const auto* leg=gear_leg(soviet.id,i);
            int contacts=0;
            for(const auto& cell:skin){
                if(cell.bounds.part!=NoseGear+i)continue;
                if(std::abs(cell.bounds.center.y-cell.bounds.half.y+soviet.gear_height_m-stroke)<.0001)
                    ++contacts;
            }
            // Both halves of the tread meet at its bottom point.
            check(contacts==2*leg->transverse_count*leg->axles,"incomplete multi-axle footprint");
        }
    }
}
void panel_and_spray(){
    const auto& jet=airframe("B737-800");
    const auto metal=section_material(jet,RootL);
    auto sheet=jet.plan.wing_support;
    const auto nominal=metal.effective_width(sheet);
    sheet.gauge*=.62;
    const auto thin=metal.effective_width(sheet);
    sheet.width*=.46;
    const auto braced=metal.effective_width(sheet);
    check(nominal<1. && thin<nominal && nominal<braced,"gauge or support spacing ignored");
    const auto fighter=airframe("F-15C").plan.wing_support;
    check(metal.effective_width(fighter)>nominal,"test panels have no effective-width contrast");
    double nominal_burn=0.;
    for(int hz:{120,480,720}){
        set_physics_hz(hz);
        for(int profile=0;profile<4;++profile){
            Structure frame(jet);
            auto f=steady();
            f.static_pressure_pa=profile==3?35000.:100000.;
            const double initial=profile==1?0.:2.48;
            frame.breach_fuel(WingL,{-7.,0.,1.65},initial,profile==2?0.:.94);
            double burn=0.,flashes=0.;
            for(int n=0;n<hz/2;++n){
                frame.update(f,{},{});const auto& wet=frame.part(WingL);
                burn+=wet.burn_kg_s*fixed_dt;
                flashes+=wet.flash_kg;
                check(std::abs(initial-wet.mist_kg-wet.vented_kg-wet.burned_kg)<1.e-8,
                      "spray inventory drift");
                check(wet.mist_kg>=0. && wet.burn_kg_s>=0. && burn<=initial+1.e-9,"negative fuel pool");
                check(std::abs(burn-wet.burned_kg)<1.e-8 && flashes<=burn+1.e-9,"double combustion energy");
            }
            if(profile==0){
                check(burn>.01 && flashes>0.,"no combustion in the supplied hot plume");
                if(nominal_burn)check(std::abs(burn-nominal_burn)<.06,"spray timestep drift");
                nominal_burn=burn;
            }else if(profile==3)check(burn<nominal_burn,"ambient pressure ignored by flame");
            else check(burn==0. && flashes==0.,"cold or empty source ignited");
        }
    }
    set_physics_hz(120);
    std::cout<<"panel effective widths "<<thin<<" / "<<nominal<<" / "<<braced
             <<", hot spray oxidised "<<nominal_burn<<" kg\n";
}

void glow_budget(){
    const int save=physics_hz;
    double reference=0.;
    for(int hz:{30,60,120,240,360,480,540,720}){
        set_physics_hz(hz);
        FuelSpray wet,empty,cold;
        wet.mist_kg=cold.mist_kg=.62;
        wet.heat=empty.heat=.82;
        double chemical=0.,light=0.,last=0.;
        bool glowing=false;
        int flashes=0;
        for(int i=0;i<12*hz;++i){
            const double speed=i<hz?148.:65.;
            for(auto* p:{&wet,&empty,&cold})p->react(.95,1.16,speed,.86,4.);
            check(empty.plume_w==0. && cold.plume_w==0.,"dry heat or cold mist was luminous");
            chemical+=wet.burn_kg_s*fixed_dt*jet_fuel_heat_j_kg;
            light+=wet.plume_w*fixed_dt;
            flashes+=wet.flash_kg>0.;
            check(std::abs(wet.burned_kg+wet.mist_kg+wet.vented_kg-.62)<1.e-9,
                  "mist split over- or under-drew the source");
            const double retained=.5*wet.hot_products_kg*jet_fuel_heat_j_kg;
            check(wet.plume_w>=0. && std::abs(chemical-light-retained)<1.e-5,
                  "glow and residual energy did not equal oxidation");
            if(wet.burn_kg_s==0. && wet.plume_w>0. && i>hz){
                check(wet.plume_w<=last && wet.flash_kg==0.,"cooling generated a new flash");
                glowing=true;
            }
            last=wet.plume_w;
        }
        check(glowing && flashes==1 && wet.plume_w==0. && wet.hot_products_kg==0.,
              "lost cooling tail, repeated ignition or phantom light");
        if(reference)check(std::abs(chemical-reference)<1.e-4,"oxidation changed with pressure sampling");
        reference=chemical;
        wet.mist_kg=.25;wet.heat=.91;
        wet.react(.95,1.16,98.,.45,1.8);
        const double before=wet.plume_w;
        auto detached=wet.take(.42);
        check(before>0. && detached.plume_w>0. && std::abs(before-wet.plume_w-detached.plume_w)<1.e-6,
              "hot material transfer duplicated plume energy");
        detached.immerse(1.,fixed_dt);
        check(detached.plume_w==0. && wet.plume_w>0.,"immersed fragment kept emitting");
    }
    set_physics_hz(save);
}

void airborne_spray(){
    Terrain ground("data/terrain/strait.acd");
    const Geo site{26.,119.,5000.};
    double previous=0.;
    for(int hz:{120,480,720}){
        set_physics_hz(hz);
        FuelSpray leg;
        leg.mist_kg=2.5;leg.heat=.93;
        FuelWake wake,dry,cold;
        cold.release(0,0,0,site,{148.,0.,0.},{},1.2,1.,0.,.1);
        dry.release(0,0,0,site,{148.,0.,0.},{},1.2,0.,1.,.1);
        double largest=0.,drift=0.;
        for(int i=0;i<hz;++i){
            wake.advance(fixed_dt,ground);
            cold.advance(fixed_dt,ground);
            leg.react(.85,1.04,148.,1.65,9.);
            const auto kg=leg.discharge();
            check(leg.discharge()==0.,"mist received twice");
            wake.release(0,4,0,Vec{148.*i*fixed_dt,0.,0.}.added_to(site),{148.,0.,0.},{4.,0.,0.},
                         1.04,kg,leg.heat,1.65);
            double remaining=0.;
            for(const auto& p:wake.parcels){
                remaining+=p.mass;
                check(p.thermal<=p.burned+1.e-9 && p.mass>=0. && p.burned*14.7<=p.air+1.e-9,
                      "free spray exceeded fuel or air");
                largest=std::max(largest,p.radius);
                drift=std::max(drift,148.*i*fixed_dt-Vec::between(site,p.position).x);
            }
            check(std::abs(leg.vented_kg-wake.incoming)<1.e-7,"delivery drift");
            check(std::abs(2.5-leg.mist_kg-leg.burned_kg-remaining-wake.dispersed-wake.oxidized)<1.e-7,
                  "local and free cloud double counted fuel");
        }
        check(dry.parcels.empty() && cold.oxidized==0. && cold.dispersed==1.,"dry or unheated cloud burned");
        check(wake.oxidized>.05 && largest>.75 && drift>18.,"plume did not expand or drift");
        if(previous>0.)check(std::abs(wake.oxidized-previous)<.055,"airborne fuel timestep sensitivity");
        previous=wake.oxidized;
        std::cout<<"airborne spray "<<hz<<" Hz, oxidized "<<wake.oxidized<<", radius "<<largest<<" m, lag "<<drift<<" m\n";
    }
    set_physics_hz(120);
}

void separated_spray(){
    set_physics_hz(480);
    for(bool hot:{false,true}){
        FuelSpray initial;
        initial.heat=hot?.82:0.;
        initial.mist_kg=1.4;
        initial.vent_area=.003;
        for(int i=0;i<80;i++)initial.react(1.,1.18,115.,.12,1.8);
        Debris d{0,RootL,{26.,119.,1200.},{130.,0.,0.},{},{}};
        d.spray=initial.take(.75);
        d.mass=55.; d.fuel=5.;
        d.half={1.,.24,1.6};
        check(d.spray.flash_kg==0. && d.spray.burned_kg==0.,"copied historical burn");
        double pulse=0.;
        for(int i=0;i<300;i++){
            d.advance_spray(.9,1.,117.,false);
            pulse+=d.spray.flash_kg;
            initial.react(1.,1.18,115.,.12,1.8);
        }
        const auto accounted=[](const FuelSpray& s){return s.vented_kg+s.burned_kg+s.mist_kg;};
        check(std::abs(6.4-accounted(initial)-accounted(d.spray)-d.fuel)<1.e-8,
              "loose tank lost liquid or vapour");
        check(std::abs(d.mass-d.fuel-50.)<1.e-8 && d.mass<55.,"loose mass mismatch");
        check(pulse==0. && (d.spray.burned_kg>0.)==hot,"false ignition after separation");
        FragmentSet packet;
        packet.spray=d.spray.take(1.);
        packet.fuel=d.fuel;
        packet.disperse(packet.spray.heat,5.e6,2.);
        packet.spray.react(1.,1.18,110.,0.,3.);
        check((packet.spray.burned_kg>0.)==hot,"work alone ignited loose liquid");
        d.advance_spray(1.,1.,115.,true);
        check(d.spray.burn_kg_s==0. && d.spray.flash_kg==0.,"submerged fragment flash");
    }
    set_physics_hz(120);
}

void wing_collision_fuel(){
    Terrain terrain("data/terrain/strait.acd");
    // A fighter tears most of the aft body open, and whether the rest lets go
    // hangs on centimetres: 4 of 40 offsets 5 cm apart. Check the ledgers
    // there, and that what holds is not overloaded. A second airliner leaves
    // no doubt. It takes the aft body off at each of 12 offsets over 2 m.
    // Preserve the original loaded crossing mass (5350 + 1800 kg) and the
    // empty reference. A separate run at the same percentage now carries
    // less mass. Check the ledgers and remaining support in both trials.
    struct Load { double fraction; std::optional<double> peer_kg; const char* peer="J-7G"; };
    for(const auto& load:{Load{.75,1800.},Load{0.,0.},Load{.75,std::nullopt},Load{.75,8000.,"B737-800"}}){
        const bool heavy=std::string_view(load.peer)!="J-7G";
        const double fuel=load.fraction;
        int together=0;
        for(double offset:heavy?std::vector{-8.,-7.5,-6.3}:std::vector{-5.6,-4.8,-4.6}){
            Mission m;m.aircraft="B737-800";m.fuel=fuel;m.assist=false;m.physics_hz=480;
            m.loadout=3;m.weather=Weather::clear;
            // In still air. The wakes of the two wings move the jet by 6 mm
            // before it strikes, which is enough to change a marginal case.
            m.wing_wakes=false;
            auto& t=m.test;t.kind=TestConditions::Kind::flight;
            t.height=1250.;t.speed=130.;t.sink=0.;t.pitch=1.;t.crossing=true;
            t.offset=offset;
            t.peer=TestConditions::Peer{load.peer,176.,0.,90.,0.,1.,.675};
            t.peer_fuel_kg=load.peer_kg;
            World w("data/fdm",terrain,m);
            const auto& a=w.at(0);
            const double peer_fuel=load.peer_kg.value_or(fuel*w.at(1).spec.fuel_capacity_kg);
            check(std::abs(w.at(1).flight.fuel_kg-peer_fuel)<.005,"crossing peer fuel");
            const auto initial=a.flight.fuel_kg;
            double debit=0.,released=0.,peak=0.;
            double electric_error=0.,fluid_error=0.,volume_error=0.;
            unsigned observed=0;
            for(int i=0;i<540;++i){
                const auto& s=a.systems.state();
                const auto battery=s.electrical.stored_j;
                const auto storage=s.hydraulics.stored_j;
                const auto reserve=s.reserve_l;
                w.step();
                if(s.supply_samples>1 && a.end!=End::shattered){
                    const auto& e=s.electrical;
                    const auto& h=s.hydraulics;
                    const double power=e.generator_w-e.load_w-e.cell_heat_w-e.feeder_heat_w-e.fault_heat_w;
                    electric_error=std::max(electric_error,std::abs(e.stored_j-battery-power*w.step_dt));
                    for(int j=0;j<2;++j){
                        const double net=h.pump_w[j]-h.actuator_w[j]-h.return_w[j];
                        const double litres=s.pump_l_s[j]-h.actuator_l_s[j]-h.return_l_s[j];
                        fluid_error=std::max(fluid_error,std::abs(h.stored_j[j]-storage[j]-net*w.step_dt));
                        volume_error=std::max(volume_error,std::abs(s.reserve_l[j]-reserve[j]-litres*w.step_dt));
                    }
                    ++observed;
                }
                for(int k=0;k<3;k++)debit+=a.systems.state().tanks[k].outflow_kg_s*fixed_dt;
                const auto& wing=a.structure.part(WingL);
                peak=std::max(peak,wing.burn_kg_s);
                released=std::max(released,a.fuel_released_kg);
            }
            std::cout<<"subdivided supply steps "<<observed<<" errors "<<electric_error<<" J / "<<fluid_error
                     <<" J / "<<volume_error<<" L\n";
            check(observed>0 && electric_error<1.e-5 && fluid_error<1.e-5 && volume_error<1.e-8,
                  "last substep was published as the entire accessory balance");
            bool flash=false;
            for(const auto& e:w.history)if(e.actor==0 && e.name=="fuel_flash"){
                flash|=e.part==RootL || e.part==WingL;
                check(heavy || e.part==RootL || e.part==WingL || e.part==MotorL,"flash on wrong side");
                // A part that has left took its account with it.
                check(a.structure.part(e.part).detached || a.structure.part(e.part).burned_kg>=e.value,"event lacked a burning source");
                check(e.value>0. && e.source_energy>0. &&
                    std::abs(e.source_energy-e.value*jet_fuel_heat_j_kg)<.001,"invalid fuel flash energy");
            }
            check((debit>0.)==(fuel>0.) && flash==(fuel>0.),"wrong wet-wing response");
            // Inspect separation in space. The winglet can occult the tail
            // break in a chase camera for several tenths of a second.
            const auto after=std::find_if(w.debris.begin(),w.debris.end(),[](const Debris& d){
                return d.owner==0 && d.part==Tail && d.cluster.empty();
            });
            check(debit<=released+.001 && released<=initial+.005,"overdrawn wing fuel");
            check(a.flight.fuel_kg+debit<=initial+.005,"lost mass debit");
            check((after!=w.debris.end())==a.structure.part(Tail).detached,"aft body lost from the count");
            const auto& tail=a.structure.part(Tail);
            std::cout<<"crossing peer "<<peer_fuel<<" kg fuel, offset "<<offset<<" m, tail detached "
                     <<tail.detached<<", stress "<<tail.stress<<", integrity "<<tail.integrity()<<'\n';
            if(heavy)check(tail.detached,"another airliner left the aft body attached");
            if(!tail.detached)check(tail.stress<1. && tail.integrity()>0.,"aft body held without remaining support");
            if(!tail.detached)continue;
            check(w.at(1).structure.part(Nose).detached,"crossing nose retained");
            const Vec predicted=a.frame().world(after->source_center);
            check((Vec::between(a.geo(),after->pos)-predicted).length()>.15,"aft part follows parent pose");
            int carried=0;
            for(const auto& loose:w.debris)if(loose.carrier==after->serial){
                const auto offset=loose.source_center-loose.removed_center-after->source_center+after->removed_center;
                const Frame basis(-after->attitude.y/radians,after->attitude.x/radians,-after->attitude.z/radians);
                const double drift=(Vec::between(after->pos,loose.pos)-basis.world(offset)).length();
                check(loose.joint_load>0. && !loose.fasteners.empty(),"detached member carried without a joint");
                // Three bearings fix the member on the piece that carries it.
                // On one or two it may turn about them, but not leave them.
                if(loose.fasteners.size()>2)check(drift<.12,"detached fin drifts off bearing");
                const Frame own(-loose.attitude.y/radians,loose.attitude.x/radians,-loose.attitude.z/radians);
                for(const auto& pad:loose.fasteners){
                    const Vec gap=own.world(pad.anchor-loose.source_center-loose.removed_center)-
                        Vec::between(loose.pos,after->pos)-
                        basis.world(pad.anchor-after->source_center-after->removed_center+pad.set);
                    check(gap.length()<pad.limit/pad.stiffness+.02,"bearing of a carried member pulled apart");
                }
                ++carried;
            }
            together+=carried;
            std::cout<<"independent aft body, attached members "<<carried<<'\n';
            std::cout<<"wing collision, fuel "<<fuel<<" escaped "<<released<<" burning peak "<<peak<<'\n';
        }
        if(heavy)check(together>0,"intact empennage attachments all released");
    }
    set_physics_hz(120);
}

void surface_work(){
    for(auto model:{"J-7G","MiG-29A","B737-800"}){
        Structure test(airframe(model));
        const auto& body=test.part(Keel);
        const auto mass=body.mass;
        auto spot=body.center+Vec{body.half.x,0.,0.};
        test.crush(Keel,spot,{},.16,0.);
        check(body.mass==mass && !body.opened_m2,"unloaded sheet failed");
        double shed=0.,last=0.,work=0.;
        for(int i=0;i<5;++i){
            test.crush(Keel,spot,{},.16,3200.);
            for(auto& chip:test.take_skin()){
                shed+=chip.mass;
                work+=chip.work;
            }
            check(work<=3200.*(i+1) && std::abs(body.mass+shed-mass)<1.e-6,"surface budget");
            check(body.opened_m2>=last && body.opened_m2<=.080425,"double removal through a hole");
            last=body.opened_m2;
        }
        check(test.missing(Keel)>0. && body.plastic_loss>0. && !test.volume(Keel).lost &&
              !body.detached && test.integrity()<1.,"thin sheet cannot fail independently of frame");
        std::array<float,64*64*4> data{};
        test.field(data.data(),steady());
        const auto* cut=data.data()+4*(36*64+50);
        check(std::abs(cut[0]-spot.x)<1.e-5 && cut[3]>0. && cut[3]<=.160001,"missing surface in replay");
        auto original=body.opened_m2;
        test.crush(Keel,spot-Vec{2.*body.half.x,0.,0.},{},.16,3200.);
        check(body.opened_m2>original,"new site inherited opposite opening");
    }
}
void t_tail_cut(){
    for(auto id:{"Trident-1E","Tu-154"}){
        Structure model(airframe(id));
        const auto& tail=model.part(Tail);
        const double work=tail.mass*section_material(model.spec(),Tail).specific_work()/MaterialGrid::size;
        // Remove the forward frames of the aft barrel. Both horizontal
        // stabilizers are bolted to the fin, outside the crushed station.
        for(double x:{.5,1.5,2.5})for(int j=0;j<4;++j)for(int k=0;k<4;++k){
            const auto site=MaterialGrid::point(tail,x,j+.5,k+.5);
            model.crush(Tail,site,{},.04,work);
        }
        bool fin=false;
        int panels=0;
        for(const auto& piece:model.take_detached()){
            if(piece.part==FinL)fin=true;
            if(piece.part!=StabL && piece.part!=StabR)continue;
            check(fin && !piece.retained.empty(),"T-tail lost intact fin attachments before carrier release");
            ++panels;
        }
        check(panels==2,"missing T-tail stabilizers after a barrel cut");
    }
}

void volume_cut(){
    const auto& spec=airframe("F-20");
    auto f=steady();
    Structure model(spec),model2(spec);
    const auto& nose=model.part(Nose);
    const double mass=nose.mass;
    const Vec site=nose.center+Vec{0.,.53*nose.half.y,-.49*nose.half.z};
    const Vec other=nose.center+Vec{0.,-.53*nose.half.y,.43*nose.half.z};
    const double work=section_material(spec,Nose).specific_work()*mass*.037;
    model.crush(Nose,site,{12.,-15.,42.},.21,work);
    model2.crush(Nose,other,{12.,-15.,42.},.21,work);
    const auto& one=model.volume(Nose);
    const auto& two=model2.volume(Nose);
    check(one.lost>0 && two.lost>0 && one.strain!=two.strain,"material fracture snapped to a preset station");
    check(one.strain[MaterialGrid::at(nose,site)]>=1 && one.strain[MaterialGrid::at(nose,other)]<1,"crack was not local");
    double sum=nose.mass;
    for(const auto& loss:model.take_skin())sum+=loss.mass;
    check(std::abs(sum-mass)<1.e-5 && !nose.detached,"solid loss mass accounting");
    const auto cells=collision_skin(model,f,0.);
    int patches=0;
    for(auto& c:cells)if(c.bounds.part==Nose)++patches;
    std::cout<<"fracture cells "<<one.lost<<" / "<<two.lost<<" collision patches "<<patches<<'\n';
    check(patches>0,"intact material vanished from narrow phase");
    std::array<float,64*64*4> snapshot{};
    model.field(snapshot.data(),f);
    for(int i=0;i<192;++i){
        const int packed=int(snapshot[(Nose*64+52+i/16)*4+(i/4)%4]);
        check((((packed>>(4*(i%4)))&15)==15)==(one.strain[i]>=1),"renderer/solver fracture disagreement");
    }
    for(int i=0;i<64;i++)model.update(f,{},{});
    check(std::isfinite(model.max_strain(Nose)),"nonfinite elements");
}

void unsupported_tank(){
    // A small connected patch at the edge of a rectangular test shell.
    // Changing just the reservoir position restores the supporting path.
    PartState shell;
    shell.active=true;shell.half={1.,1.,3.};shell.mass=40.;
    MaterialGrid grid;
    grid.strain.fill(1.f);
    grid.lost=MaterialGrid::size;
    for(int i:{5,6})for(int j:{1,2}){
        grid.strain[MaterialGrid::index(i,3,j)]=0.f;
        --grid.lost;
    }
    const Vec centre{.75,0.,0.},half{.25,.5,.5};
    const FuelCell unit{Keel,{-.1,0.,0.},{.18,.24,.36},63};
    for(double fuel:{4.,400.})for(double sign:{-1.,1.}){
        const double total=fuel+shell.mass;
        const auto cg=(centre*shell.mass+unit.center*fuel)/total;
        const auto dry=Motion::box_tensor(shell.mass,half);
        const auto inertia=dry+Motion::box_tensor(3.*shell.mass*fuel/total,centre-unit.center);
        Motion original{{26.,119.,1200.},Frame(73.,4.,-21.),{134.,1.,-12.},
                        Vec{.37,-.8,1.1}*sign,inertia,total,cg};
        auto body=original;
        auto supported=unit;
        supported.center.x=.61;
        check(!empty_unbacked_tank(body,shell,grid,{&supported,1},supported.center,fuel,{},0),
              "supported tank emptied with a damaged shell");
        Debris plate{0,Keel,{},{},{},{}};
        plate.cluster.push_back({MaterialGrid::index(5,1,1),{},{},1.,1.});
        check(!empty_unbacked_tank(body,shell,grid,{&unit,1},unit.center,fuel,{&plate,1},0),
              "ignored supporting material in an independent island");
        check(body.mass==total && body.velocity.x==original.velocity.x,"retained branch changed motion");
        const auto liquid=empty_unbacked_tank(body,shell,grid,{&unit,1},unit.center,fuel,{},0);
        check(liquid && body.mass==shell.mass && (body.mass_center-centre).length()<1.e-12 &&
              (body.inertia-dry).length()<1.e-10,"wrong free shell geometry");
        check((body.velocity*body.mass+*liquid*fuel-original.velocity*total).length()<1.e-8,
              "liquid separation lost linear momentum");
        const auto angular=[](const Motion& m){
            return m.basis.world({m.omega.x*m.inertia.x,m.omega.y*m.inertia.y,m.omega.z*m.inertia.z});
        };
        const auto delta=angular(body)+body.basis.world(centre-cg).cross(body.velocity*body.mass)+
            body.basis.world(unit.center-cg).cross(*liquid*fuel)-angular(original);
        check(delta.length()<1.e-8 && std::abs(body.kinetic_energy()+.5*fuel*liquid->squared()-
              original.kinetic_energy())<1.e-7,"unforced transfer changed spin or energy");
        // A whole-aircraft centroid estimate does not locate the last
        // remaining patch. Reconstruct it from the actual material.
        auto coarse=original;
        coarse.mass_center={0.,.41,-1.5};
        check(empty_unbacked_tank(coarse,shell,grid,{&unit,1},unit.center,fuel,{},0).has_value() &&
              (coarse.mass_center-centre).length()<1.e-12,"orphan CG left the surviving material");
    }
}

void centre_gap(){
    unsupported_tank();
    Structure model(airframe("J-7G"));
    const auto& part=model.part(Keel);
    const auto kg=part.mass;
    // Remove a complete slice between the two reference rings. Neither
    // ring can keep the opposite half connected through this opening.
    for(int j=0;j<4;j++)for(int k=0;k<4;k++){
        const auto at=MaterialGrid::point(part,5.5,j+.5,k+.5);
        model.crush(Keel,at,{},.043,5.e5);
    }
    std::array<bool,MaterialGrid::size> present{};
    for(int i=0;i<MaterialGrid::size;i++)present[i]=model.volume(Keel).strain[i]<1.f;
    const auto group=components<4,4,12>(present);
    int carriers=0;
    for(int i=0;i<MaterialGrid::size;i++)if(group[i]==i)++carriers;
    check(carriers==1 && !present[5*16] && present[11*16],"separate keel segments retained by two anchors");
    double total=part.mass,released=0.;
    for(const auto& chip:model.take_skin())if(chip.part==Keel){
        total+=chip.mass;
        if(chip.island>=0)released+=chip.mass;
    }
    check(released>.30*kg && std::abs(total-kg)<1.e-5,"central shear did not conserve the detached sheet");
}

void torn_wing() {
    const auto& spec=airframe("F-20");
    auto f=steady();f.alpha_deg=6.;
    auto solve=[&](bool cut,int side) {
        Structure frame(spec);
        if(cut){
            const auto& plan=spec.plan;
            const auto& tip=plan.ribs[plan.count-1];
            const double r=std::lerp(plan.ribs[plan.division].span,tip.span,.57);
            const auto rib=plan.at(r);
            for(int j=0;j<12;j++){
                auto where=rib.point(side,(j+.5)/12.);
                frame.crush(WingL+side,where,{0.,0.,1.},.114,43000.);
            }
            for(int j=0;j<12;j++)check(frame.wing_state(side).hole(49,j),"floating wingtip across a cut");
            check(frame.missing(WingL+side)>.07,"lost skin did not change mass");
        }
        frame.update(f,{},{});
        Actuators out;out.aero=frame.effects().aero;
        frame.aerodynamics(f,{},{},out,{},0.);
        return out.aero;
    };
    const auto healthy=solve(false,0),left=solve(true,0),right=solve(true,1);
    std::cout<<"wing lift "<<healthy.lift<<" -> "<<right.lift<<" roll "<<left.roll_bias<<" / "<<right.roll_bias<<"\n";
    check(right.lift<healthy.lift-.01 && right.drag>healthy.drag && left.roll_bias*right.roll_bias<0.,
          "wing loss did not produce asymmetric lift, roll and drag");
}

void recovered_airloads(){
    const auto& spec=airframe("F-15C");
    for(double beta:{-15.,0.,15.}){
        auto f=steady();
        f.aero_force={-1800.*beta,138000.,9800.};
        f.aero_normal_n=f.aero_force.y;
        f.aero_pitch_nm=-2100.;f.aero_yaw_nm=2400.*beta;f.aero_roll_nm=8200.;
        f.beta_deg=beta;
        Structure frame(spec);
        SystemsState sys;sys.hydraulic={1.,1.};
        ElasticAirframe elastic(spec);
        Actuators cmd;
        frame.aerodynamics(f,sys,{},cmd,{},0.);
        elastic.step(f,cmd);
        frame.update(f,sys,elastic.state());
        Vec force{},moment{};
        for(const auto& p:frame.parts()){
            force+=p.air_force;moment+=p.center.cross(p.air_force)+p.air_moment;
        }
        check((force-f.aero_force).length()<1.e-5,"aerodynamic force allocated twice");
        check((moment-Vec{f.aero_pitch_nm,-f.aero_yaw_nm,-f.aero_roll_nm}).length()<1.e-5,"body pressure moment balance");
        check(std::abs(frame.part(Keel).air_force.y)>1000.,"centrebody carried no load");
        for(int id:{FinL,FinR}){
            const double force=frame.part(id).air_force.x;
            check(beta?force*beta<0.:std::abs(force)<.01,"fin pressure does not follow slip");
        }
    }
    const int save=physics_hz;
    // A pure pressure couple must survive the free-body path with its
    // sign intact, even at zero net acceleration. The opposite wing is
    // held at the same initial state and must not see a duplicate load.
    for(double direction:{-1.,1.}){
        auto f=steady();
        f.nz=0.;f.acceleration={};f.angular_accel={};
        f.p_rad_s=f.q_rad_s=f.r_rad_s=0.;
        Structure hull(spec);
        ElasticAirframe modes(spec);
        Structure::AirLoads flow;
        flow.moment[WingL]={direction*3500.,0.,-direction*52000.};
        hull.residual(f,{},flow,&modes);
        const auto& wing=modes.state().wing;
        check(std::abs(wing[0].root_moment_nm-direction*52000.)<1.e-6 &&
              std::abs(wing[0].torsion_nm-direction*3500.)<1.e-6 &&
              std::abs(wing[1].root_moment_nm)<1.e-6,"free-flight spar cut lost the pressure couple");
    }
    for(double offset:{-.425,.425}){
        auto f=steady();
        f.mass_center={offset,-.12,1.861};f.r_rad_s=4.1;
        f.angular_accel={.3,1.2,-.8};
        Structure hull(spec);
        hull.residual(f,{},{});
        const Vec omega{0.,-f.r_rad_s,0.};
        for(int id:{FinL,FinR}){
            const auto& fin=hull.part(id);
            const auto r=fin.center-f.mass_center;
            const auto acceleration=omega.cross(omega.cross(r))+f.angular_accel.cross(r)+Vec{0.,gravity,0.};
            check((fin.applied_load+acceleration*fin.mass).length()<1.e-6,
                  "rotating load did not follow the actual mass centre and angular acceleration");
        }
    }
    // Yaw rate at which a part lets go, found at 720 Hz. The body turns from
    // the start, or its rate grows by 30 rad/s2 and is then held for a second,
    // or the rate is thrown on to a body at rest after the first 25 ms.
    // The rate follows from the sections, so no number is written down here.
    enum class Onset { standing,ramp,thrown };
    const auto release=[&](int part,double spin,Onset how,int hz,Structure& hull){
        const bool sudden=how==Onset::standing;
        set_physics_hz(hz);
        auto f=steady();
        if(!sudden)f.mass_kg=spec.dry_mass+.5*spec.fuel_capacity_kg;
        Structure::AirLoads flow;
        const double onset=how==Onset::ramp?std::abs(spin)/30.:how==Onset::thrown?.025:0.;
        double when=-9.,worn=0.;
        for(int i=0;i<int(hz*(onset+(sudden?.5:1.)));++i){
            f.r_rad_s=sudden?spin:how==Onset::thrown?(i>=hz/40?spin:0.):
                std::copysign(std::min(std::abs(spin),30.*(i+1.)/hz),spin);
            hull.residual(f,{},flow);
            const auto& fin=hull.part(FinL);
            if(sudden && !i && !fin.detached)check(std::abs(fin.applied_load.x-fin.mass*spin*spin*(fin.center.x-f.mass_center.x))<1.e-6,
                "centripetal demand did not follow the mass centre");
            // Past the loading transient the demand is constant. No
            // turning point may be left to count at any tie.
            if(sudden && i+1==hz/8)worn=hull.cycle_damage(Tail);
            if(sudden && i+1==hz*3/8)check(hull.cycle_damage(Tail)-worn<.001,"steady rotation counted as reversed fatigue cycles");
            if(hull.part(part).detached){when=(i+1.)/hz-onset;break;}
        }
        return when;
    };
    const auto onset=[&](int part,Onset how){
        double held=0.,gone=60.;
        for(int i=0;i<9;++i){
            const double spin=.5*(held+gone);
            Structure hull(spec);
            (release(part,spin,how,720,hull)>-9.?gone:held)=spin;
        }
        return gone;
    };
    // The fin goes with the aft body. A nose that parts first relieves it.
    const double torn=onset(FinL,Onset::standing);
    std::cout<<"aft body lets go at "<<torn<<" rad/s\n";
    check(torn<60.,"no yaw rate parts the aft body");
    for(const double share:{0.,.45,.85,1.12,-1.12,1.25}){
        double first=-1.;
        // 540 Hz is the live clock and no divisor of the lattice interval.
        for(int hz:{120,480,540,720}){
            Structure hull(spec);
            const double when=release(FinL,share*torn,Onset::standing,hz,hull);
            std::cout<<"residual yaw "<<share*torn<<" rad/s at "<<hz<<" Hz, release "<<when<<" s\n";
            check((when>-9.)==(std::abs(share)>1.),"rotation load lost on residual body");
            if(first>0.)check(std::abs(when-first)<=1./120.,"rotation separation diverged between clocks");
            if(hz==120)first=when;
        }
    }
    // A demand beyond the yield load parts the joint as fast as the inertia
    // beyond it allows. One below it holds. A slow creep in between was the
    // substep length of the solver, not a property of the metal.
    const double held=onset(Nose,Onset::ramp);
    for(const double share:{.96,1.05})for(int hz:{120,540}){
        Structure hull(spec);
        const double when=release(Nose,share*held,Onset::ramp,hz,hull);
        std::cout<<"held yaw "<<share*held<<" rad/s at "<<hz<<" Hz, nose release "<<when<<" s after the ramp\n";
        check(share>1.?when>-9. && when<.1:when<=-9.,"held load crept instead of holding or parting");
    }
    // A load applied at once swings to twice its steady value at most, and
    // the pull of a rotation grows with the square of its rate. Ductile metal
    // takes up that swing, so that the steady strength decides in the end.
    const double struck=onset(Nose,Onset::thrown);
    std::cout<<"nose holds "<<held<<" rad/s reached slowly and "<<struck<<" rad/s thrown on at rest\n";
    check(struck<held*1.02 && struck>held/std::sqrt(2.)*.97,"sudden rotation exceeded the swing of an elastic body");
    // Crossing into the short substeps of a fast roll changes no force. The
    // stretch left by a long substep once read as up to four times the
    // stress, and bent wing roots at 60% of the limit load.
    for(const char* id:{"J-12","Lightning-F6","F-15C","B737-800"}){
        const auto& craft=airframe(id);
        std::array<double,2> settled{};
        for(int k=0;k<2;++k){
            const int hz=k?540:120;
            set_physics_hz(hz);
            Structure hull(craft);
            ElasticAirframe flex(craft);
            FlightState f;
            f.fuel_kg=.5*craft.fuel_capacity_kg;
            f.mass_kg=craft.dry_mass+f.fuel_kg;
            f.tanks_kg=fuel_load(craft,f.fuel_kg);
            f.nz=.6*craft.limit_g;
            f.aero_normal_n=f.nz*f.mass_kg*gravity;
            f.qbar_pa=16000.;f.tas_mps=200.;f.altitude_m=f.agl_m=4000.;
            const double top=1.3*std::sqrt(craft.limit_g*gravity/(.5*std::max(craft.span_m,craft.length_m)));
            double last=0.,rise=0.;
            for(int i=0;i<hz*3;++i){
                const double t=(i+1.)/hz;
                f.p_rad_s=top*std::clamp(t-.5,0.,1.);
                flex.step(f,{});
                hull.update(f,{},flex.state());
                const double now=std::max(hull.part(RootL).stress,hull.part(RootR).stress);
                if(t>.5)rise=std::max(rise,now-last);
                last=now;
            }
            settled[k]=last;
            std::cout<<"roll onset "<<id<<" at "<<hz<<" Hz, largest rise "<<rise<<", settled "<<last<<'\n';
            check(rise<.05 && !hull.part(RootL).bent && !hull.part(RootR).bent,"change of substep loaded the wing roots");
        }
        check(std::abs(settled[0]-settled[1])<.02,"root stress depends on the flight clock");
    }
    // The energy of a blow has to end in the metal, not in the time
    // integration. At 480 Hz a quarter of it did plastic work. The blow is
    // strong enough to break ties of the root. A weaker one is answered
    // within the elastic range, and its energy ends in damping.
    for(const char* id:{"F-20","F-15C","B737-800"}){
        const auto& craft=airframe(id);
        std::array<double,2> health{};
        for(int k=0;k<2;++k){
            const int hz=k?540:120;
            set_physics_hz(hz);
            Structure hull(craft);
            ElasticAirframe flex(craft);
            FlightState f;
            f.fuel_kg=.5*craft.fuel_capacity_kg;
            f.mass_kg=craft.dry_mass+f.fuel_kg;
            f.tanks_kg=fuel_load(craft,f.fuel_kg);
            f.nz=1.;f.aero_normal_n=f.mass_kg*gravity;
            f.qbar_pa=16000.;f.tas_mps=200.;f.altitude_m=f.agl_m=4000.;
            for(int i=0;i<hz/2;++i){flex.step(f,{});hull.update(f,{},flex.state());}
            const auto& root=hull.part(RootR);
            hull.hit(RootR,{root.center+root.half*.45,{-.41,-.74,.38},1.,false,.71*root.half.length()});
            const double given=hull.lattice_motion();
            for(int i=0;i<hz/2;++i){flex.step(f,{});hull.update(f,{},flex.state());}
            double work=0.;
            for(int id=0;id<part_count;++id)work+=hull.plastic_work(id);
            const double share=work/given;
            health[k]=hull.section_health(RootR);
            std::cout<<"root blow "<<id<<" at "<<hz<<" Hz, "<<given<<" J, plastic share "<<share
                     <<", health "<<health[k]<<'\n';
            check(share>.55 && share<1.,"energy of a blow vanished in the integration");
        }
        check(std::abs(health[0]-health[1])<.05,"damage from one blow depends on the flight clock");
    }
    set_physics_hz(save);
    for(bool ignition:{false,true}){
        Structure frame(spec);
        auto f=steady();
        frame.breach_fuel(Keel,{},.5,ignition?.86:0.);
        for(int i=0;i<40;++i)frame.update(f,{},{});
        check((frame.part(Keel).fire>.001)==ignition,"fuel leaked without heat or ignition failed");
    }
    auto start=mig();Systems hardware(start);auto controls=Systems::initial(start);
    controls.elevator_trim=.6;controls.aileron_trim=-.3;controls.rudder_trim=.25;
    hardware.update(steady(),controls,{});
    const Vec column=hardware.state().column;
    check(column.x<0. && column.y>0. && column.z>0.,"manual trim did not move cockpit controls");
    check(hardware.state().trim_hat.x<0. && hardware.state().trim_hat.y>0.,"trim switch direction");
    for(int i=0;i<int(std::round(1./fixed_dt));++i)hardware.update(steady(),controls,{});
    check(hardware.state().trim_hat.squared()<1.e-6 &&
          (hardware.state().column-column).squared()<1.e-8,"trim setting followed the returning hat");
    controls.elevator_trim=controls.aileron_trim=controls.rudder_trim=0.;
    hardware.update(steady(),controls,{});
    check(hardware.state().column.squared()<1.e-8,"neutral trim did not restore controls");
    const auto& liner=airframe("B737-800");
    ElasticAirframe wet( liner ),dry( liner );
    auto f=steady();f.nz=1.;f.aero_normal_n=585000.;
    f.tanks_kg={4400.,4400.,3200.};
    for(int i=0;i<300;++i){
        wet.step(f,{});
        auto empty=f;empty.tanks_kg={};dry.step(empty,{});
    }
    check(wet.state().wing[0].root_moment_nm<dry.state().wing[0].root_moment_nm &&
        wet.state().wing[0].bend_m<dry.state().wing[0].bend_m,"wing tank inertia relief");
}
void cabin_check(){
    for(int hz:{30,120,540}){
        for(const auto* name:{"F-CK-1A","F-20","MiG-29A","J-7G","J-10A","J-12","F-15C","J-8I",
                "F-5A","Lightning-F6","Mirage-2000-5","Su-15TM","B-52H","H-6N","An-22",
                "B737-800","A340-313","Trident-1E","Tu-154"}){
            const auto& a=airframe(name);
            PassengerCabin chamber;
            chamber.volume=a.pressure_volume_m3;
            chamber.pilot_bay=a.role==Role::fighter;
            chamber.passenger_masks=a.role==Role::liner;
            check(chamber.volume>.5,"unmeasured pressure compartment");
            const double h=1./hz,ambient=28500.,rt=287.05*293.;
            const double supply=chamber.pilot_bay?.045:.52;
            const double sealed_pressure=chamber.target_pa(ambient);
            chamber.pressure_pa=sealed_pressure;
            auto step=[&](double air,double cut,double bleed){
                const double before=chamber.pressure_pa;
                chamber.integrate(air,cut,bleed,{0.,gravity,0.},h);
                const double mass=(chamber.pressure_pa-before)*chamber.volume/rt;
                const double flow=h*(chamber.inlet_kg_s+chamber.relief_kg_s-chamber.outlet_kg_s);
                check(std::abs(mass-flow)<1.e-9 && chamber.pressure_pa>=air,"cabin mass or inward relief");
                check(chamber.inlet_kg_s<=bleed && chamber.outlet_kg_s>=0.,"bleed capacity");
            };
            for(int j=0;j<hz;++j)step(ambient,0.,supply);
            check(std::abs(chamber.pressure_pa-sealed_pressure)<.5,"normal seals lost pressure");
            if(chamber.pilot_bay)check(sealed_pressure<=ambient+30000.,"pilot bay overpressure");
            for(int j=0;j<hz*3;++j)step(ambient,.68,0.);
            check(chamber.pressure_pa<sealed_pressure*.96,"no decompression through lost panel");
            if(chamber.pilot_bay)check(!chamber.released,"passenger oxygen doors in single-seat fighter");
            step(93000.,0.,0.);
            check(chamber.relief_kg_s>0.,"descent relief valve failure");
        }
    }
    PassengerCabin sealed,breached,low;
    for(auto cabin:{&sealed,&breached,&low}){
        cabin->pressure_pa=75000.;cabin->volume=255.;
    }
    for(int i=0;i<live_physics_hz*4;i++){
        const auto h=1./live_physics_hz;
        sealed.integrate(28500.,0.,.94,{0,gravity,0},h);
        breached.integrate(28500.,1.,.94,{0,gravity,0},h);
        low.integrate(85200.,1.,.94,{0,gravity,0},h);
    }
    check(!sealed.released && !low.released && low.pressure_pa>=85200.,"cabin pressure false trip");
    check(breached.released && breached.drop.y<-.57 && breached.pressure_pa>=28500.,"open ceiling did not release masks");
    breached.integrate(98000.,0.,1.,{},1./live_physics_hz);
    check(breached.released && breached.drop.length()<=.58001,"oxygen door reset or cord overstretch");
}

void rudder_cycles(){
    auto sweep=[](double q, bool reverse) {
        Structure frame(airframe("F-20"));
        auto f=steady();f.qbar_pa=q;
        SystemsState sys;sys.hydraulic={1.,1.};
        double peak=0.;
        for(int i=0;i<360 && !frame.part(FinL).detached;++i){
            Actuators input;
            input.yaw=reverse && (i/48)%2?-1.:1.;
            f.beta_deg=6.*input.yaw;
            f.r_rad_s=-.21*input.yaw;
            frame.aerodynamics(f,sys,{},input,{},0.);
            frame.update(f,sys,{});
            peak=std::max(peak,std::abs(frame.part(FinL).applied_load.x));
        }
        std::cout<<"tail "<<q<<" Pa reverse "<<reverse<<" force "<<peak<<" cycles "<<frame.cycle_damage(FinL)
                 <<" fatigue "<<frame.part(FinL).fatigue<<" detached "<<frame.part(FinL).detached<<"\n";
        return std::pair{frame.part(FinL).detached,frame.cycle_damage(FinL)};
    };
    const auto gentle=sweep(4900.,true),steady=sweep(28300.,false),cycle=sweep(28300.,true),extreme=sweep(181000.,true);
    check(!gentle.first && !steady.first,"ordinary pedal load tore off vertical tail");
    check(cycle.first || cycle.second>steady.second,"no reversal fatigue");
    check(extreme.first,"exceptional side load did not separate tail");
}
void pilot_injury(){
    Physiology p;
    p.tolerance=0.;
    for(int i=0;i<360;++i)p.update(21.);
    check(p.condition()==0 && p.peak_positive==21. && p.authority()==1.,"disabled G response");
    p.trauma(135.);
    check(p.condition()==1 && p.authority()>.0 && p.authority()<.95,"injury failed to restrict control");
    p.trauma(187.);
    p.update(1.);
    check(p.condition()==2 && p.authority()==0.,"impact unconsciousness");
    p.trauma(121.);
    p.exposure_step(0.,0.);p.update(1.);
    check(p.condition()==3 && p.authority()==0.,"G option resurrected lost crew");
    // No harm to the body leaves the response to load factor alone.
    Physiology safe,plain;
    safe.vulnerable=false;
    safe.trauma(900.);safe.wound(9000.);
    for(int i=0;i<35*physics_hz;++i)safe.exposure_step(1.,1.);
    check(safe.injury==0. && safe.hypoxia==0. && safe.condition()==0,"protected crew was hurt");
    for(int i=0;i<20*physics_hz;++i){safe.update(9.);plain.update(9.);}
    check(plain.incapacitated && safe.incapacitated && safe.blackout==plain.blackout && !safe.dead,
          "injury option changed the G response");
    Physiology wet;
    wet.tolerance=0.;
    for(int i=0;i<35*physics_hz;++i){wet.exposure_step(1.,0.);wet.update(1.);}
    check(wet.condition()==3,"submersion ignored when tolerance disabled");
}
void seat_load_path(){
    Mission cfg;cfg.aircraft="J-8I";cfg.assist=false;
    Start initial;initial.aircraft=cfg.aircraft;
    auto rig=std::make_unique<AircraftSlot>(0,0,Control::pilot,"data/fdm",initial,cfg);
    const auto& bay=rig->structure.part(Nose);
    const auto seat=rig->spec.eye+Vec{0.,-.37,.045};
    const auto tip=bay.center-Vec{0.,0.,bay.half.z};
    const auto patch=seat+Vec{.21,0.,-.18};
    const auto work=bay.mass*gravity*18.;
    auto observe=[&](Vec point,Vec load,double energy,int steps,bool released=false){
        auto& p=rig->structure.pilot();
        p={};p.tolerance=0.;
        rig->escape.launched=released;
        const auto before=rig->contact_energy;
        for(int i=0;i<steps;++i)rig->absorb(Nose,point,load/double(steps),energy/steps);
        check(std::abs(rig->contact_energy-before-energy)<1.e-7,"seat response counted more airframe work");
        p.update(1.);
        return p;
    };
    const auto distant=observe(tip,{1.,0.,0.},work,1);
    const auto direct=observe(patch,seat-patch,work,1);
    const auto shear=observe(patch,{0.,1.,0.},work,1);
    const auto split=observe(patch,seat-patch,work,8);
    const auto blocked=observe(patch,seat-patch,work*4.,1);
    const auto gone=observe(patch,seat-patch,work*4.,1,true);
    check(distant.condition()==0 && distant.authority()==1.,"a remote nose graze disabled the seat");
    check(direct.condition()==1 && direct.authority()<shear.authority(),"seat impulse ignored direction");
    check(std::abs(split.authority()-direct.authority())<1.e-10,"splitting a seat load changed control");
    check(blocked.incapacitated && blocked.authority()==0.,"lost support retained full control");
    check(gone.condition()==0 && gone.shock==0.,"released seat received a later carrier shock");
    rig->escape.launched=false;
    rig->structure.crush(Nose,patch,seat-patch,.18,.18*work);
    const auto exposed=observe(patch,seat-patch,work,1);
    check(!rig->structure.openings(Nose).empty() && exposed.shock>direct.shock*1.03,
          "removing the intervening wall did not change the response");
    cfg.aircraft=initial.aircraft="B737-800";
    auto cabin=std::make_unique<AircraftSlot>(0,0,Control::computer,"data/fdm",initial,cfg);
    // Aim each impulse inwards from the measured support position.
    // The old offset was measured from a fictitious centreline eye.
    check(cabin->seat_eye(0).x<0. && cabin->seat_eye(1).x>0.,"left/right seat locations");
    cabin->absorb(Nose,cabin->seat_eye(1)+Vec{.14,-.37,.045},{-1.,0.,0.},work);
    check(cabin->additional_crew[0].shock>cabin->structure.pilot().shock,
          "both seats measured an impact at the captain's station");
    auto opposite=std::make_unique<AircraftSlot>(0,0,Control::computer,"data/fdm",initial,cfg);
    opposite->absorb(Nose,opposite->seat_eye(0)+Vec{-.14,-.37,.045},{1.,0.,0.},work);
    check(opposite->additional_crew[0].shock<opposite->structure.pilot().shock,
          "both seats measured an impact at the copilot station");
    std::cout<<"seat response near/shear/tip/released "<<direct.authority()<<"/"
             <<shear.authority()<<"/"<<distant.authority()<<"/"<<gone.authority()<<"\n";
}
void escape_tests(){
    Terrain ground("data/terrain/strait.acd");
    for(const auto& model:{"MiG-29A","F-20","F-15C","J-7G","J-10A","J-8I","F-CK-1A"}){
        Mission cfg;cfg.aircraft=model;cfg.weather=Weather::clear;cfg.assist=false;
        for(int mode:{0,1,2}){
            cfg.scenario=mode==2?Scenario::runway:Scenario::free;
            World world("data/fdm",ground,cfg);
            if(mode==1){
                auto initial=world.at(0).initial;
                initial.roll_deg=180.;initial.pitch_deg=0.;initial.tas_mps=80.;
                initial.ground_m=ground.surface(initial.latitude_deg,initial.longitude_deg);
                initial.altitude_m=initial.ground_m+15.;initial.climb_mps=-1.;
                world.slots[0]=std::make_unique<AircraftSlot>(0,0,Control::pilot,"data/fdm",initial,cfg);
            }
            auto& p=world.at(0);
            world.command(0,"eject");world.command(0,"eject");
            check(p.escape.presses==1 && !p.escape.launched,"duplicate handle or immediate escape");
            if(mode!=1){
                world.advance(123);
                check(p.escape.presses==0,"handle did not reset");
            }else world.advance(2);
            for(int i=0;i<3;++i){world.command(0,"eject");world.advance(4);}
            const double mass=p.flight.mass_kg;
            world.advance(mode==1?264:700);
            auto& e=p.escape;
            std::cout<<model<<" escape case "<<mode<<" phase "<<int(e.phase)<<" peak "<<e.peak
                     <<" up "<<e.initial_up.y<<" alt "<<e.person.point.alt<<" load "<<e.opening_load<<" exit "<<e.launched<<" impact "<<e.touchdown<<"\n";
            check(e.launched,"did not launch");
            if(mode==0)check(e.separated && e.inflation>.98 && p.flight.mass_kg<mass-140.,"escape mass or parachute");
            if(mode==1)check(e.phase==EscapePhase::lost,"impossible inverted rescue");
            if(mode==2)check(e.phase!=EscapePhase::seated,"stopped seat did not respond");
        }
    }
}

void residual_propulsion(){
    const int prior=physics_hz;
    Terrain terrain("data/terrain/strait.acd");
    for(int hz:{120,540}){
        struct Trace {double impulse,used,yaw,speed;};
        auto sample=[&](bool left,bool right,double fuel=.75){
            Mission m;
            m.aircraft="B737-800";m.weather=Weather::clear;m.physics_hz=hz;m.fuel=fuel;
            m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;m.loadout=3;
            m.test={TestConditions::Kind::flight,2000.,150.,0.,0.,2.};
            m.test.power=.92;
            World w("data/fdm",terrain,m);
            auto& a=w.at(0);
            auto& f=a.flight;
            const auto initial=f;
            const auto datum=a.dynamics.state();
            const auto path=a.velocity().normalized();
            a.enter_wreck(End::wreck);
            a.commands.run[0]=left;a.commands.run[1]=right;
            double used=0.,impulse=0.;
            for(int j=0;j<hz/2;++j){
                w.step();
                const auto force=f.engines[0].thrust_n+f.engines[1].thrust_n;
                const auto burn=f.engines[0].fuel_kg_h+f.engines[1].fuel_kg_h;
                impulse+=force*fixed_dt;
                used+=burn*fixed_dt/3600.;
                check(std::abs(initial.fuel_kg-f.fuel_kg-used)<1.e-6 &&
                      std::abs(initial.mass_kg-f.mass_kg-used)<1.e-6,"free-body engine debit");
                // Forces are sampled in the rotating body frame. Endpoint
                // projection and the integrated wrench differ by O(dt).
                check(std::abs(force+f.acceleration.z*f.mass_kg-f.aero_force.z)<80.,
                      "engine thrust omitted, doubled or counted as air drag");
                check(a.dynamics.state().time==datum.time && a.dynamics.state().altitude_m==datum.altitude_m,
                      "whole-aircraft solver advanced during free motion");
            }
            check(f.engines[0].running==(left && fuel>0.) && f.engines[1].running==(right && fuel>0.),
                  "residual engines lost independent feed or command");
            return Trace{impulse,used,f.r_rad_s,a.velocity().dot(path)};
        };
        const auto idle=sample(false,false),left=sample(true,false),right=sample(false,true);
        const auto both=sample(true,true),dry=sample(true,true,0.);
        check(idle.impulse==0. && idle.used==0. && dry.impulse==0. && dry.used==0.,
              "cutoff or dry powerplant supplied thrust");
        check(left.used>0. && left.yaw*right.yaw<0. && std::abs(left.yaw+right.yaw)<.0001 &&
              std::abs(both.yaw)<.0001,"asymmetric support reaction");
        check(both.speed>left.speed && left.speed>idle.speed && both.impulse>left.impulse &&
              std::abs(both.used-left.used-right.used)<.001,"residual thrust and fuel order");
        std::cout<<hz<<" Hz residual twin impulse "<<both.impulse<<" N s, fuel "<<both.used
                 <<" kg, yaw "<<left.yaw/radians<<" / "<<right.yaw/radians<<" deg/s\n";
    }
    for(const auto id:{"B737-800","A340-313"})for(bool residual:{false,true}){
        Mission m;
        m.aircraft=id;m.weather=Weather::clear;m.physics_hz=540;m.loadout=3;
        m.test={TestConditions::Kind::flight,1500.,146.,0.,0.,3.};
        World w("data/fdm",terrain,m);
        auto& a=w.at(0);
        if(residual)a.enter_wreck(End::wreck);
        w.advance(10);
        w.fault(0,MotorL,2.);
        double first_speed=0.,last_speed=0.;
        for(int k=0;k<180;++k){
            w.step();
            if(!a.structure.part(MotorL).detached)continue;
            const auto& out=a.flight.engines[0];
            const auto& attached=a.flight.engines[1];
            check(!out.running && out.n1==0. && out.n2==0. && out.thrust_n==0. && out.fuel_kg_h==0.,
                  "detached engine still live on the parent");
            check(attached.running && attached.thrust_n>0. && attached.fuel_kg_h>0.,
                  "unrelated jet stopped with its neighbour");
            for(const auto& d:w.debris)if(d.part==MotorL && d.owner==0 && d.rotor.inertia>0.){
                if(!first_speed)first_speed=d.rotor.speed;
                last_speed=d.rotor.speed;
            }
        }
        check(first_speed>0. && last_speed>0. && last_speed!=first_speed,
              "detached fan stopped or was frozen in transit");
    }
    set_physics_hz(prior);
}

void escape_momentum(){
    const int prior=physics_hz;
    Terrain terrain("data/terrain/strait.acd");
    for(int hz:{120,540})for(bool residual:{false,true}){
        Mission m;
        m.aircraft="Lightning-F6";m.weather=Weather::clear;m.loadout=3;
        m.test={TestConditions::Kind::flight,1750.,122.,0.,16.,3.};
        m.physics_hz=hz;
        // Compare with two otherwise identical controls, one without
        // either release, one with the canopy off but the seat held.
        World launch("data/fdm",terrain,m),fixed("data/fdm",terrain,m),open("data/fdm",terrain,m);
        auto& a=launch.at(0);
        auto& e=a.escape;
        const auto fit=fit_for(a.spec);
        if(residual)for(auto* aircraft:{&a,&fixed.at(0),&open.at(0)}){
            aircraft->enter_wreck(End::wreck);
            aircraft->flight.p_rad_s=.61;
            aircraft->flight.q_rad_s=.31;
        }
        launch.command(0,"eject_hold");
        open.command(0,"eject_hold");
        bool hood=false,seat=false;
        for(int i=0;i<hz && !seat;++i){
            fixed.step();
            open.step();
            launch.step();
            if(!e.hood_lost || (hood && !e.launched))continue;
            const auto mass=hood?fit.chair+fit.pack:fit.hood;
            const Vec v=hood?e.seat.velocity:e.hood.velocity;
            const auto& control=hood?open.at(0):fixed.at(0);
            check(std::abs(a.flight.mass_kg+mass-control.flight.mass_kg)<1.e-6,"lost escape mass");
            const auto dp=a.velocity()*a.flight.mass_kg+v*mass-control.velocity()*control.flight.mass_kg;
            check(dp.length()<1.e-5,"escape impulse used the wrong centre or included its own recoil");
            if(hood){
                check(e.crew.injury>=.23 && e.burn==0.,"lost pre-launch injury or ballistic boost");
                seat=true;
            }else{
                check(open.at(0).escape.hood_lost,"control canopy did not release");
                open.at(0).escape.phase=EscapePhase::jammed;
                open.at(0).structure.pilot().injury=a.structure.pilot().injury=.23;
                hood=true;
            }
        }
        check(hood && seat,"missing launch pulse");
    }
    set_physics_hz(prior);
}

void residual_escape(){
    const int original_rate=physics_hz;
    Terrain ground("data/terrain/strait.acd");
    for(bool hold:{false,true}){
        Mission m;
        m.aircraft="J-7G";
        m.weather=Weather::clear;
        m.test={TestConditions::Kind::flight,2250.,140.,45.,23.,-9.};
        m.physics_hz=480;
        World w("data/fdm",ground,m);
        auto& a=w.at(0);
        a.enter_wreck(End::wreck);
        const double initial=a.flight.mass_kg;
        if(hold)w.command(0,"eject_hold");
        else for(int j=0;j<3;++j){w.command(0,"eject");w.advance(3);}
        w.advance(170);
        check(a.escape.launched && a.escape.hood_lost,"supported seat retained on an uncontrolled J-7G");
        check(a.flight.mass_kg<initial-140.,"seat retained on free-body mass");
        check(a.escape.seat.velocity.finite(),"invalid detached seat velocity");
    }
    set_physics_hz(original_rate);
}

void residual_horizons(){
    const int prior=physics_hz;
    Terrain terrain("data/terrain/strait.acd");
    for(const auto* subject:{"B737-800","F-CK-1A"})for(int hz:{120,540}){
        const auto& spec=airframe(subject);
        Mission m;
        m.aircraft=spec.id;m.weather=Weather::clear;m.physics_hz=hz;m.loadout=3;
        m.assist=false;m.assist_level=0;m.pilot_tolerance=0.;
        m.test={TestConditions::Kind::flight,3000.,150.,0.,0.,2.};
        for(double rate:{-.93,.93}){
            World w("data/fdm",terrain,m);
            auto& a=w.at(0);
            auto& f=a.flight;
            a.enter_wreck(End::wreck);
            f.p_rad_s=rate;
            w.advance(hz/3);
            const auto& d=a.equipment.instruments();
            check(a.end==End::wreck && a.systems.state().powered && d.attitude_valid && d.standby.valid,
                  "entry to residual flight disconnected the horizons");
            check(f.roll_deg*rate>5. && std::abs(d.roll-f.roll_deg)<2. &&
                  std::abs(d.standby.roll-f.roll_deg)<2.,"rolling residual body left a frozen horizon");
            std::cout<<"residual horizon "<<hz<<" Hz bank "<<f.roll_deg<<" main "<<d.roll
                     <<" standby "<<d.standby.roll<<" deg\n";
        }
        // Remove the power supply while crossing the roll seam.
        Structure frame(spec);
        auto f=steady();
        f.roll_deg=176.;
        Equipment deck(spec,f,true);
        const auto& d=deck.instruments();
        const auto& spare=d.standby;
        for(int step=1;step<=20*hz;++step){
            f.roll_deg=signed_deg(176.+90.*step/hz);
            deck.update(f,{},frame,false);
            if(step<hz*16)check(spare.valid && std::abs(signed_deg(spare.roll-f.roll_deg))<5.,
                               "coasting horizon stopped or crossed roll seam backwards");
        }
        check(!spare.valid && std::abs(spare.speed-std::exp(-20./26.))<1.e-8,
              "standby horizon missing spin-down flag");
        const auto last=spare.roll;
        SystemsState bus;
        bus.powered=true;bus.bus_volts=28.;
        for(int j=0;j<hz;++j)deck.update(f,bus,frame,false);
        check(spare.valid && std::abs(signed_deg(spare.roll-f.roll_deg))<.01 &&
              std::abs(signed_deg(last-spare.roll))>1.,"standby did not resume after power restoration");
        // A local failure in the fascia must not cut the remote attitude
        // source or depend on the overall integrity of the pressure shell.
        const auto& nose=frame.part(Nose);
        const Vec spot=spec.id=="B737-800"?Vec{-.17,.039,-15.94}:Vec{.1332,.3835,-4.37645};
        check(spare.installed && (spare.socket-spot).length()<.001,"gyro outside its panel socket");
        const auto work=.25*section_material(spec,Nose).specific_work()*nose.mass/MaterialGrid::size;
        for(int j=0;j<10 && spare.mounted;++j){
            frame.crush(Nose,spot,{},.06,work);
            deck.update(f,bus,frame,false);
        }
        check(!nose.detached && !spare.mounted && !spare.valid && d.attitude_valid,
              "local standby installation loss disabled both horizons or neither");
    }
    set_physics_hz(prior);
}

void independent_scanners(){
    Terrain ground("data/terrain/strait.acd");
    Mission m;
    m.aircraft="MiG-29A";m.physics_hz=540;m.loadout=3;m.weather=Weather::clear;
    m.test={TestConditions::Kind::flight,2000.,150.,0.,0.,2.};
    for(bool mount:{false,true}){
        World w("data/fdm",ground,m);
        auto& a=w.at(0);
        auto& s=a.structure;
        const auto* unit=installation(m.aircraft,"radar");
        check(unit,"missing test installation");
        const auto& panel=s.part(unit->carrier);
        const auto& v=a.avionics;
        w.advance(5);
        const auto spot=mount?unit->center+Vec{0.,0.,unit->half.z}:
            panel.center+Vec{-.85*panel.half.x,.25*panel.half.y,.65*panel.half.z};
        const auto work=.25*section_material(a.spec,unit->carrier).specific_work()*panel.mass/MaterialGrid::size;
        for(int k=0;k<5;++k){
            s.crush(unit->carrier,spot,{},.06,work);
            w.step();
            if(!k && !mount)check(!s.openings(unit->carrier).empty() && !s.volume(unit->carrier).lost &&
                                  a.scanner_drive(false)>0.,"cover nick stopped a supported motor");
        }
        check(!panel.detached && s.effects().radar_health>.9 && v.radar &&
              a.systems.state().powered && a.scanner_drive(true)>0.,
              "fixture removed the whole carrier, receiver or independent supply");
        const double scan=v.scan,heat=v.irst_angle;
        w.advance(24);
        check((v.scan==scan)==mount && v.irst_angle!=heat,
              "antenna motion ignored its own bearing or stopped the other head");
    }
    World w("data/fdm",ground,m);
    auto& a=w.at(0);
    w.advance(54);
    const auto angle=a.avionics.scan,thermal=a.avionics.irst_angle;
    w.command(0,"radar",0.);
    w.advance(108);
    check(a.avionics.scan==angle && a.avionics.irst_angle!=thermal,"stopped motor continued turning");
    w.command(0,"radar",1.);
    w.step();
    check(a.avionics.scan!=angle && std::abs(a.avionics.scan-angle)<=
          fixed_dt*Avionics::sweep_deg*Avionics::sweep_rad_s,"power restoration jumped to the flight clock");
    m.test.cold=true;
    World cold("data/fdm",ground,m);
    cold.command(0,"power",0.);
    cold.command(0,"radar",1.);
    cold.advance(48);
    const auto& idle=cold.at(0);
    check(!idle.systems.state().powered && !idle.avionics.scan && !idle.avionics.irst_angle,
          "unpowered mechanism moved");
}

void rain_drops(){
    // Rate, content and speed must agree. Sizes and speeds against Marshall
    // and Palmer and the Gunn and Kinzer (1949) measurements.
    for(double rate:{.3,2.,10.,40.}){
        const auto r=rain_spectrum(rate);
        check(std::abs(r.water*r.fall*3600.-rate)<1.e-9,"rain rate lost between content and speed");
    }
    check(std::abs(drop_speed(.001)-4.03)<.2 && std::abs(drop_speed(.002)-6.49)<.2 && std::abs(drop_speed(.004)-8.83)<.2,"fall speed of drops");
    check(rain_spectrum(40.).median>rain_spectrum(2.).median && rain_spectrum(10.).median>.0012 && rain_spectrum(10.).median<.0018,"drop size against rate");
    check(rain_spectrum(10.,.7).fall>rain_spectrum(10.).fall,"drops do not fall faster in thin air");
    // Drizzle dries up on a long fall. Heavy rain mostly arrives.
    const double light=evaporated(.3,2000.,2000.,.6)/.3,heavy=evaporated(30.,2000.,2000.,.6)/30.;
    check(light<.2 && heavy>.5 && heavy<.9 && evaporated(5.,900.,900.,0.)==5.,"evaporation below the cloud");
    check(column_rain(500.,4000.,.1,.9,0.,.1)==0. && column_rain(500.,900.,1.,0.,0.,.1)==0.,"rain without a deep cloud");
    check(column_rain(500.,4000.,1.,.5,4100.,.1)==0. && column_rain(500.,4000.,1.,.5,0.,.1)>8.,"rain column");
    std::cout<<"Rain left after 2 km at 40 % humidity: 0.3 mm/h "<<light<<", 30 mm/h "<<heavy<<'\n';
}
Shower shower(double rain,double air_c,double airspeed,double humidity){
    Shower w;
    w.rain=rain;w.air_c=air_c;w.humidity=humidity;w.volts=28.;
    w.stream={-.02*airspeed,0.,airspeed};
    return w;
}
void wet_windscreen(){
    auto run=[](int hz,double outside,double airspeed,int wiper,bool heater){
        Windscreen f;
        f.fitted=f.heat_available=true;
        f.glass_c=outside;f.speed=wiper;f.heat=heater;
        for(int i=0;i<30*hz;++i)f.advance(1./hz,shower(19.,outside,airspeed,.91));
        check(std::abs(f.collected-f.drained-f.vapour-f.held())<1.e-9,"windshield water imbalance");
        check(f.stored()>=0. && f.drained>=0.,"negative windshield film");
        return f;
    };
    auto wet=run(480,9.,20.,0,false),swept=run(480,9.,20.,2,false);
    const auto fast=run(480,9.,185.,0,false),heated=run(480,-16.,20.,1,true);
    const auto frozen=run(480,-16.,20.,1,false),slow=run(120,9.,20.,2,false);
    check(swept.stored()<wet.stored()*.72 && std::abs(swept.pane[0].liquid-wet.pane[0].liquid)<1.e-7,
          "wiper failed to distinguish the swept arc from the side pane");
    check(std::abs(swept.stored()-slow.stored())<.002*wet.stored(),"wipe unstable with tick frequency");
    check(fast.drained>wet.drained && fast.glass_c>wet.glass_c,"wind effect on drainage or heating lost");
    check(frozen.pane[0].ice>0. && heated.glass_c>frozen.glass_c,"freezing/heat failed");
    // On a parked aircraft drops of some millimetres hold on. The wind of
    // flight strips all but the smallest and drives the rivulets faster.
    const auto still=run(120,9.,0.,0,false);
    check(still.faces[0].bead>.0012 && still.faces[0].bead<.002 && fast.faces[0].bead<.00025,"drop size against wind");
    check(fast.pane[0].liquid<.3*still.pane[0].liquid && fast.faces[0].speed>5.*still.faces[0].speed,"wind left the glass wet");
    // Rain reaches every pane of a parked canopy except by falling past the
    // sides. In flight the sides are wetted mostly from the forward pane.
    check(still.faces[Windscreen::Roof].caught>still.faces[Windscreen::Left].caught,"rain on a parked canopy");
    check(fast.faces[0].caught>5.*fast.faces[Windscreen::Left].caught && fast.rest[0].liquid>.001,"side windows in flight");
    auto slipped=shower(19.,9.,120.,.91);
    slipped.stream=Vec{-.17,0.,.985}*120.;
    Windscreen side;
    for(int i=0;i<2400;++i)side.advance(1./480.,slipped);
    check(side.faces[Windscreen::Right].caught>10.*side.faces[Windscreen::Left].caught,"wind from the right must wet the right side");
    // Cloud wets the glass without rain. Clear dry air does not.
    auto mist=shower(0.,9.,150.,1.),dry=shower(0.,9.,150.,.4);
    mist.droplets=.0004;
    Windscreen cloud,clear;
    for(int i=0;i<2400;++i){cloud.advance(1./480.,mist);clear.advance(1./480.,dry);}
    check(cloud.pane[0].liquid>.001 && clear.held()==0. && clear.collected==0.,"cloud water on the glass");
    const double prior=swept.sweep();
    auto calm=shower(0.,12.,25.,.2);
    calm.volts=0.;
    swept.advance(.25,calm);
    check(swept.sweep()==prior,"wiper moved without power");
    swept.speed=0;calm.volts=28.;
    for(int j=0;j<1200;++j)swept.advance(1./480.,calm);
    check(!swept.turning() && swept.sweep()==0.,"wiper did not park");
    std::cout<<"Drops held mm still "<<2000.*still.faces[0].bead<<", 20 m/s "<<2000.*wet.faces[0].bead<<", 185 m/s "<<2000.*fast.faces[0].bead
        <<" side kg/m2 "<<fast.rest[0].liquid<<" cloud "<<cloud.pane[0].liquid<<'\n';
    std::cout<<"Film kg/m2 dry sector "<<wet.pane[0].liquid<<" wiped "<<swept.stored()
             <<" ice "<<frozen.pane[0].ice<<" flow "<<fast.drained<<"\n";
}

void components(){
    const auto& spec=airframe("MiG-29A");
    check(installation("F-20","irst")==nullptr && installation(spec.id,"irst")!=nullptr,"sensor fitted to wrong model");
    Structure left(spec),right(spec);
    auto one=installation(spec.id,"hydraulic1");
    check(one,"left hydraulic installation missing");
    left.strike(one->carrier,one->center,{0.,8500.,0.},.09);
    left.update(steady(),{},{});right.update(steady(),{},{});
    auto health=[](const Structure& x,std::string_view name){
        for(auto& u:x.installed())if(u.fit->key==name)return u.health;
        throw std::runtime_error("unknown system");
    };
    check(health(left,"hydraulic1")<health(right,"hydraulic1") && health(left,"hydraulic2")==1.,"cross circuit contamination");
    std::cout<<"independent circuits "<<health(left,"hydraulic1")<<" / "<<health(left,"hydraulic2")<<"\n";
}
}
int main(int argc,char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    try{residual_horizons();residual_propulsion();escape_momentum();crosswind_section();rain_drops();wet_windscreen();independent_scanners();pilot_injury();seat_load_path();escape_tests();residual_escape();tanks();wet_walls();gradient_loads();ventral_contact();local_clock();low_fuel_and_pressure();joints();components();panel_and_spray();glow_budget();airborne_spray();separated_spray();wing_collision_fuel();surface_work();t_tail_cut();volume_cut();centre_gap();torn_wing();cabin_check();rudder_cycles();recovered_airloads();}
    catch(const std::exception& e){std::cerr<<"Failure: "<<e.what()<<'\n';return 1;}
}
