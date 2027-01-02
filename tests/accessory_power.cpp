// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok,const char* why){if(!ok)throw std::runtime_error(why);}
void near(double a,double b,double delta,const char* why){
    if(std::isfinite(a) && std::isfinite(b) && std::abs(a-b)<=delta)return;
    std::cerr<<why<<": "<<a<<" != "<<b<<"\n";
    throw std::runtime_error(why);
}

struct Bench {
    Start start;
    Systems system;
    Commands command;
    FlightState flight;
    DamageEffects damage;
    double electric_error{},fluid_error{},volume_error{};
    explicit Bench(const char* id,bool hot=true):start(make_start(id,hot)),system(start),command(Systems::initial(start)){
        flight.fuel_kg=airframe(id).fuel_capacity_kg*.5;
        flight.mass_kg=airframe(id).dry_mass+flight.fuel_kg;
        flight.agl_m=flight.altitude_m=1000.;
        flight.cas_mps=flight.tas_mps=111.;
        flight.qbar_pa=6500.;
        flight.nz=1.;
        command.assist=false;
        for(int i=0;i<airframe(id).engine_count;++i){
            flight.engines[i].running=true;
            flight.engines[i].n2=90.;
        }
    }
    static Start make_start(const char* id,bool hot){
        Start out;
        out.aircraft=id;
        out.airborne=true;out.hot=hot;
        out.fuel=.5;
        return out;
    }
    const SystemsState& step(double demand=0.,double leg_rate=-1.){
        const auto previous=system.state().electrical.stored_j;
        const auto stored=system.state().hydraulics.stored_j;
        const auto stock=system.state().reserve_l;
        const auto oil=system.state().hydraulics.inventory_l;
        system.actuator_flow(demand,leg_rate);
        system.update(flight,command,damage);
        const auto& s=system.state();
        const auto& e=s.electrical;
        const auto& h=s.hydraulics;
        const double generation=s.generator_load[0]+s.generator_load[1];
        double cells=0.,heat=0.,chemical=0.,sources=0.;
        for(const auto& pack:s.batteries){
            cells+=pack.current_a;
            heat+=pack.heat_w;
            chemical+=pack.stored_j;
        }
        for(double amps:s.generator_current)sources+=amps;
        near(sources,generation,1.e-8,"individual generator current does not reach buses");
        near(cells,e.battery_a,1.e-8,"unaccounted battery current");
        near(heat,e.cell_heat_w,1.e-8,"unaccounted battery heat");
        near(chemical,e.stored_j,1.e-8,"unaccounted chemical energy");
        near(generation+e.battery_a,s.bus_current+e.fault_a,1.e-8,"electric current balance");
        near(generation*e.source_v,e.generator_w,1.e-7,"generator terminals");
        near(s.bus_current*s.bus_volts,e.load_w,1.e-7,"bus terminals");
        const double expected=(e.generator_w-e.load_w-e.cell_heat_w-e.feeder_heat_w-e.fault_heat_w)*fixed_dt;
        const double residual=(e.stored_j-previous)-expected;
        near(residual,0.,1.e-6,"electrical energy balance");
        electric_error=std::max(electric_error,std::abs(residual));
        check(s.charge>=0. && s.charge<=1. && s.bus_volts>=0. && s.bus_volts<=28.00001,"bus range");
        check(e.cell_heat_w>=0. && e.feeder_heat_w>=0. && e.fault_heat_w>=0.,"negative electrical dissipation");
        for(int i=0;i<2;++i){
            near(oil[i]-h.inventory_l[i],h.leak_l_s[i]*fixed_dt,1.e-9,"lost liquid balance");
            check(h.inventory_l[i]>=s.reserve_l[i] && h.leak_l_s[i]>=0. &&
                  h.leak_l_s[i]<=h.return_l_s[i] && h.leak_w[i]<=h.return_w[i],"line discharge bounds");
            const double net=s.pump_l_s[i]-h.return_l_s[i]-h.actuator_l_s[i];
            const double dv=s.reserve_l[i]-stock[i]-net*fixed_dt;
            near(dv,0.,1.e-9,"hydraulic volume balance");
            near(s.outlet_l_s[i],h.actuator_l_s[i]+h.return_l_s[i],1.e-10,"outlet split");
            volume_error=std::max(volume_error,std::abs(dv));
            const double de=h.stored_j[i]-stored[i]-(h.pump_w[i]-h.actuator_w[i]-h.return_w[i])*fixed_dt;
            near(de,0.,1.e-6,"hydraulic energy balance");
            fluid_error=std::max(fluid_error,std::abs(de));
            check(s.hydraulic[i]>=0. && s.hydraulic[i]<=1. && h.stored_j[i]>=0.,"pressure range");
            check(h.pump_w[i]>=0. && h.actuator_w[i]>=0. && h.return_w[i]>=0. && h.unmet_l_s[i]>=0.,"negative hydraulic power");
        }
        return s;
    }
};

