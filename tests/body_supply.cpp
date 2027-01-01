// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/systems.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok,const std::string& why){
    if(!ok)throw std::runtime_error(why);
}
struct Stand {
    const Airframe& spec;
    const FuelTanks& layout;
    TankFeed line;
    double capacity{},start{},mass{},burn{};
    Stand(const char* id,double fraction,bool hot=true):
        spec(airframe(id)),layout(fuel_tanks(spec)){
        capacity=spec.fuel_capacity_kg*layout.tank[2].share;
        mass=start=capacity*fraction;
        line.open=hot;
        line.inventory(layout,capacity,mass);
    }
    void solve(Vec down,double request,double drive=1.,double bleed=1.){
        line.apparent=down;
        line.transfer(layout,drive*8.);
        line.boost(drive,bleed,request,101325.);
    }
    void pay(double kg){
        mass-=kg;
        burn+=kg;
        line.settle(mass);
        double total=0.,net=0.,held=0.;
        for(const auto& c:line.charges){
            total+=c.kg;
            net+=c.transfer_kg_s;
            held+=c.stored_kg+c.column_kg;
            check(c.kg>=-1.e-9 && c.kg<=c.capacity_kg+1.e-7,"tank bounds");
            check(c.mobile_kg()+c.column_kg+c.stored_kg<=c.kg+1.e-7,"reserved mass");
        }
        check(std::abs(total-mass)<1.e-7 && std::abs(total+burn-start)<1.e-7,"body ledger");
        check(std::abs(held-line.collector)<1.e-7 && std::abs(net)<1.e-6,"delivery accounting");
        check(line.body.unassigned_kg<1.e-7,"withdrawal outside a wet inlet or charged line");
    }
};

void isolation(){
    set_physics_hz(120);
    Stand warm("MiG-29A",.58);
    warm.solve({0.,-1.,0.},1.);
    warm.pay(0.);
    auto trapped=warm;
    auto& bus=trapped.line;
    const auto& plan=*bus.body.plan;
    const auto gas_volume=[&](){return plan.volume_m3-bus.body.accumulator_kg/fuel_density_kg_m3;};
    const double volume=gas_volume(),pre=bus.body.gas_pa+101325.;
    const double mass=bus.body.accumulator_kg;
    // No drive or pneumatic source. Stored gas still displaces liquid
    // through the check, unless the downstream line has been isolated.
    trapped.solve({},1.,0.,0.);
    check(bus.open && bus.body.standby_kg_s>0.,"stored pressure lost when the boost pump stopped");
    const double kg=fixed_dt;
    set_physics_hz(540);
    trapped.pay(kg);
    check(std::abs(bus.body.accumulator_kg-(mass-kg))<1.e-7,"substep debit was rescaled");
    check(std::abs((bus.body.gas_pa+101325.)/pre-std::pow(volume/gas_volume(),1.4))<1.e-8,
          "diaphragm pressure does not follow gas volume");
    bus.boost(0.,0.,1.,101325.,0.);
    check(!bus.open && bus.body.standby_kg_s==0.,"isolated feed drew through a broken connection");

    // A very large tear in the host chamber cannot drain the contents
    // on the far side of the diaphragm.
    auto& host=bus.charges[plan.accumulator];
    const double free=host.mobile_kg(),sealed=host.stored_kg;
    host.last_loss_kg=free;
    trapped.pay(free);
    check(host.mobile_kg()<1.e-7 && std::abs(host.kg-sealed)<1.e-7,"wall tear took protected fuel");

    Stand cold("MiG-29A",.58,false);
    cold.solve({},0.,0.,0.);
    check(!cold.line.open && cold.line.collector==0.,"cold stand created a pressurised reserve");
    double air=0.,liquid=0.;
    const double r=plan.bays()[1].radius_m;
    const double max_flow=.66*4.*std::acos(-1.)*r*r*std::sqrt(2.*fuel_density_kg_m3*240000.);
    for(int i=0;i<physics_hz;++i){
        const double prior=cold.line.body.column_kg;
        cold.solve({0.,-1.,0.},0.,1.,1.);
        auto& state=cold.line.body;
        air+=state.air_in_kg_s*fixed_dt;
        liquid+=state.flow_kg_s*fixed_dt;
        check(state.column_kg-prior+state.flow_kg_s*fixed_dt<=max_flow*fixed_dt+1.e-8,
              "stored column was offered as new pump flow");
        cold.pay(0.);
    }
    check(air>0. && liquid>0. && std::abs(cold.line.body.accumulator_kg-liquid)<1.e-6,
          "cold charge does not match the integrated inlet flows");
    const double first=cold.line.body.accumulator_kg;
    cold.solve({0.,-1.,0.},0.,0.,0.);
    cold.pay(0.);
    check(std::abs(cold.line.body.accumulator_kg-first)<1.e-9,"check valve let charged fuel run back");
}

