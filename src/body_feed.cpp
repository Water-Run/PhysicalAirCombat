// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/systems.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double rho=fuel_density_kg_m3;
constexpr double boost_pa=240000.; // gauge, shared with a ruptured delivery line
constexpr double gamma_air=1.4;
constexpr double cd=.66;
constexpr double sq(double x){return x*x;}
double valve(double area,double head_pa){
    return head_pa>0.?cd*area*std::sqrt(2.*rho*head_pa):0.;
}
}

double BodySupply::gas_pressure(double stored_kg)const{
    const double shell=plan->volume_m3;
    if(shell<=0.)return 0.;
    const double gas=std::max(shell*.0001,shell-stored_kg/rho);
    return gas_charge_pa*std::pow(shell/gas,gamma_air);
}

void TankFeed::refresh_body(){
    body.column_kg=body.accumulator_kg=0.;
    for(const auto& c:charges){
        body.column_kg+=c.column_kg;
        body.accumulator_kg+=c.stored_kg;
    }
    collector=body.column_kg+body.accumulator_kg;
    body.gas_pa=std::max(0.,body.gas_pressure(body.accumulator_kg)-body.ambient_pa);
}

void TankFeed::boost(double pump,double pneumatic,double demand,double ambient,double path){
    const auto* plan=body.plan;
    const auto bays=plan->bays();
    const bool prime=!body.primed && open && pump>0.;
    const double head=boost_pa*sq(pump);
    const double dt=body.seconds=fixed_dt;
    const double air=body.ambient_pa=std::max(1000.,ambient);
    wet=0.;
    ports={};
    body.received_kg=body.metered_kg={};
    body.available_kg=body.flow_kg_s=body.line_draw_kg=body.standby_kg_s=body.air_in_kg_s=0.;
    if(!body.primed){
        const auto& spec=airframe(plan->id);
        const auto walls=fuel_tanks(spec).cells();
        double feeds=0.;
        for(int i=0;i<spec.engine_count;++i)body.rated_kg_s+=design_fuel_flow(spec.units[i]);
        for(const auto& c:charges)if(!c.outlets)feeds+=c.capacity_kg;
        for(int i=0;i<plan->count;++i){
            auto& c=charges[i];
            if(c.outlets)continue;
            const auto& screen=bays[i];
            const auto& source=walls[screen.source];
            // The branch ends at the top of the local installation.
            // Size its cross-section from the installed maximum flow.
            const double height=std::max(2.*screen.radius_m,source.center.y+source.half.y-screen.inlet.y);
            const double kg_s=plan->combined_kg_s>0.?.5*plan->combined_kg_s:body.rated_kg_s*c.capacity_kg/feeds;
            c.column_capacity_kg=std::min(c.capacity_kg,height*kg_s/delivery_velocity_mps);
            if(prime)c.column_kg=std::min(c.kg,c.column_capacity_kg);
        }
        body.primed=true;
    }

    double capacity=0.,screen_area=0.,charged=0.;
    int next=0;
    for(int i=0;i<plan->count;++i){
        auto& c=charges[i];
        c.outlet_kg_s=c.pump_kg_s=0.;
        if(c.outlets)continue;
        const auto& bay=bays[i];
        for(int j=0;j<bay.screen_count();++j){
            const double fraction=c.port_wet[j];
            if(next<2)ports[next++]=fraction;
            wet=std::max(wet,fraction);
        }
        // Non-return inlets share one line. Extra open doors do not
        // multiply the pumping capacity of a single feed compartment.
        const double area=4.*std::numbers::pi*sq(bay.radius_m);
        screen_area+=area;
        c.pump_kg_s=valve(area*c.immersion,head);
        const double lifted=std::min({c.mobile_kg(),c.pump_kg_s*dt,
                                     std::max(0.,c.column_capacity_kg-c.column_kg)});
        c.column_kg+=lifted;
        c.pump_kg_s=std::max(0.,c.pump_kg_s-lifted/dt);
        const double column=c.column_capacity_kg>0.?c.column_kg/c.column_capacity_kg:0.;
        charged=std::max(charged,column);
        c.outlet_kg_s=pump>0.?std::min(c.column_kg/dt+c.pump_kg_s,c.kg/dt):0.;
        if(plan->combined_kg_s>0.)c.outlet_kg_s=std::min(c.outlet_kg_s,.5*plan->combined_kg_s*pump);
        capacity+=c.outlet_kg_s;
        body.available_kg+=c.outlet_kg_s*dt;
    }
    body.dry_s=wet>0.?0.:body.dry_s+dt;
    // Pressure at the common delivery gallery. Liquids in a primed line
    // can be drawn until depleted even when no new liquid reaches the pump.
    double manifold=capacity>0. && capacity>=demand?head*charged:0.;
    if(manifold>0. && demand>0.)
        manifold=std::max(0.,manifold-.5/rho*sq(std::min(demand,capacity)/(cd*screen_area)));

    if(plan->accumulator>=0){
        auto& host=charges[plan->accumulator];
        const double shell=plan->volume_m3;
        // The regulated bleed feeds the gas side through a non-return
        // valve. Track the equivalent precharge at full gas volume.
        // Compressing that trapped charge is a polytropic approximation.
        const double supply=air+pneumatic*plan->precharge_pa;
        if(body.gas_charge_pa<=0.)body.gas_charge_pa=prime?supply:air;
        const auto gas_pressure=[&](){return body.gas_pressure(host.stored_kg);};
        if(pneumatic>0. && gas_pressure()<supply){
            constexpr double rt=287.05*288.15;
            const double area=std::numbers::pi*sq(plan->air_bore_m*.5);
            const double flow=cd*area*std::sqrt(2.*supply/rt*(supply-gas_pressure()));
            const double ratio=gas_pressure()/body.gas_charge_pa;
            const double rise=std::min((supply-gas_pressure())/ratio,flow*rt*dt/shell);
            body.gas_charge_pa+=rise;
            body.air_in_kg_s=rise*shell/(dt*rt);
        }
        const auto equilibrium=[&](double oil_pa){
            return rho*shell*std::max(0.,1.-std::pow(body.gas_charge_pa/(air+oil_pa),1./gamma_air));
        };
        body.capacity_kg=equilibrium(boost_pa);
        // A serviced hot unit already occupies part of its host fuel
        // mass. It does not mint a second supply during a restart.
        if(prime){
            host.stored_kg=std::min(host.mobile_kg(),equilibrium(head));
            // When the main tank has already been emptied, a hot
            // accumulator can still hold fuel from the delivery pump.
            for(auto& c:charges)if(!c.outlets){
                const double kg=std::min({c.mobile_kg(),equilibrium(head)-host.stored_kg,
                                          host.capacity_kg-host.kg});
                if(kg<=0.)continue;
                c.kg-=kg;host.kg+=kg;host.stored_kg+=kg;
            }
        }
        const double gas=gas_pressure()-air;
        const double bore=std::min(screen_area,body.rated_kg_s/(rho*delivery_velocity_mps));
        if(manifold>gas){
            const double room=std::max(0.,host.capacity_kg-host.kg);
            const double slack=std::max(0.,equilibrium(manifold)-host.stored_kg);
            const double into=valve(bore,manifold-gas);
            // Only new liquid passing the wet screens can recharge
            // the diaphragm. The columns already belong to the lines.
            const auto source=[&](const CellCharge& c){
                return c.outlets?0.:std::min(c.mobile_kg(),c.pump_kg_s*dt);
            };
            double incoming=0.;
            for(const auto& c:charges)incoming+=source(c);
            const double move=std::min({room,slack,into*dt,std::max(0.,incoming-demand*dt)});
            for(auto& c:charges)if(source(c)>0.){
                const double kg=move*source(c)/incoming;
                c.kg-=kg;
                c.pump_kg_s=std::max(0.,c.pump_kg_s-kg/dt);
                c.outlet_kg_s=std::max(0.,c.outlet_kg_s-kg/dt);
                c.transfer_kg_s-=kg/dt;
            }
            body.available_kg-=move;
            host.kg+=move;
            host.stored_kg+=move;
            host.transfer_kg_s+=move/dt;
            body.flow_kg_s=move/dt;
        }else if(gas>manifold && host.stored_kg>0. && path>0.){
            // Discharge is only a proposal. Settle the actual FDM draw
            // after the engines and delivery-line losses have run.
            const double available=std::min(std::max(0.,host.stored_kg-equilibrium(manifold))/dt,
                                            valve(bore*path,gas-manifold));
            const double pressure_loss=.5/rho*sq(std::min(demand,available)/(cd*bore*path));
            body.standby_kg_s=available;
            body.available_kg+=available*dt;
            manifold=std::max(manifold,gas-pressure_loss);
        }
    }
    refresh_body();
    pressure=std::clamp(manifold/boost_pa,0.,1.);
    open=body.available_kg>1.e-10 && body.available_kg+1.e-12>=demand*dt && pressure>(open?.115:.22);
}