void service_cart(){
    const int save=physics_hz;
    for(const char* id:{"Lightning-F6","Su-15TM","MiG-29A"})for(int hz:{120,540}){
        set_physics_hz(hz);
        Bench b(id);
        b.flight.engines={};
        b.command.run.fill(false);
        b.flight.tas_mps=b.flight.cas_mps=b.flight.qbar_pa=0.;
        const auto& s=b.system.state();
        const auto initial=s.hydraulics.inventory_l;
        // Drain the accumulator first. Connecting the supply must not
        // teleport the piston or refill a failed line through the bypass.
        for(int i=0;i<4*hz;++i)b.step(.65,.2);
        check(!s.generator && b.system.gear_pressure()<.01,"stopped engine invented ground pressure");
        b.system.connect_service_cart(true);
        check(b.system.gear_pressure()<.01,"connecting cart instantly reset pressure");
        double delivered=0.;
        for(int i=0;i<2*hz;++i){
            b.step(.15,.1);
            delivered+=s.hydraulics.pump_w[0]*fixed_dt;
        }
        check(delivered>0. && !s.generator && b.system.gear_pressure()>.99 &&
              s.hydraulics.inventory_l==initial,"external pump volume, source or regulator");
        b.damage.hydro_health[0]=0.;
        for(int i=0;i<3*hz;++i)b.step(.1);
        check(s.hydraulic[0]<.01 && s.hydraulic[1]>.99,"cart bypassed severed circuit");
        b.system.connect_service_cart(false);
        for(int i=0;i<4*hz;++i)b.step(.5);
        check(s.pump_l_s[1]==0. && s.hydraulic[1]<.01,"cart pressure retained after disconnect");
        std::cout<<id<<" "<<hz<<" Hz cart work "<<delivered<<" J, residual "
                 <<b.fluid_error<<" J and "<<b.volume_error<<" L\n";
    }
    set_physics_hz(save);
}

void auxiliary_ducts(){
    const int save=physics_hz;
    for(int hz:{120,480,540}){
        set_physics_hz(hz);
        auto inlet=[&](double left,double right,double pressure){
            Bench b("J-8I");
            b.flight.qbar_pa=pressure;
            b.flight.mach=std::sqrt(pressure/(.7*b.flight.static_pressure_pa));
            for(auto& engine:b.flight.engines)engine.n1=engine.n2=74.52;
            b.damage.engine_health[0]=left;
            b.damage.engine_health[1]=right;
            for(int i=0;i<hz;++i)b.step();
            const auto& ducts=b.system.state().intake;
            return std::array<double,2>{ducts[0].ramp,ducts[1].ramp};
        };
        const auto base=inlet(1.,1.,672.);
        const auto left=inlet(0.,.658,672.);
        const auto right=inlet(.658,0.,672.);
        const auto high=inlet(1.,1.,6000.);
        check(base[0]>.05 && base[1]==base[0],"no low-speed suction");
        check(left[0]==0. && left[1]==base[1] && right[0]==base[0] && right[1]==0.,
              "bracket health counted twice at fixed shaft speed");
        check(high[0]==0. && high[1]==0.,"ram pressure did not close passive intake");
    }
    set_physics_hz(save);
}

void unequal_intervals(){
    const int save=physics_hz;
    Bench b("MiG-29A");
    Systems::StepMeter meter;
    b.damage.hydraulic_opening_m2[1]=.000003;
    const auto before=b.system.state();
    for(int rate:{480,120,720}){
        set_physics_hz(rate);
        if(rate==120){
            b.system.receive_surge(110.);
            for(auto& e:b.flight.engines){e.running=false;e.n2=0.;}
        }
        meter.collect(b.step(rate==480?.01:.92),fixed_dt);
    }
    const auto endpoint=b.system.state();
    meter.publish(b.system);
    const auto& s=b.system.state();
    check(s.supply_samples==3 && endpoint.charge==s.charge && endpoint.bus_volts==s.bus_volts &&
          endpoint.hydraulic==s.hydraulic && endpoint.reserve_l==s.reserve_l,
          "meter altered a physical endpoint");
    const auto& e=s.electrical;
    const double joules=meter.seconds*(e.generator_w-e.load_w-e.cell_heat_w-e.feeder_heat_w-e.fault_heat_w);
    near(e.stored_j-before.electrical.stored_j,joules,1.e-6,"unequal electrical samples");
    const auto& h=s.hydraulics;
    for(int j=0;j<2;++j){
        near(before.hydraulics.inventory_l[j]-h.inventory_l[j],h.leak_l_s[j]*meter.seconds,
             1.e-10,"unequal discharge samples");
        const double net=h.pump_w[j]-h.actuator_w[j]-h.return_w[j];
        near(h.stored_j[j]-before.hydraulics.stored_j[j],net*meter.seconds,1.e-6,"unequal hydraulic samples");
        near(s.reserve_l[j]-before.reserve_l[j],(s.pump_l_s[j]-s.outlet_l_s[j])*meter.seconds,
             1.e-10,"unequal liquid flow samples");
    }
    set_physics_hz(save);
    check(b.step(.1).supply_samples==1,"old subdivision survived its interval");
}