void priority(){
    set_physics_hz(120);
    Stand phantom("F-4E",1.);
    check(std::abs(phantom.line.charges.front().capacity_kg-850.*.45359237)<.001,
          "F-4 lower inverted chamber changed volume");
    Stand hornet("FA-18A",.1);
    const auto& b=hornet.line.charges;
    check(b.size()==4 && b[0].kg==0. && b[3].kg==0. && b[1].kg>0. && b[2].kg>0. &&
          b[0].outlets==6 && b[3].outlets==6,"forward and aft sources must replenish both feed tanks");
    for(const auto* id:{"MiG-29A","F-CK-1A","J-12","MiG-21bis"}){
        const auto& spec=airframe(id);
        const auto& t=fuel_tanks(spec);
        const auto kg=fuel_load(spec,spec.fuel_capacity_kg*.1);
        Stand s(id,kg[2]/(spec.fuel_capacity_kg*t.tank[2].share));
        double retained=0.;
        for(const auto& cell:s.line.charges)if(!cell.outlets)retained+=cell.kg;
        check(std::abs(kg[2]-retained)<1.e-6,std::string(id)+" filled storage ahead of the engine feed");
    }
    Stand a7("A-7E",1.);
    a7.solve({0.,-1.,0.},.5);
    a7.pay(.5*fixed_dt);
    a7.solve({0.,-1.,0.},.5);
    const auto& a=a7.line.charges;
    check(a[3].transfer_kg_s<0. && a[1].transfer_kg_s>0. && std::abs(a[0].transfer_kg_s)<1.e-7,
          "aft transfer did not take precedence");
    a7.pay(.5*fixed_dt);
}

void changeover(){
    const auto& spec=airframe("J-7G");
    const auto& layout=fuel_tanks(spec);
    const double full=spec.fuel_capacity_kg;
    double volume=0.;
    for(const auto& cell:layout.cells())if(!cell.outlets)volume+=cell.volume();
    const double held=volume/layout.tank[2].volume_m3*layout.tank[2].share*full;
    const double wings=2.*layout.tank[0].share*full;
    check(held>0. && held<wings,"invalid retained tank volume");
    for(double kg:{held*.5,held,held+.1,held+wings-.1,held+wings+.1,full*.75,full}){
        const auto counts=fuel_load(spec,kg);
        check(std::abs(counts[2]-std::max(kg-wings,std::min(held,kg)))<.0001,
              "body reserve or high load distribution changed");
        check(std::abs(counts[0]-counts[1])<1.e-8,"unequal wing changeover");
        Start start;
        start.aircraft=spec.id;start.fuel=kg/full;start.hot=true;
        FlightState f;
        f.fuel_kg=kg;f.tanks_kg=counts;f.nz=1.;f.engines[0].n2=90.;
        Systems sys(start);
        const auto& ctl=sys.update(f,Systems::initial(start));
        if(kg>held+wings)
            check(ctl.tank_priority[2]<ctl.tank_priority[0],"body not used first at high fuel");
        else if(kg>held+.5*wings)
            check(ctl.tank_priority[2]>ctl.tank_priority[0],"body reserve not held on wing draw");
        else if(kg<held)
            check(ctl.tank_priority[2]>0 && !ctl.tank_priority[0],"empty wings masked the body supply");
    }
    // Now cross the same float continuously, without resetting a tank.
    // Lose the two wing paths while the receiver is still charged.
    Start start;
    start.aircraft=spec.id;start.hot=true;start.fuel=(held+wings+.125)/full;
    Systems live(start);
    FlightState f;
    f.fuel_kg=full*start.fuel;
    f.tanks_kg=fuel_load(spec,f.fuel_kg);
    f.nz=1.;
    f.engines[0].n2=90.;f.engines[0].running=true;
    f.engines[0].fuel_kg_h=1800.;
    const auto command=Systems::initial(start);
    bool used_wings=false;
    const double portion=.5*fixed_dt;
    for(int tick=0;tick<physics_hz;++tick){
        const auto& p=live.update(f,command).tank_priority;
        check(p[0]==p[1] && p[0] && p[2],"volume changeover unexpectedly closed a path");
        if(p[2]<p[0])f.tanks_kg[2]-=portion;
        else{
            used_wings=true;
            f.tanks_kg[0]-=.5*portion;f.tanks_kg[1]-=.5*portion;
        }
        f.fuel_kg-=portion;
        live.settle_fuel(f);
    }
    check(used_wings && std::abs(f.tanks_kg[2]-held)<=portion+1.e-7,"float missed during continuous draw");
    DamageEffects lost;
    lost.fuel_path={0.,0.,1.};
    const auto& active=live.update(f,command,lost);
    check(active.tank_priority[2]>0 && !active.tank_priority[0] && !active.tank_priority[1] &&
          !active.engines[0].cutoff,"held fuel unavailable after wing isolation");
}

