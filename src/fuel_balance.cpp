// SPDX-License-Identifier: GPL-3.0-or-later
// Internal redistribution. The flight model owns the total number of kg
// in each circuit. A transfer changes that circuit's first moment only.
#include <aircombat/systems.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
#include "aircraft/body_feed.inc"
}
std::span<const BodyBay> BodyPlan::bays()const{return {body_bays+first,std::size_t(count)};}
int BodyPlan::zone(int wall)const{
    for(int i=0;i<count;++i){
        const auto& b=bays()[i];
        if(wall>=b.first && wall<b.first+b.count)return i;
    }
    return -1;
}
const BodyPlan* body_plan(std::string_view id){
    for(const auto& p:body_plans)if(p.id==id)return &p;
    return nullptr;
}

double FuelTanks::FuelGroup::mass(double capacity,double kg)const{
    // A protected outer group empties once the main fuel falls to the
    // valve level. A receiving cell with a zero threshold empties last.
    return std::clamp(kg-transfer_at_kg,0.,capacity*share);
}

Vec FuelTanks::wing_shift(int side,double capacity,double fuel)const{
    if(!auxiliary.share || fuel<=0. || fuel>=capacity)return {};
    auto out=auxiliary.center;
    if(!side)out.x=-out.x;
    return (out-tank[side].center)*((auxiliary.mass(capacity,fuel)/fuel-auxiliary.share)/(1.-auxiliary.share));
}

Vec FuelTanks::spread(int circuit,double capacity,double kg)const{
    if(!measured())return {};
    const auto h=tank[circuit].half;
    const auto& group=circuit==2?receiver:auxiliary;
    if(!group.share || kg<=0. || kg>=capacity)return h;
    const double nominal=group.share,actual=group.mass(capacity,kg)/kg;
    const auto delta=(group.center-tank[circuit==2?2:1].center)/(1.-nominal);
    const auto span=[&](double all,double outer,double d){
        // Undo the parallel-axis term at full charge, then form the
        // variance about the current centroid from the two inventories.
        const double inner=(all*all-nominal*outer*outer)/(1.-nominal)-3.*nominal*d*d;
        return std::sqrt(std::max(0.,std::lerp(inner,outer*outer,actual)+3.*actual*(1.-actual)*d*d));
    };
    const auto ext=group.half;
    return {span(h.x,ext.x,delta.x),span(h.y,ext.y,delta.y),span(h.z,ext.z,delta.z)};
}

double FuelTanks::panel_fraction(bool outer,double capacity,double fuel)const{
    const double out=auxiliary.mass(capacity,fuel);
    const double share=outer?auxiliary.share:1.-auxiliary.share;
    const double mass=outer?out:fuel-out;
    const double room=share*tank[1].volume_m3*fuel_density_kg_m3;
    return room>0.?std::clamp(mass/room,0.,1.):0.;
}

double FuelTanks::FeedSequence::withdraw(double kg,double early,double late,double limit)const{
    // Float-controlled draw from the first group, common delivery, then
    // the second group. A substep can straddle either level valve.
    // At depletion use any physically available reserve as a last resort.
    const double solo=std::min(kg,std::max(0.,early-(limit-initial_kg)));
    const double both=std::min({.5*(kg-solo),std::max(0.,early-solo-reserve_kg),late});
    return std::clamp(std::max(solo+both,kg-late),0.,early);
}

Vec FuelTanks::initial_shift(double capacity,double fuel)const{
    if(fuel<=0. || fuel>=capacity)return {};
    if(!cells().empty() && !cells().front().face_count){
        const auto* plan=body_plan(model);
        if(!plan || plan->count<2)return {};
        TankFeed initial;
        initial.inventory(*this,capacity,fuel);
        return initial.moment();
    }
    if(!sequence.leading && !receiver.share)return {};
    const auto walls=cells();
    const double volume=tank[2].volume_m3;
    double early=0.;
    Vec first{},last{};
    const unsigned active=receiver.share?receiver.mask:sequence.leading;
    for(std::size_t i=0;i<walls.size();++i)if(active&(1u<<i)){
        const double kg=capacity*walls[i].volume()/volume;
        early+=kg;
        first+=walls[i].center*kg;
    }else last+=walls[i].center*(capacity*walls[i].volume()/volume);
    const double late=capacity-early;
    if(early<=0. || late<=0.)return {};
    const double left=receiver.share?std::min(fuel,early):
                      early-sequence.withdraw(capacity-fuel,early,late,early);
    return (first/early-last/late)*(left/fuel-early/capacity);
}