void electrical_loads(){
    for(auto id:{"F-20","MiG-29A","B737-800"}){
        Bench b(id);
        const auto& s=b.system.state();
        check(s.reserve_l[0]>0. && s.hydraulics.stored_j[1]>0.,"hot start empty accumulator");
        b.step();
        near(s.electrical.battery_a,0.,1.e-9,"full battery charged");
        near(s.generator_load[0]+s.generator_load[1],s.bus_current,1.e-9,"unaccounted generator current");
        const auto idle=s.bus_current;
        b.command.light_load=true;
        b.step();
        near(s.bus_current-idle,6.5,1.e-8,"lights not reflected at generator");
        b.damage.generator_health.fill(0.);
        b.step();
        check(s.electrical.battery_a>0. && s.powered && !s.generator,"battery handover");
        const double active_charge=s.charge;
        b.damage.distribution=0.;
        b.step();
        near(s.charge,active_charge,1.e-12,"open feeder still drains battery");
        check(!s.powered && s.bus_current==0. && s.bus_volts==0.,"open feeder energized");
        b.damage.distribution=.36;
        b.step();
        check(s.electrical.feeder_heat_w>0. && s.bus_volts<s.electrical.source_v,"feeder heating");
        b.damage.distribution=1.;
        b.damage.bus_short=true;
        b.step();
        check(!s.powered && s.electrical.fault_heat_w>0. && s.electrical.fault_a>0. && s.bus_current==0.,"short is not an open circuit");
        b.damage.bus_short=false;
        b.damage.generator_health.fill(1.);
        const double before_recovery=s.charge;
        b.step();
        if(std::string_view(id)=="MiG-29A"){
            // GAF T.O. 1F-MIG29-1, Electrical power, Batteries. The
            // charging voltage exceeds the onboard generator voltage.
            check(s.powered && before_recovery<1.,"silver-zinc source was not used");
            for(int i=0;i<50;++i)b.step();
            near(s.charge,before_recovery,1.e-12,"silver-zinc pack recharged in flight");
            near(s.electrical.battery_a,0.,1.e-9,"unexpected reverse battery current");
        }else{
            check(s.electrical.battery_a<0. && s.powered,"charging did not resume");
            for(int i=0;i<50;++i)b.step();
            near(s.charge,1.,1.e-12,"battery failed to reach full charge");
            near(s.electrical.battery_a,0.,1.e-9,"charge limiter failed at full capacity");
        }
        b.damage.generator_health.fill(.02);
        b.command.battery=false;
        b.step();
        check(s.bus_current>0. && !s.powered && s.electrical.battery_a==0.,"weak generator picked up full load");
        b.damage.generator_health.fill(0.);
        check(!b.step().powered && s.bus_current==0.,"disconnected battery still powering bus");
    }
}

void separate_circuits(){
    Bench b("MiG-29A");
    b.damage.hydro_health[0]=0.;
    for(int n=0;n<physics_hz*3;++n)b.step(.08);
    const auto& s=b.system.state();
    check(s.hydraulic[0]<.01 && s.hydraulic[1]>.98,"independent hydraulic branch");
    b.command.gear_down=true;
    b.command.stick.roll=.5;
    for(int i=0;i<physics_hz;++i)b.step(.1);
    check(s.gear_lock==GearLock::pressure && s.controls.gear==0. && s.controls.roll>.4,
          "lost main circuit moved gear, or reserve failed to control aircraft");
    b.damage.hydro_health[0]=1.;
    for(int i=0;i<physics_hz*10;++i)b.step();
    near(s.controls.gear,1.,1.e-6,"MiG extension after pressure recovery");
    b.command.gear_down=false;
    for(int i=0;i<physics_hz*11;++i)b.step();
    near(s.controls.gear,0.,1.e-6,"MiG retraction");
    b.damage.hydro_health.fill(0.);
    for(int n=0;n<physics_hz*3;++n)b.step(.08);
    check(s.pump_l_s[1]==0. && s.hydraulic[1]<.01,"emergency pump pressurised a severed circuit");
    Bench jammed("MiG-29A"),moving("MiG-29A");
    const auto& held=jammed.step(0.,0.);
    const auto& travel=moving.step(0.,.12);
    check(held.hydraulics.actuator_w[0]<1.e-6 && travel.hydraulics.actuator_w[0]>100.,
          "stationary gear drew the same oil as moving gear");
}

