// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/systems.hpp>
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
    explicit Bench(const char* id):start(make_start(id)),system(start),command(Systems::initial(start)){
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
    static Start make_start(const char* id){
        Start out;
        out.aircraft=id;
        out.hot=out.airborne=true;
        out.fuel=.5;
        return out;
    }
    const SystemsState& step(double demand=0.,double leg_rate=-1.){
        const auto previous=system.state().electrical.stored_j;
        const auto stored=system.state().hydraulics.stored_j;
        const auto stock=system.state().reserve_l;
        system.actuator_flow(demand,leg_rate);
        system.update(flight,command,damage);
        const auto& s=system.state();
        const auto& e=s.electrical;
        const auto& h=s.hydraulics;
        const double generation=s.generator_load[0]+s.generator_load[1];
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

void unequal_intervals(){
    const int save=physics_hz;
    Bench b("MiG-29A");
    Systems::StepMeter meter;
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
        b.step();
        check(s.electrical.battery_a<0. && s.powered,"charging did not resume");
        for(int i=0;i<50;++i)b.step();
        near(s.charge,1.,1.e-12,"battery failed to reach full charge");
        near(s.electrical.battery_a,0.,1.e-9,"charge limiter failed at full capacity");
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

double pickup_test(int hz,double lateral,double kg_s) {
    // Isolated supply rig. Keep angular velocity, normal acceleration,
    // usable mass and demand fixed while changing lateral acceleration.
    // Debit each collector's parent tank, never an extra mass reservoir.
    set_physics_hz(hz);
    Bench b("MiG-29A");
    auto& f=b.flight;
    f.tanks_kg={40.,40.,25.};
    f.fuel_kg=105.;
    f.mass_kg=airframe("MiG-29A").dry_mass+f.fuel_kg;
    f.nz=.45;
    f.p_rad_s=1.4;
    f.acceleration.x=lateral;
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
        unequal_intervals();
        electrical_loads();
        separate_circuits();
        depletion();
        const double supported=pickup_test(480,0.,1.6);
        const double uncovered=pickup_test(480,1.3,1.6);
        check(supported==8. && uncovered<supported,"relative liquid motion had no effect");
        std::cout<<"pickup window "<<supported<<" s supplied, lateral load interruption at "
                 <<uncovered<<" s\n";
        const double dry=pickup_test(720,1.3,2.);
        check(dry<uncovered,"higher draw did not shorten collector endurance");
        const auto ref=loss(720);
        for(int hz:{30,120,360,480}){
            near(pickup_test(hz,1.3,2.),dry,2./hz,"feed interruption dt");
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