void TankFeed::inventory(const FuelTanks& layout,double capacity,double fuel){
    const auto walls=layout.cells();
    if(walls.empty() || capacity<=0.)return;
    if(!charges.empty()){
        settle(fuel);
        return;
    }
    body.plan=body_plan(layout.model);
    if(!body.plan)throw std::logic_error("missing fuselage feed layout");
    if(!walls.front().face_count){
        // Several fitted pieces can bound one communicating volume.
        // The loading sequence is by fuel compartment, not by piece.
        const auto bays=body.plan->bays();
        const auto total=layout.tank[2].volume_m3;
        double room=0.;
        Vec root_moment=layout.tank[2].center*total;
        double root_volume=total;
        unsigned feeds=0;
        unsigned ranks=0;
        for(const auto& b:bays){
            Vec first{};
            double volume=0.;
            for(const auto& cell:walls.subspan(b.first,b.count)){
                volume+=cell.volume();
                first+=cell.center*cell.volume();
            }
            const double share=capacity*volume/total;
            if(!b.outlets)feeds|=1u<<charges.size();
            charges.push_back({first/volume,0.,share,volume,0.,0.,0.,b.outlets});
            root_volume-=volume;
            root_moment-=first;
            ranks=std::max(ranks,b.rank);
            room+=share;
        }
        if(root_volume>total*1.e-7){
            // The centre-wing extensions on a 707 or 737-200 share
            // the centre account but not the fuselage cross-section.
            const double kg=fuel*root_volume/total;
            charges.push_back({root_moment/root_volume,kg,capacity-room,root_volume,kg,0.,0.,feeds});
            auto& inner=charges.front();
            inner.kg=inner.level_kg=fuel-kg;
            return;
        }
        if(std::abs(room-capacity)>1.e-4)throw std::logic_error(std::string(layout.model)+" unassigned fuselage volume");
        charges.back().capacity_kg+=capacity-room;
        auto& aft=charges.back();
        aft.kg=std::min({body.plan->aft_margin_kg,aft.capacity_kg,fuel});
        double left=fuel-aft.kg;
        for(unsigned rank=0;rank<=ranks && left>0.;++rank){
            double space=0.;
            for(std::size_t i=0;i<bays.size();++i)if(bays[i].rank==rank)
                space+=charges[i].capacity_kg-charges[i].kg;
            if(space<=0.)continue;
            const double ratio=std::min(1.,left/space);
            for(std::size_t i=0;i<bays.size();++i)if(bays[i].rank==rank){
                auto& c=charges[i];
                const double mass=ratio*(c.capacity_kg-c.kg);
                c.kg+=mass;left-=mass;
            }
            if(ratio<1.)break;
        }
        // Float level in a reservoir system is set by its own volume.
        // A partially loaded start must not pin it to a lower level.
        for(auto& c:charges)c.level_kg=body.plan->proportioned()?c.capacity_kg:c.kg;
        return;
    }
    // The small wing-root portion connected to a caisson uses the
    // caisson's fuel circuit but does not occupy its fuselage volume.
    const auto& body=layout.tank[2];
    const double total=body.volume_m3;
    sequence=layout.sequence;
    early_capacity=0.;
    double root=total;
    Vec first=body.center*total;
    unsigned feeds=0;
    for(std::size_t i=0;i<walls.size();++i){
        const auto& c=walls[i];
        root-=c.volume();
        first-=c.center*c.volume();
        if(!c.outlets)feeds|=1u<<i;
        if(sequence.leading&(1u<<i))early_capacity+=capacity*c.volume()/total;
    }
    const bool roots=root>total*1.e-7;
    charges.reserve(walls.size()+int(roots));
    const double late=capacity-early_capacity;
    const double before=sequence.leading?
        early_capacity-sequence.withdraw(capacity-fuel,early_capacity,late,early_capacity):0.;
    const double receiving=layout.receiver.mass(capacity,fuel);
    auto add=[&](Vec at,double volume,unsigned to,double limit){
        const double share=volume/total;
        double kg=share*fuel;
        if(sequence.leading){
            const bool group=sequence.leading&(1u<<charges.size());
            kg=share*capacity*(group?before/early_capacity:(fuel-before)/late);
        }else if(layout.receiver.share>0.){
            const bool first=layout.receiver.mask&(1u<<charges.size());
            kg=share*(first?receiving/layout.receiver.share:(fuel-receiving)/(1.-layout.receiver.share));
        }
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
    if(body.credit_kg>0.){
        const double ratio=space>0.?std::min(1.,body.credit_kg/space):0.;
        for(auto& c:charges){
            const double kg=std::max(0.,c.capacity_kg-c.kg)*ratio;
            c.kg+=kg;
            c.level_kg=std::max(c.level_kg,c.kg);
            debit+=kg;
        }
        space*=1.-ratio;
        body.credit_kg=0.;
    }
    const double paid=std::clamp(debit,0.,escaped);
    const double refill=space>0.?std::clamp(-debit/space,0.,1.):0.;
    std::array<double,2> feed{},source{};
    unsigned i=0;
    for(auto& c:charges){
        if(escaped>0.)c.kg=std::max(0.,c.kg-c.last_loss_kg*(paid/escaped));
        c.last_loss_kg=0.;
        if(refill>0.){
            c.kg+=(c.capacity_kg-c.kg)*refill;
            c.level_kg=std::max(c.level_kg,c.kg);
        }
        const bool early=sequence.leading&(1u<<i++);
        (c.outlets?source:feed)[int(early)]+=c.kg;
    }
    if(body.primed){
        if(debit>paid)settle_outlets(debit-paid);
        refresh_body();
        return;
    }
    if(debit<=paid)return;
    debit-=paid;
    // Engine and line withdrawals leave the collector first. Instant
    // inventory removals (a lost panel, for example) can exceed that pool.
    const double early=sequence.leading?
        sequence.withdraw(debit,feed[1]+source[1],feed[0]+source[0],early_capacity):0.;
    const double out[]={debit-early,early};
    for(std::size_t j=0;j<charges.size();++j){
        auto& c=charges[j];
        const int group=(sequence.leading&(1u<<j))?1:0;
        const double draw=c.outlets?out[group]-feed[group]:out[group];
        const double available=(c.outlets?source:feed)[group];
        if(available>0.)c.kg*=1.-std::clamp(draw/available,0.,1.);
    }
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
        c.port_wet={};
        if(c.mobile_kg()<=1.e-10 || pull<=1.e-5)continue;
        const double live=i<health.size()?std::clamp(health[i],0.,1.):1.;
        if(i>=std::size_t(body.plan->count)){
            // The two centre-wing extensions communicate with the
            // receiving caisson at the root rather than through a probe.
            c.immersion=1.;
            c.available_kg=std::min(c.kg,rate*fixed_dt);
            continue;
        }
        const auto& bay=body.plan->bays()[i];
        const auto& wall=cells[bay.source];
        const auto fraction=c.mobile_fraction();
        // Invert the volume once at the pickup plane. Cache only when
        // safely away from uncovering. Near a crossing use the current
        // acceleration every step, including transient zero-g recovery.
        const double change=(c.sampled_down-down).squared();
        const int count=bay.screen_count();
        bool near=false;
        for(int j=0;j<count;++j)near|=fraction>=c.low[j]-.04 && fraction<=c.high[j]+.04;
        if(change>1.e-4 || (change>1.e-12 && near)){
            const auto vessel=cells.subspan(bay.first,bay.count);
            for(int index=0;index<count;++index){
                const double plane=down.dot(bay.screen(index))-down.z*wall.center.z;
                c.low[index]=body_fuel_fraction(vessel,down,plane+bay.radius_m);
                c.high[index]=body_fuel_fraction(vessel,down,plane-bay.radius_m);
            }
            c.sampled_down=down;
        }
        // Volume cuts through the bottom and top of each strainer.
        // Interpolate local depth only across this small interval.
        for(int j=0;j<count;++j){
            const double part=std::clamp((fraction-c.low[j])/std::max(1.e-12,c.high[j]-c.low[j]),0.,1.);
            const double x=2.*part-1.;
            c.port_wet[j]=.5+(std::asin(x)+x*std::sqrt(1.-x*x))/std::numbers::pi;
            c.immersion=std::max(c.immersion,c.port_wet[j]);
        }
        // The screen limits flow at the fitted pump differential even
        // when multiple receiver valves are open. No second mass source.
        constexpr double discharge=.66,pressure_pa=240000.;
        const double area=std::numbers::pi*bay.radius_m*bay.radius_m;
        const double throat=discharge*area*std::sqrt(2.*fuel_density_kg_m3*pressure_pa);
        c.available_kg=std::min(c.mobile_kg(),std::min(rate,throat)*c.immersion*live*fixed_dt);
    }
    // The destination float valve opens as its level falls. A common
    // donor can serve both engine-feed cells, and paired cells share a
    // demand according to available mass. Each connection is one-way.
    for(int j=0;j<body.plan->count;++j){
        auto& dest=charges[j];
        const double demand=std::max(0.,dest.level_kg-dest.kg);
        if(demand<=1.e-10 || rate<=0.)continue;
        auto room=[&](const CellCharge& c){
            if(!(c.outlets&(1u<<j)))return 0.;
            const double slack=dest.capacity_kg-dest.kg-c.valve_m3*fuel_density_kg_m3;
            return std::max(0.,std::min(c.available_kg,slack));
        };
        double moved=0.;
        // The last donors filled are the first to transfer. A closed
        // branch cannot block the next rank from serving the sump.
        for(int stage=2;stage>=0 && moved<demand;--stage){
            const auto ranked=[&](std::size_t i){
                return (i>=std::size_t(body.plan->count)?0:int(body.plan->bays()[i].rank))==stage;
            };
            double available=0.;
            for(std::size_t i=0;i<charges.size();++i)if(ranked(i))available+=room(charges[i]);
            if(available<=0.)continue;
            const double fraction=std::max(0.,std::min({demand-moved,rate*fixed_dt-moved,available}))/available;
            for(std::size_t i=0;i<charges.size();++i)if(ranked(i)){
                auto& donor=charges[i];
                const double kg=room(donor)*fraction;
                donor.kg-=kg;
                donor.available_kg-=kg;
                donor.transfer_kg_s-=kg/fixed_dt;
                moved+=kg;
            }
        }
        dest.kg+=moved;
        dest.transfer_kg_s+=moved/fixed_dt;
    }
    return moment();
}

Vec TankFeed::moment()const{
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