void TankFeed::settle_outlets(double debit){
    const auto* plan=body.plan;
    const auto dt=body.seconds;
    // Follow open pickups. An unprimed chamber cannot subsidise another
    // through the common ledger. Keep the aft balance charge until needed.
    auto draw=[&](double amount,unsigned mask,bool reserve){
        if(amount<=1.e-11)return;
        const auto room=[&](std::size_t i){
            const auto& c=charges[i];
            if(c.outlets || c.outlet_kg_s<=0. || !(mask&(1u<<i)))return 0.;
            const double margin=reserve && i+1==charges.size()?plan->aft_margin_kg:0.;
            const double usable=std::max(0.,c.kg-margin);
            return std::min({usable,c.column_kg+c.pump_kg_s*dt,c.outlet_kg_s*dt});
        };
        double total=0.;
        for(std::size_t i=0;i<charges.size();++i)total+=room(i);
        if(total<=0.)return;
        const double ratio=std::min(1.,amount/total);
        for(std::size_t i=0;i<charges.size();++i){
            auto& c=charges[i];
            const double kg=ratio*room(i);
            c.column_kg=std::max(0.,c.column_kg-kg);
            c.kg-=kg;
            c.outlet_kg_s=std::max(0.,c.outlet_kg_s-kg/dt);
            if(plan->proportioned() && i<2)body.metered_kg[i]+=kg;
            body.line_draw_kg+=kg;
            debit-=kg;
        }
    };
    if(plan->proportioned()){
        // Two equal-displacement sections on the same shaft. As drive
        // is lost, or one branch dries, the remaining flow passes through
        // the available bypass check valves below.
        const double half=.5*debit*body.hydraulic;
        draw(half,1,false);
        draw(half,2,false);
    }else if(sequence.leading){
        double early=0.,late=0.;
        for(std::size_t i=0;i<charges.size();++i)
            ((sequence.leading&(1u<<i))?early:late)+=charges[i].kg;
        const double from_first=sequence.withdraw(debit,early,late,early_capacity);
        const double from_last=debit-from_first;
        draw(from_first,sequence.leading,false);
        draw(from_last,~sequence.leading,false);
    }else if(plan->aft_margin_kg>0.)draw(debit,~0u,true);
    draw(debit,~0u,false);
    if(debit>1.e-11 && plan->accumulator>=0){
        auto& host=charges[plan->accumulator];
        const double kg=std::min({debit,host.stored_kg,body.standby_kg_s*dt});
        host.kg-=kg;
        host.stored_kg-=kg;
        body.flow_kg_s-=kg/dt;
        debit-=kg;
    }
    if(debit<=1.e-9)return;
    // A forced inventory edit (e.g. jettison) is not a metered outlet.
    body.unassigned_kg+=debit;
    double total=0.;
    for(const auto& c:charges)total+=c.kg;
    const double keep=total>0.?std::max(0.,1.-debit/total):0.;
    for(auto& c:charges){c.kg*=keep;c.column_kg*=keep;c.stored_kg*=keep;}
}