void proportioner(){
    set_physics_hz(120);
    for(const char* id:{"F-2A","F-16C"}){
        const auto& spec=airframe(id);
        const auto& tanks=fuel_tanks(spec);
        const auto plan=body_plan(id);
        check(plan && plan->proportioned() && plan->count==5 && wing_plan(id)->ports==1,
              "two reservoir layout");
        const auto bays=plan->bays();
        check(bays[0].name=="FWD" && !bays[0].outlets && bays[1].name=="AFT" && !bays[1].outlets &&
              bays[plan->wing_inlet[0]].name=="A-1" && bays[plan->wing_inlet[1]].name=="F-1" &&
              bays[4].outlets==2 && bays[3].outlets==4 && bays[2].outlets==1,"incorrect transfer bank");
        const auto inventory=fuel_load(spec,.1*spec.fuel_capacity_kg);
        check(inventory[0]==0. && inventory[1]==0.,"wing filled before the reservoirs");
        Stand supply(id,inventory[2]/(tanks.tank[2].share*spec.fuel_capacity_kg));
        const auto& cells=supply.line.charges;
        check(std::abs(cells[0].kg-cells[1].kg)<1.e-6 && std::abs(cells[0].kg*2.-inventory[2])<1.e-6,
              "unequal or empty initial receiver bank");
        supply.line.body.hydraulic=1.;
        supply.solve({0.,-1.,0.},2.);
        supply.pay(2.*fixed_dt);
        check(std::abs(supply.line.body.metered_kg[0]-fixed_dt)<1.e-10 &&
              std::abs(supply.line.body.metered_kg[1]-fixed_dt)<1.e-10,"metering ratio");
        // A single operable reservoir must be able to supply the bypass.
        for(int empty:{0,1}){
            auto isolated=supply;
            auto& branch=isolated.line.charges[empty];
            isolated.mass-=branch.kg;
            isolated.start-=branch.kg;
            branch.kg=branch.column_kg=0.;
            isolated.line.body.hydraulic=0.;
            isolated.solve({0.,-1.,0.},1.);
            check(isolated.line.open,"lost check bypass");
            isolated.pay(fixed_dt);
            check(isolated.line.body.metered_kg[empty]==0. &&
                  std::abs(isolated.line.body.metered_kg[1-empty]-fixed_dt)<1.e-9,"bypass drew from empty side");
        }
        supply.solve({0.,-1.,0.},1.,0.);
        check(!supply.line.open,"hydraulic drive replaced both electric pumps");
        if(plan->combined_kg_s>0.){
            supply.solve({0.,-1.,0.},plan->combined_kg_s*1.01);
            check(!supply.line.open,"supply exceeded the installed combined rating");
        }
        for(int shut:{-1,0,1,2}){
            Start start;
            start.aircraft=id;start.hot=true;start.fuel=.8;
            Systems system(start);
            FlightState f;
            f.fuel_kg=spec.fuel_capacity_kg*start.fuel;
            f.tanks_kg=fuel_load(spec,f.fuel_kg);
            f.nz=1.;f.engines[0].n2=90.;f.engines[0].running=true;f.engines[0].fuel_kg_h=3600.;
            DamageEffects damage;
            if(shut>=0)damage.fuel_path[shut]=0.;
            const auto ctl=Systems::initial(start);
            const auto initial=f.tanks_kg;
            double used=0.;
            std::array<double,2> sent{};
            for(int j=0;j<physics_hz;++j){
                const auto& out=system.update(f,ctl,damage);
                check(!out.tank_priority[0] && !out.tank_priority[1],"wing connected directly to engine");
                check(out.engines[0].cutoff==(shut==2),"wrong isolating valve");
                if(shut!=2){
                    f.tanks_kg[2]-=fixed_dt;
                    f.fuel_kg-=fixed_dt;
                    used+=fixed_dt;
                }
                system.settle_fuel(f);
                const auto& body=system.state().tanks[2];
                check(body.body.unassigned_kg<1.e-8,"unaccounted receiver mass");
                for(int i=0;i<2;++i){
                    sent[i]+=body.body.received_kg[i];
                    check(std::abs(f.tanks_kg[i]+sent[i]-initial[i])<1.e-7,"transfer debit");
                }
                check(std::abs(f.tanks_kg[2]+used-initial[2]-sent[0]-sent[1])<1.e-7,"transfer receipt");
                auto settled=f.tanks_kg;
                system.settle_fuel(f);
                check(f.tanks_kg==settled,"repeated transfer without a new step");
            }
            for(int i=0;i<2;++i)check((shut==2 || shut==i)?sent[i]==0.:sent[i]>.1,
                                      std::string(id)+" wing isolation");
        }
    }
}