// Compare nearby damage within the same carrier. No command forces
// a failure. Move the same small patch from intact skin to the tube.
DamageEffects local_tear(const char* id,int side,double work,double clearance,bool skin=false){
    Bench b(id);
    auto frame=std::make_unique<Structure>(airframe(id));
    const int wing=WingL+side;
    const auto& runs=frame->hydraulic_runs();
    const auto line=std::find_if(runs.begin(),runs.end(),[&](const auto& r){return r.carrier==wing;});
    check(line!=runs.end(),"outboard servo has no pressure feed");
    const Vec v=(line->end-line->start).normalized();
    const Vec mid=(line->start+line->end)*.5;
    const auto rib=frame->spec().plan.at(std::abs(mid.x));
    const Vec normal=v.cross({0.,0.,1.}).normalized();
    const double radius=skin?.28*rib.depth:.022;
    const Vec point=skin?mid+Vec{0.,-.28*rib.depth,clearance}:
        mid+normal*(line->radius+.5*line->wall+clearance);
    frame->crush(wing,point,{0.,std::sqrt(.36*work),0.},radius,work);
    frame->update(b.flight,b.system.state(),{});
    check(frame->section_health(wing)>.995 && !frame->part(wing).detached,"a local hit broke the entire wing");
    const auto& fault=frame->effects();
    check(fault.hydraulic_opening_m2[1-side]==0.,"line damage jumped sides");
    check(fault.hydraulic_opening_m2[side]<=line->section(),"leak exceeded the supply section");
    return fault;
}

void local_hydraulics(){
    for(auto id:{"A340-313","B737-800","Tu-154","Trident-1E","F-20","F-15C","J-7G","MiG-29A",
                 "J-12","J-8I","F-CK-1A","F-5A","J-10A"}){
        const auto weak=local_tear(id,0,20.,0.);
        const auto clear=local_tear(id,0,500.,.025);
        const auto left=local_tear(id,0,500.,0.);
        const auto right=local_tear(id,1,500.,0.);
        check(weak.hydraulic_opening_m2[0]==0. && clear.hydraulic_opening_m2[0]==0.,
              "untouched or elastic line was cut");
        check(left.hydraulic_opening_m2[0]>0.,"contact failed to cut a pipe");
        near(left.hydraulic_opening_m2[0],right.hydraulic_opening_m2[1],1.e-10,"mirror response");
    }
    const auto full=local_tear("A340-313",0,500.,0.);
    const auto edge=local_tear("A340-313",0,500.,.02198);
    const auto reach=local_tear("A340-313",0,7600.,0.,true);
    const auto clear=local_tear("A340-313",0,7600.,-.47,true);
    check(reach.hydraulic_opening_m2[0]>0. && clear.hydraulic_opening_m2[0]==0.,
          "lower-skin patch lacked locality");
    check(edge.hydraulic_opening_m2[0]>0. && edge.hydraulic_opening_m2[0]<full.hydraulic_opening_m2[0],
          "grazing intersection has no effective aperture");
    for(bool hot:{false,true}){
        Bench b("A340-313",hot);
        b.damage=full;
        for(auto& e:b.flight.engines){e.running=false;e.n2=0.;}
        const auto initial=b.system.state().hydraulics.inventory_l;
        for(int n=0;n<physics_hz;++n)b.step();
        const auto& s=b.system.state();
        check(s.hydraulic[0]<.001 && s.hydraulics.inventory_l[1]==initial[1],"unpressurised branch leak");
        check((s.hydraulics.inventory_l[0]<initial[0])==hot,"lost unpressurised inventory");
    }
    Bench shorted("A340-313"),fed("A340-313"),both("A340-313");
    shorted.damage=both.damage=full;
    both.damage.hydraulic_opening_m2[1]=full.hydraulic_opening_m2[0];
    fed.damage=edge;
    for(int n=0;n<physics_hz;++n){
        shorted.step(.07);
        fed.step(.07);
        both.step(.07);
    }
    const auto& one=shorted.system.state();
    const auto& two=both.system.state();
    const auto& pin=fed.system.state();
    check(one.hydraulic[0]<.05 && one.hydraulic[1]>.99,"first circuit did not lose pressure independently");
    check(pin.hydraulic[0]>.99 && pin.hydraulics.leak_l_s[0]>0.,"running pump failed to cover a small leak");
    check(two.hydraulic[0]<.05 && two.hydraulic[1]<.05,"both circuits leaking retained working pressure");
    const auto deflection=[&](const SystemsState& sys,double q){
        auto rig=std::make_unique<Structure>(airframe("A340-313"));
        auto f=shorted.flight;
        f.qbar_pa=q;
        for(int n=0;n<physics_hz/3;++n){
            Actuators command;command.roll=.9;
            rig->aerodynamics(f,sys,{},command,{},0.);
        }
        // The outboard one is locked at this speed with the flaps up.
        check(std::abs(rig->wing_state(0).aileron.angle)<1.e-6,"outboard aileron is not locked");
        return std::abs(rig->aileron(0,0).angle);
    };
    const double high=deflection(one,40000.),low=deflection(one,1500.),lost=deflection(two,1500.);
    std::cout<<"A340 line cut "<<1.e6*full.hydraulic_opening_m2[0]<<" mm2 P="<<one.hydraulic[0]
             <<" reserve P="<<one.hydraulic[1]<<" small cut "<<1.e6*edge.hydraulic_opening_m2[0]
             <<" mm2 Q="<<pin.hydraulics.leak_l_s[0]<<" L/s aileron high/low/lost "
             <<high<<"/"<<low<<"/"<<lost<<" rad\n";
    check(low>.02 && low>high && lost<.001,"hinge ignored pressure or air load");
    for(int n=0;n<15*physics_hz;++n)shorted.step();
    check(one.hydraulics.inventory_l[0]<1.e-6 && one.hydraulics.leak_l_s[0]<1.e-6 &&
          one.pump_l_s[0]<1.e-6 && one.hydraulic[1]>.99,"pump drew from an empty reservoir");
}