void Systems::replenish(FlightState& f,Dynamics* live){
    auto& centre=state_.tanks[2];
    auto& feed=centre.body;
    const double drive=feed.transfer_drive;
    feed.transfer_drive=0.; // settle the measured interval only once
    if(drive<=0.)return;
    for(int side=0;side<2;++side){
        auto& tank=state_.tanks[side];
        auto& wing=tank.wing;
        if(!wing.plan || !wing.pumps[0].open)continue;
        const auto& pump=wing.pumps[0];
        const int port=wing.plan->pickups()[0].cell;
        const auto& pickup=wing.cells[port];
        auto& dest=centre.charges[feed.plan->wing_inlet[side]];
        const double space=dest.capacity_kg-dest.kg;
        if(space<=1.e-10 || pickup.riser_kg<=0.)continue;
        auto from=wing.plan->cells()[port].center;
        if(!side)from.x=-from.x;
        const double head=boost_pa*std::min(pump.pressure,sq(drive))
                         +rho*gravity*centre.apparent.dot(dest.center-from);
        const double flow=valve(pump.section_m2,head);
        // Transfer only liquid already through the pickup. Any wall
        // loss or external receipt has been paid before this step.
        const double requested=std::min({space,pickup.riser_kg,flow*feed.seconds,f.tanks_kg[side]});
        if(requested<=0.)continue;
        const double kg=live?live->transfer_fuel(side,2,requested):requested;
        if(kg<=0.)continue;
        f.tanks_kg[side]-=kg;
        f.tanks_kg[2]+=kg;
        dest.kg+=kg;
        feed.received_kg[side]=kg;
        feed.wing_station[side]=from;
        feed.body_station[side]=dest.center;
        wing.pumps[0].rate_kg_s=kg/feed.seconds;
        wing.settle(f.tanks_kg[side]);
        wing.moment(fuel_tanks(spec_),side);
        state_.controls.wing_fuel_shift[side]=wing.shift;
        tank.collector=wing.trapped_kg;
        tank.last_kg=f.tanks_kg[side];
    }
}