void credit_and_losses(){
    set_physics_hz(120);
    Stand a("A-7E",.45);
    a.solve({0.,-1.,0.},1.);
    const double from_store=.25,escaped=.11,burn=.007;
    const double start=a.mass;
    a.line.body.credit_kg=from_store;
    a.line.charges.front().last_loss_kg=escaped;
    a.line.settle(start+from_store-escaped-burn);
    double measured=0.;
    for(const auto& c:a.line.charges)measured+=c.kg;
    check(std::abs(measured-start-from_store+escaped+burn)<1.e-7,"combined transfer, leak and burn");
    check(std::abs(a.line.body.line_draw_kg-burn)<1.e-7,"external fuel masked a simultaneous engine debit");
    const auto last=a.line.charges;
    a.line.inventory(a.layout,a.capacity,measured);
    for(std::size_t j=0;j<last.size();++j)
        check(std::abs(last[j].kg-a.line.charges[j].kg)<1.e-8,"receipt was settled twice");
}

void fairings(){
    set_physics_hz(120);
    Stand a("An-22",1.);
    a.solve({0.,-1.,0.},2.);
    a.pay(fixed_dt*2.);
    a.solve({0.,-1.,0.},2.);
    double from_pods=0.,other=0.;
    int installed=0;
    const auto bays=a.line.body.plan->bays();
    for(std::size_t i=0;i<bays.size();++i){
        const auto& c=a.line.charges[i];
        if(bays[i].name.starts_with("POD")){
            ++installed;
            from_pods-=c.transfer_kg_s;
        }else if(c.outlets)other-=c.transfer_kg_s;
    }
    check(installed==6 && from_pods>0. && std::abs(other)<1.e-7,"fairing bags lost their transfer priority");
    a.pay(fixed_dt*2.);
}