// Separate loss of a centre drive from loss of the pressure feeds.
// These two three-engine airframes are held in a common airflow. No
// trajectory, accident sequence or actuator response is prescribed.
void tail_engine_and_lines(){
    const int previous=physics_hz;
    struct Result {
        std::array<double,2> pressure{},loss{};
        double low=-1.,stroke=0.,joules=0.;
    };
    for(auto name:{"Trident-1E","Tu-154"}){
        auto run=[&](int hz,bool centre,int openings){
            set_physics_hz(hz);
            Bench b(name);
            b.command.bare=true;
            const auto& a=airframe(name);
            Structure frame(a);
            check(a.engine_count==3 && std::abs(a.units[2].point.x)<.01,
                  "tail drive comparison needs a centre unit");
            if(!centre){
                b.flight.engines[2]={};
                b.command.run[2]=false;
                b.damage.engine_health[2]=0.;
            }
            for(const auto& run:frame.hydraulic_runs())if(run.circuit<openings)
                b.damage.hydraulic_opening_m2[run.circuit]=run.section();
            for(int i=0;i<openings;++i)
                check(b.damage.hydraulic_opening_m2[i]>0.,"missing hydraulic circuit");
            const auto inventory=b.system.state().hydraulics.inventory_l;
            double demand=0.;
            Result result;
            for(int k=0;k<hz*5;++k){
                if(k==4*hz){
                    b.command.stick.pitch=.43;
                    b.command.stick.roll=.32;
                    b.command.stick.yaw=.25;
                }
                const auto& s=b.step(demand,0.);
                auto controls=s.controls;
                frame.aerodynamics(b.flight,s,{},controls,{},0.);
                demand=0.;
                for(int i:{0,1}){
                    const auto& wing=frame.wing_state(i);
                    demand+=.079*std::abs(wing.aileron.rate)+.124*std::abs(wing.elevator.rate)+
                            .0345*std::abs(wing.rudder.rate)+.127*std::abs(wing.flap.rate)+
                            .046*std::abs(wing.slat.rate);
                    const auto& bank=frame.spoilers();
                    for(int p=0;p<bank.count();++p)
                        demand+=bank.litres_per_rad(p)*std::abs(wing.spoiler[p].rate)/hydraulic_scale(frame.spec());
                    result.loss[i]+=s.hydraulics.leak_l_s[i]*fixed_dt;
                    if(k>=4*hz)result.joules+=s.hydraulics.actuator_w[i]*fixed_dt;
                    near(inventory[i]-s.hydraulics.inventory_l[i],result.loss[i],1.e-8,
                         "drained pressure line lost its inventory");
                }
                if(result.low<0. && std::max(s.hydraulic[0],s.hydraulic[1])<.14)
                    result.low=(k+1)*fixed_dt;
                if(k>=4*hz)result.stroke=std::max(result.stroke,std::abs(frame.wing_state(0).elevator.angle));
                check(s.powered,"loss of a hydraulic feed also opened the independent bus");
                result.pressure=s.hydraulic;
            }
            std::cout<<name<<" "<<hz<<" Hz centre drive "<<centre<<" openings "<<openings
                     <<" low "<<result.low<<" losses L "<<result.loss[0]<<"/"<<result.loss[1]
                     <<" pressure "<<result.pressure[0]<<"/"<<result.pressure[1]
                     <<" elevator rad "<<result.stroke<<" cylinder J "<<result.joules<<'\n';
            return result;
        };
        Result slow;
        for(int hz:{120,540}){
            const auto intact=run(hz,true,0),off=run(hz,false,0);
            const auto one=run(hz,false,1),both=run(hz,false,2);
            check(intact.stroke>.1 && off.stroke>.1 && off.low<0. && off.joules>0.,
                  "centre drive alone disabled the other feeds");
            check(one.pressure[0]<.14 && one.pressure[1]>.9 && one.loss[0]>0. &&
                  !one.loss[1] && one.stroke>.1 && one.joules>0.,
                  "single circuit loss disabled the independent control path");
            check(both.low>0. && both.loss[0]>0. && both.loss[1]>0. &&
                  both.stroke<.01*off.stroke && both.joules<.01*off.joules,
                  "depressurised control surfaces supplied work without oil");
            if(hz==120)slow=both;
            else{
                near(both.low,slow.low,1./120.,"line decay did not converge");
                near(both.loss[0],slow.loss[0],.01,"released hydraulic volume depends on rate");
            }
        }
    }
    set_physics_hz(previous);
}