void Systems::empty_pack(FlightState& f,Dynamics* live){
    auto& centre=state_.tanks[2];
    auto& feed=centre.body;
    const double drive=feed.transfer_drive;
    feed.transfer_drive=0.;
    if(drive<=0. || feed.pack_low || !centre.open || f.tanks_kg[2]<=0.)return;
    const auto pump=std::find_if(centre.charges.begin(),centre.charges.end(),
                                 [](const auto& c){return !c.outlets;});
    if(pump==centre.charges.end())return;
    // One pack, one delivery manifold. Size both branches against the
    // same available charge before admitting anything to either main.
    std::array<double,2> wanted{};
    double total=0.;
    for(int side=0;side<2;++side){
        auto& wing=state_.tanks[side].wing;
        if(!wing.plan || !wing.receiving || wing.pack_access<=0.)continue;
        const int inlet=wing.plan->pack_inlet;
        auto& dest=wing.cells[inlet];
        auto at=wing.plan->cells()[inlet].center;
        if(!side)at.x=-at.x;
        const double head=boost_pa*sq(drive)+rho*gravity*centre.apparent.dot(at-pump->center);
        const double flow=valve(delivery_area_[side]*wing.pack_access,head);
        wanted[side]=std::max(0.,std::min({wing.main_deficit(),dest.limit_kg-dest.kg,flow*feed.seconds}));
        total+=wanted[side];
        feed.wing_station[side]=at;
        feed.body_station[side]=pump->center;
    }
    if(total<=1.e-10)return;
    const double available=std::min({f.tanks_kg[2],feed.available_kg,pump->kg,pump->outlet_kg_s*feed.seconds});
    const double share=std::min(1.,available/total);
    double paid=0.;
    for(int side=0;side<2;++side){
        const double request=wanted[side]*share;
        if(request<=1.e-12)continue;
        const double kg=live?live->transfer_fuel(2,side,request):request;
        auto& tank=state_.tanks[side];
        auto& wing=tank.wing;
        wing.cells[wing.plan->pack_inlet].kg+=kg;
        f.tanks_kg[side]+=kg;
        f.tanks_kg[2]-=kg;
        wing.accounted_kg=tank.last_kg=f.tanks_kg[side];
        feed.received_kg[side]=-kg;
        wing.refresh();
        wing.moment(fuel_tanks(spec_),side);
        state_.controls.wing_fuel_shift[side]=wing.shift;
        paid+=kg;
    }
    centre.settle_outlets(paid);
    centre.refresh_body();
}
} // namespace aircombat