void fuel_order(){
    for(const auto key:{"A-7E","B-47E"}){
        const auto& spec=airframe(key);
        const auto& tanks=fuel_tanks(spec);
        const auto kg=fuel_load(spec,.1*spec.fuel_capacity_kg);
        check(kg[0]==0. && kg[1]==0. && std::abs(kg[2]-.1*spec.fuel_capacity_kg)<1.e-7,
              std::string(key)+" final fuel should remain in the body");
        Stand s(key,kg[2]/(tanks.tank[2].share*spec.fuel_capacity_kg));
        const auto& c=s.line.charges;
        if(spec.id=="A-7E"){
            check(c.size()==4 && std::abs(c[1].kg-c[1].capacity_kg)<1.e-7 && c[3].kg==0. &&
                  c[0].kg>0. && c[2].kg>0.,"low sump did not fill before auxiliary fuel");
        }else{
            check(c.size()==3 && c[2].kg>=3000.*.45359237 && c[0].kg>0. && c[1].kg>0.,
                  "aft trim allowance lost from the three mains");
        }
        for(double load:{.001,.01,.05,.1,.25,.55,.75,1.}){
            Stand z(key,load);
            Vec first{};
            for(const auto& q:z.line.charges)first+=q.center*q.kg;
            check((first/z.mass-tanks.tank[2].center-tanks.initial_shift(z.capacity,z.mass)).length()<1.e-5,
                  std::string(key)+" initial body moment");
        }
        for(const Vec g:std::array<Vec,4>{{{0.,-1.,.34},{0.,-1.,-.34},{.32,-1.,0.},{-.32,-1.,0.}}}){
            auto test=s;
            const double rate=spec.engine_count*.5;
            for(int i=0;i<9*physics_hz;++i){
                test.solve(g,rate);
                check(test.line.open,std::string(key)+" lost a normal feed");
                test.pay(rate*fixed_dt);
            }
        }
    }
}

double interruption(int hz,double rate){
    set_physics_hz(hz);
    Stand rig("MiG-29A",.45);
    rig.solve({0.,-1.,0.},rate);
    auto& line=rig.line;
    const auto& fitted=*line.body.plan;
    check(fitted.accumulator==2 && std::abs(fitted.volume_m3-.040)<1.e-12,"fuel accumulator identity");
    check(line.ports[0]>.99 && line.ports[1]==0.,"lower feed pump");
    rig.solve({0.,1.,0.},rate);
    check(line.ports[0]==0. && line.ports[1]>.99,"upper feed pump");
    const double start=line.collector,pressure=line.body.gas_pa;
    check(start>0. && line.body.accumulator_kg>0.,"hot unit uncharged");
    rig.pay(0.);
    int steps=0;
    while(steps<60*hz){
        rig.solve({},rate);
        check(line.wet==0.,"a dry header kept pumping");
        if(!line.open)break;
        rig.pay(rate*fixed_dt);
        ++steps;
    }
    const double seconds=steps/double(hz);
    check(steps>0 && steps<60*hz && rig.mass>0.,"failure independent of the pressure source");
    check(line.body.gas_pa<pressure,"compressed gas did not expand");
    check(std::abs(start-line.collector-rig.burn)<1.e-6,"reserve counted as new fuel");
    const double empty=line.body.accumulator_kg;
    for(int i=0;i<hz;++i){
        rig.solve({0.,-1.,0.},0.,0.,0.);
        rig.pay(0.);
    }
    check(line.body.accumulator_kg==empty,"isolated accumulator charged");
    for(int i=0;i<3*hz;++i){
        rig.solve({0.,-1.,0.},0.);
        rig.pay(0.);
    }
    check(line.open && line.body.accumulator_kg>empty && line.pressure>.5,"no recharge after immersion");
    return seconds;
}
}
int main(){
    try{
        set_physics_hz(120);
        fuel_order();
        priority();
        changeover();
        proportioner();
        credit_and_losses();
        fairings();
        isolation();
        const double slow=interruption(540,.6),fast=interruption(540,1.2);
        std::cout<<"zero-g supply at 0.6 and 1.2 kg/s: "<<slow<<" and "<<fast<<" s\n";
        check(slow>fast,"fuel pressure is a timer");
        for(int rate:{30,120,240,360,480,720})
            check(std::abs(interruption(rate,1.2)-fast)<2./rate+2./540.,"supply duration is a frame count");
        return 0;
    }catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
}