void moving_line(){
    constexpr auto id="A340-313";
    Bench bench(id);
    for(bool follow:{false,true}){
        auto s=std::make_unique<Structure>(airframe(id));
        ElasticState bend{};
        bend.wing[0].bend_m=1.2;
        Actuators controls{};
        s->aerodynamics(bench.flight,bench.system.state(),bend,controls,{},0.);
        const auto& runs=s->hydraulic_runs();
        const auto line=std::find_if(runs.begin(),runs.end(),[](const auto& r){return r.carrier==WingL;});
        check(line!=runs.end(),"missing flexing line");
        const Vec point=(line->start+line->end)*.5;
        const Vec bent=s->material_point(WingL,point);
        check((point-bent).length()>.15,"wing did not move before contact");
        s->crush(WingL,follow?bent:point,{0.,15.,0.},.022,500.);
        s->update(bench.flight,bench.system.state(),bend);
        check((s->effects().hydraulic_opening_m2[0]>0.)==follow,"tube stayed at its undeformed position");
    }
}

void flow_rates(){
    const auto full=local_tear("A340-313",0,500.,0.);
    const int previous=physics_hz;
    double reference=0.;
    for(auto rate:{720,480,120,30}){
        set_physics_hz(rate);
        Bench b("A340-313");
        b.damage=full;
        // With one of two driving shafts offline on this side the
        // remaining pump still pushes fluid through the opening.
        b.flight.engines[0].n2=0.;
        b.flight.engines[0].running=false;
        for(int k=0;k<rate;++k)b.step();
        const auto& s=b.system.state();
        check(s.hydraulic[0]>0. && s.hydraulic[0]<.05 && s.hydraulic[1]>.99,"remaining shaft did not drive its pump");
        if(rate==720)reference=s.hydraulic[0];
        near(s.hydraulic[0],reference,1.e-7,"line equilibrium vs step rate");
        b.flight.engines[2].n2=0.;
        b.flight.engines[2].running=false;
        for(int k=0;k<rate;++k)b.step();
        check(s.hydraulic[0]<1.e-8 && s.pump_l_s[0]==0. && s.hydraulic[1]>.99,"lost both pumps on one side");
        std::cout<<"hydraulic "<<rate<<" Hz worst energy "<<b.fluid_error
                 <<" J volume "<<b.volume_error<<" L\n";
    }
    set_physics_hz(previous);
}

void generator_branches(){
    for(auto id:{"Trident-1E","Tu-154"}){
        Bench b(id);
        auto frame=std::make_unique<Structure>(airframe(id));
        const auto* third=installation(id,"generator3");
        check(third!=nullptr,"missing third generator");
        frame->crush(third->carrier,third->center,{0.,40.,0.},.04,18000.);
        frame->update(b.flight,b.system.state(),{});
        b.damage=frame->effects();
        std::cout<<id<<" generator health 1/3, bus "<<b.damage.generator_health[0]<<"/"
                 <<b.damage.generator_health[2]<<"/"<<b.damage.distribution<<"\n";
        check(b.damage.generator_health[2]<.99 && b.damage.generator_health[0]==1. &&
              b.damage.distribution==1.,"third generator damaged main bus or first generator");
        b.damage.generator_health.fill(0.);
        b.damage.generator_health[2]=1.;
        b.command.battery=false;
        check(b.step().generator && b.system.state().powered,"third generator was not independently wired");
    }
}

