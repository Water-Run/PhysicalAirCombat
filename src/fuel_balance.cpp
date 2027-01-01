// SPDX-License-Identifier: GPL-3.0-or-later
// Internal redistribution. The flight model owns the total number of kg
// in each circuit. A transfer changes that circuit's first moment only.
#include <aircombat/systems.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
void TankFeed::inventory(const FuelTanks& layout,double capacity,double fuel){
    const auto walls=layout.cells();
    if(walls.empty() || !walls.front().face_count || capacity<=0.)return;
    if(!charges.empty()){
        settle(fuel);
        return;
    }
    // The small wing-root portion connected to a caisson uses the
    // caisson's fuel circuit but does not occupy its fuselage volume.
    const auto& body=layout.tank[2];
    const double total=body.volume_m3;
    double root=total;
    Vec first=body.center*total;
    unsigned feeds=0;
    for(std::size_t i=0;i<walls.size();++i){
        const auto& c=walls[i];
        root-=c.volume();
        first-=c.center*c.volume();
        if(!c.outlets)feeds|=1u<<i;
    }
    const bool roots=root>total*1.e-7;
    charges.reserve(walls.size()+int(roots));
    auto add=[&](Vec at,double volume,unsigned to,double limit){
        const double share=volume/total;
        const double kg=share*fuel;
        charges.push_back({at,kg,share*capacity,volume,kg,0.,0.,to,limit});
    };
    for(const auto& c:walls)add(c.center,c.volume(),c.outlets,c.valve_m3);
    if(roots)add(first/root,root,feeds,0.);
    // Remove rounding error from the independently formatted volume table.
    double mass=fuel,room=capacity;
    for(const auto& c:charges){mass-=c.kg;room-=c.capacity_kg;}
    auto& largest=*std::max_element(charges.begin(),charges.end(),[](const auto& a,const auto& b){
        return a.capacity_kg<b.capacity_kg;
    });
    largest.kg+=mass;
    largest.level_kg=largest.kg;
    largest.capacity_kg+=room;
}

void TankFeed::settle(double fuel){
    // Settle the PREVIOUS interval once, against the measured FDM debit.
    // A recorded leak is already included in that debit, even after a
    // frame-rate change. A stopped simulation need not have paid it.
    double debit=-fuel,escaped=0.,space=0.;
    for(const auto& c:charges){
        debit+=c.kg;
        escaped+=c.last_loss_kg;
        space+=std::max(0.,c.capacity_kg-c.kg);
    }
    const double paid=std::clamp(debit,0.,escaped);
    const double refill=space>0.?std::clamp(-debit/space,0.,1.):0.;
    double feed=0.,source=0.;
    for(auto& c:charges){
        if(escaped>0.)c.kg=std::max(0.,c.kg-c.last_loss_kg*(paid/escaped));
        c.last_loss_kg=0.;
        if(refill>0.){
            c.kg+=(c.capacity_kg-c.kg)*refill;
            c.level_kg=std::max(c.level_kg,c.kg);
        }
        (c.outlets?source:feed)+=c.kg;
    }
    if(debit<=paid)return;
    debit-=paid;
    // Engine and line withdrawals leave the collector first. Instant
    // inventory removals (a lost panel, for example) can exceed that pool.
    const double from_feed=feed>0.?std::min(1.,debit/feed):0.;
    const double from_source=source>0.?std::clamp((debit-feed)/source,0.,1.):0.;
    for(auto& c:charges)c.kg*=1.-(c.outlets?from_source:from_feed);
}

Vec TankFeed::transfer(const FuelTanks& layout,double rate,std::span<const double> health){
    if(charges.empty())return {};
    const auto cells=layout.cells();
    const double pull=apparent.length();
    const auto down=pull>1.e-5?apparent/pull:Vec{};
    for(std::size_t i=0;i<charges.size();++i){
        auto& c=charges[i];
        c.transfer_kg_s=0.;
        c.available_kg=0.;
        c.immersion=0.;
        if(c.kg<=1.e-10 || pull<=1.e-5)continue;
        const double live=i<health.size()?std::clamp(health[i],0.,1.):1.;
        if(i>=cells.size()){
            // The two centre-wing extensions communicate with the
            // receiving caisson at the root rather than through a probe.
            c.immersion=1.;
            c.available_kg=std::min(c.kg,rate*fixed_dt);
            continue;
        }
        const auto& wall=cells[i];
        const auto fraction=c.wet_fraction();
        // Invert the volume once at the pickup plane. Cache only when
        // safely away from uncovering. Near a crossing use the current
        // acceleration every step, including transient zero-g recovery.
        const double change=(c.sampled_down-down).squared();
        if(change>1.e-4 || (change>1.e-12 && std::abs(fraction-c.threshold)<.04)){
            const double plane=down.dot(wall.screen)-down.z*wall.center.z;
            c.threshold=body_fuel_fraction(cells.subspan(i,1),down,plane);
            c.sampled_down=down;
        }
        c.immersion=std::clamp((fraction-c.threshold)/.024,0.,1.);
        // The screen limits flow at the fitted pump differential even
        // when multiple receiver valves are open. No second mass source.
        constexpr double discharge=.66,pressure_pa=240000.;
        const double area=std::numbers::pi*wall.inlet_radius_m*wall.inlet_radius_m;
        const double throat=discharge*area*std::sqrt(2.*fuel_density_kg_m3*pressure_pa);
        c.available_kg=std::min(c.kg,std::min(rate,throat)*c.immersion*live*fixed_dt);
    }
    // The destination float valve opens as its level falls. A common
    // donor can serve both engine-feed cells, and paired cells share a
    // demand according to available mass. Each connection is one-way.
    for(std::size_t j=0;j<cells.size();++j){
        auto& dest=charges[j];
        const double demand=std::max(0.,dest.level_kg-dest.kg);
        if(demand<=1.e-10 || rate<=0.)continue;
        auto room=[&](const CellCharge& c){
            if(!(c.outlets&(1u<<j)))return 0.;
            const double slack=dest.capacity_kg-dest.kg-c.valve_m3*fuel_density_kg_m3;
            return std::max(0.,std::min(c.available_kg,slack));
        };
        double available=0.;
        for(const auto& c:charges)available+=room(c);
        if(available<=0.)continue;
        const double fraction=std::min({demand,rate*fixed_dt,available})/available;
        double moved=0.;
        for(auto& donor:charges){
            const double kg=room(donor)*fraction;
            donor.kg-=kg;
            donor.available_kg-=kg;
            donor.transfer_kg_s-=kg/fixed_dt;
            moved+=kg;
        }
        dest.kg+=moved;
        dest.transfer_kg_s+=moved/fixed_dt;
    }
    Vec shift{};
    double mass=0.,capacity=0.;
    for(const auto& c:charges){mass+=c.kg;capacity+=c.capacity_kg;}
    if(mass<1.e-6 || capacity<=0.)return {};
    for(const auto& c:charges)shift+=c.center*(c.kg/mass-c.capacity_kg/capacity);
    return shift;
}

double TankFeed::at_collector(double fallback) const{
    double mass=0.,capacity=0.;
    for(const auto& c:charges)if(!c.outlets){
        mass+=c.kg;
        capacity+=c.capacity_kg;
    }
    return capacity>0.?std::clamp(mass/capacity,0.,1.):fallback;
}
} // namespace aircombat