void installed_sources(){
    for(auto id:{"MiG-29A","Lightning-F6"}){
        Bench b(id);
        b.command.battery=false;
        for(int side=0;side<2;++side){
            b.flight.engines[side].running=false;
            const auto& s=b.step();
            check(s.powered && s.generator_drive[0]>.99 && s.generator_drive[1]>.99,
                  "one stopped engine disabled the common drive");
            check(s.generator_current[0]>0. && s.generator_current[1]==0.,
                  "AC alternator supplying direct current");
            b.flight.engines[side].running=true;
        }
        b.damage.generator_health[0]=0.;
        check(!b.step().powered && b.system.state().generator_drive[1]>.99,
              "AC alternator back-fed a disconnected DC system");
    }
    {
        Bench b("Mirage-2000-5");
        const auto& s=b.step();
        check(s.generator_current[0]>0. && s.generator_current[1]>0.,"one M53, two machines");
        b.damage.generator_health[0]=0.;
        check(b.step().generator_current[0]==0. && s.generator_current[1]>0.,"shared shaft, separate machines");
        b.flight.engines[0].running=false;
        check(!b.step().generator && s.electrical.battery_a>0.,"stopped common shaft");
    }
    {
        Bench b("B-52H");
        for(auto& e:b.flight.engines)e.running=false;
        b.flight.engines[0].running=true;
        const auto& s=b.step();
        check(!s.generator && s.batteries[0].current_a>0. && s.batteries[1].current_a>0.,
              "non-generator shaft supplied a generator");
        b.damage.battery_path[0]=0.;
        const double left=s.batteries[0].stored_j;
        b.step();
        near(s.batteries[0].stored_j,left,1.e-8,"isolated battery drained");
        check(s.batteries[1].current_a>0. && s.batteries[0].capacity_ah==22.,"second battery not independent");
        b.flight.engines[5].running=true;
        b.step();
        check(s.generator_current[3]>0. && s.generator_current[2]==0. && s.generator_load[0]==0.,
              "pod generator routed to wrong bus");
    }
    {
        Bench b("A340-313");
        b.damage.generator_health.fill(0.);
        const auto& s=b.step();
        check(s.batteries[0].capacity_ah==37. && s.batteries[1].current_a>0. &&
              s.batteries[2].capacity_ah==37. && !s.batteries[2].current_a,"APU isolation or main pair");
        b.damage.battery_path.fill(0.);
        b.damage.battery_path[2]=1.;
        check(!b.step().powered,"APU battery driving the aircraft bus");
    }
}

void depletion(){
    set_physics_hz(30);
    Bench b("F-20");
    b.damage.generator_health.fill(0.);
    b.damage.bus_short=true;
    // The pack has a finite charge. In particular, the charge limiter may
    // not prevent an exhausted battery from accepting charge on recovery.
    for(int i=0;i<physics_hz*277;++i)b.step();
    const auto& flat=b.system.state();
    near(flat.charge,0.,1.e-10,"short did not drain battery");
    near(flat.electrical.fault_a,0.,1.e-10,"empty battery supplied current");
    b.damage.bus_short=false;
    b.damage.generator_health[0]=1.;
    const auto& charging=b.step();
    check(charging.powered && charging.charge>0. && charging.electrical.battery_a<0.,"flat pack cannot recharge");
    // The same source with a different branch health changes the delivered
    // voltage, not the user's load switch.
    Bench whole("F-20"),damaged("F-20");
    for(auto* bench:{&whole,&damaged}){
        bench->damage.generator_health.fill(0.);
        bench->command.light_load=true;
        bench->command.radar_load=true;
    }
    damaged.damage.battery_health=.23;
    const auto& healthy=whole.step();
    const auto& weak=damaged.step();
    check(healthy.powered && !weak.powered && weak.bus_volts<healthy.bus_volts &&
          weak.electrical.cell_heat_w>healthy.electrical.cell_heat_w,"battery damage did not limit the loaded bus");
}

double pickup_test(const char* id,int hz,double lateral,double kg_s,bool drives=true) {
    // Isolated supply rig. Keep angular velocity, normal acceleration,
    // usable mass and demand fixed while changing lateral acceleration.
    // Debit each collector's parent tank, never an extra mass reservoir.
    set_physics_hz(hz);
    Bench b(id);
    auto& f=b.flight;
    f.tanks_kg={40.,40.,25.};
    f.fuel_kg=105.;
    f.mass_kg=airframe(id).dry_mass+f.fuel_kg;
    f.nz=.45;
    f.p_rad_s=1.4;
    f.acceleration.x=lateral;
    // Shafts below the speed at which their fuel pump delivers. The electric
    // boost pumps run on from the battery.
    if(!drives)for(int i=0;i<2;++i)f.engines[i].n2=9.;
    b.command.stick.throttle=.6;
    for(int i=0;i<2;++i)f.engines[i].fuel_kg_h=kg_s*3600.;
    double withdrawn=0.;
    int last_wet=-1;
    for(int k=0;k<hz*8;++k){
        const auto& s=b.step();
        for(int i=0;i<3;++i){
            check(s.tanks[i].collector>=0. && s.tanks[i].collector<=f.tanks_kg[i]+1.e-8,
                  "collector outside parent fuel");
            if(s.tanks[i].wet>0.)last_wet=k;
        }
        if(s.controls.engines[0].cutoff && s.controls.engines[1].cutoff){
            check(lateral>0. && last_wet>=0 && k>last_wet+hz,"pickup exposure bypassed collector");
            check(f.fuel_kg>70. && s.engines[0].blocked==Inhibit::fuel &&
                  s.engines[1].blocked==Inhibit::fuel && s.powered && s.hydraulic[0]>.98,
                  "lost feed confused with empty tanks, power loss or low pressure");
            check(s.tanks[2].apparent.x<-.1 && !s.tanks[2].open,"no lateral free-surface response");
            f.acceleration.x=0.;
            f.p_rad_s=0.;
            for(int i=0;i<2;++i){
                f.engines[i].fuel_kg_h=0.;
                f.engines[i].running=false;
                f.engines[i].n2=42.;
            }
            for(int i=0;i<2*hz;++i)b.step();
            check(s.feed[0]>.5 && s.engines[0].blocked==Inhibit::idle,
                  "feed recovery confused with permitted restart");
            b.command.stick.throttle=0.;
            b.step();
            check(s.controls.engines[0].starter && s.engines[1].blocked==Inhibit::waiting,
                  "starter handoff bypassed after pressure recovery");
            return k*fixed_dt;
        }
        for(int i=0;i<2;++i){
            if(s.controls.engines[i].cutoff)continue;
            const int tank=s.controls.tank_priority[i]>0?i:2;
            const double drawn=std::min(f.tanks_kg[tank],kg_s*fixed_dt);
            f.tanks_kg[tank]-=drawn;
            f.fuel_kg-=drawn;
            f.mass_kg-=drawn;
            withdrawn+=drawn;
        }
        near(f.fuel_kg,f.tanks_kg[0]+f.tanks_kg[1]+f.tanks_kg[2],1.e-8,"fuel inventory");
        near(f.fuel_kg+withdrawn,105.,1.e-8,"fuel conservation");
    }
    return 8.;
}

struct Trace {double charge,voltage,pressure,oil,energy;};
Trace loss(int hz){
    set_physics_hz(hz);
    Bench b("MiG-29A");
    b.damage.engine_health.fill(0.);
    b.command.light_load=true;
    b.command.radar_load=true;
    const auto& s=b.system.state();
    for(int i=0;i<hz*5;++i)b.step(.16);
    check(!s.generator && s.powered && s.charge<1. && s.pump_l_s[0]==0. && s.pump_l_s[1]==0.,
          "lost shafts still supplied accessories");
    const Trace midway{s.charge,s.bus_volts,s.hydraulic[0],s.reserve_l[0],s.hydraulics.stored_j[0]};
    b.system.receive_surge(170.);
    check(!b.step(.16).powered && s.electrical.feeder_heat_w>0.,"surge failed to depress bus");
    for(int i=1;i<hz*7;++i)b.step(.16);
    check(s.powered && s.hydraulic[0]<.001 && s.hydraulics.unmet_l_s[1]>.0,"hydraulic storage did not deplete");
    std::cout<<"rate="<<hz<<" Hz mid "<<midway.voltage<<" V, "<<midway.oil<<" L, "<<midway.energy
             <<" J, worst residual electrical "<<b.electric_error<<" J hydraulic "<<b.fluid_error
             <<" J volume "<<b.volume_error<<" L\n";
    return midway;
}
}

int main(){
    try{
        set_physics_hz(480);
        service_cart();
        auxiliary_ducts();
        unequal_intervals();
        electrical_loads();
        separate_circuits();
        local_hydraulics();
        tail_engine_and_lines();
        moving_line();
        flow_rates();
        generator_branches();
        installed_sources();
        depletion();
        const double supported=pickup_test("B-1B",480,0.,1.6);
        const double uncovered=pickup_test("B-1B",480,1.3,1.6);
        check(supported==8. && uncovered<supported,"relative liquid motion had no effect");
        // The jet pumps in the wing tanks of the MiG-29 (GAF T.O. 1F-MIG29-1,
        // page 1-41) reach fuel that runs away from the strainers. They stop
        // with the pump on the accessory drives that gives their motive fuel.
        const double level=pickup_test("MiG-29A",480,0.,1.6),swept=pickup_test("MiG-29A",480,1.3,1.6);
        const double unpowered=pickup_test("MiG-29A",480,1.3,1.6,false);
        check(level==8. && swept==8.,"wing jet pumps left fuel behind");
        check(unpowered<swept,"wing jet pumps ran without motive fuel");
        std::cout<<"pickup window "<<supported<<" s supplied, lateral load interruption at "
                 <<uncovered<<" s, wing jet pumps "<<swept<<" s, without motive fuel "<<unpowered<<" s\n";
        const double dry=pickup_test("B-1B",720,1.3,2.);
        check(dry<uncovered,"higher draw did not shorten collector endurance");
        const auto ref=loss(720);
        for(int hz:{30,120,360,480}){
            near(pickup_test("B-1B",hz,1.3,2.),dry,2./hz,"feed interruption dt");
            const auto t=loss(hz);
            near(t.charge,ref.charge,.000001,"charge dt");
            near(t.voltage,ref.voltage,.001,"bus voltage dt");
            near(t.pressure,ref.pressure,.001,"pressure dt");
            near(t.oil,ref.oil,.0002,"oil dt");
            near(t.energy,ref.energy,3.,"accumulator energy dt");
        }
    }catch(const std::exception& e){
        std::cerr<<e.what()<<'\n';
        return 1;
    }
    return 0;
}
