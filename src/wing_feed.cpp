// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/systems.hpp>
#include <algorithm>
#include <bit>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
#include "aircraft/wing_feed.inc"
constexpr double rho=fuel_density_kg_m3;
constexpr double delivery_pa=240000.; // common line rating, same as a delivery breach

// Exact central branch of the cuboid volume integral. Away from this
// branch use the same inversion as the other free surfaces. The projection
// includes shear, so the x component changes with sweep and dihedral.
double plane(Vec n,Vec h,double fill){
    const double x=std::abs(n.x*h.x),y=std::abs(n.y*h.y),z=std::abs(n.z*h.z);
    const double widest=std::max({x,y,z}),extent=x+y+z;
    if(fill<=0.)return extent;
    if(fill>=1.)return -extent;
    const double level=widest*(1.-2.*fill);
    if(std::abs(level)<=2.*widest-extent)return level;
    const double norm=n.length();
    return norm>1.e-8?surface_coordinate(n/norm,h,fill)*norm:0.;
}

double pocket_plane(std::span<const WingPocket> boxes,const WingPocket& box,Vec n,double fill){
    const auto h=box.half;
    if(box.recess<0 || fill<=0. || fill>=1. || n.squared()<1.e-12)return plane(n,h,fill);
    const auto& insert=boxes[box.recess];
    const auto offset=box.local(insert.center);
    const double gross=box.volume_m3+insert.volume_m3;
    const Vec axis=n/n.squared();
    const double shift=n.dot(offset);
    double hi=std::abs(n.x*h.x)+std::abs(n.y*h.y)+std::abs(n.z*h.z),lo=-hi;
    for(int k=0;k<19;++k){
        const double middle=.5*(hi+lo);
        const double wet=gross*tank_level_at(n,h,axis*middle)-
            insert.volume_m3*tank_level_at(n,insert.half,axis*(middle-shift));
        if(wet>fill*box.volume_m3)lo=middle;
        else hi=middle;
    }
    return .5*(hi+lo);
}

double wetted(double depth,double radius){
    if(depth<=-radius)return 0.;
    if(depth>=radius)return 1.;
    const double q=depth/radius;
    return .5+(std::asin(q)+q*std::sqrt(1.-q*q))/std::numbers::pi;
}

// Mean head over the wetted part of a round opening. A hole that is not yet
// covered runs as a weir: its stream is driven by the depth above its lower
// edge, and liquid below its centre still leaves the cell.
double opening_head(double depth,double radius){
    return depth>=radius?depth:std::max(0.,.5*(depth+radius));
}

} // namespace

double WingPassage::transfer(const WingCharge& a,const WingCharge& b,std::span<const WingPocket> geo,
                             double drive,double dt)const{
    if(radius_m<=0. || dt<=0.)return 0.;
    const auto& p=*this;
    // Vented cells, common ullage pressure. Submerged openings see the
    // differential liquid head. A dry receiving port has no back pressure.
    const double ha=a.depth(p.inlet),hb=b.depth(p.outlet);
    double head=opening_head(ha,p.radius_m*a.acceleration)-opening_head(hb,p.radius_m*b.acceleration);
    const bool active=p.mode!=WingValve::hole && p.mode!=WingValve::check;
    if(active){
        if(drive<=0. || a.kg<=0. || b.kg>=b.limit_kg)return 0.;
        // Include the static lift on a transfer line. The limits of the
        // supply gallery are set by the pump, bore and liquid at its inlet.
        const Vec travel=geo[p.to].position(p.outlet)-geo[p.from].position(p.inlet);
        head+=drive*drive*delivery_pa/(rho*gravity)+.5*(a.down+b.down).dot(travel);
    }
    if(head==0. || (head<0. && p.mode!=WingValve::hole))return 0.;
    const auto& donor=head>0.?a:b;
    const auto& receiver=head>0.?b:a;
    if(donor.mobile_kg()<=0. || receiver.kg>=receiver.limit_kg || donor.acceleration<=1.e-6)return 0.;
    const double wet=wetted(head>0.?ha:hb,p.radius_m*donor.acceleration);
    if(wet==0.)return 0.;
    constexpr double cd=.62;
    const double area=std::numbers::pi*p.radius_m*p.radius_m;
    const double mass=cd*area*rho*std::sqrt(2.*gravity*std::abs(head))*wet*dt;
    return std::copysign(mass,head);
}
std::span<const WingPocket> WingPlan::cells()const{return {pockets+first,std::size_t(count)};}
std::span<const WingPassage> WingPlan::connections()const{return {passages+link,std::size_t(links)};}
std::span<const WingPickup> WingPlan::pickups()const{return {aircombat::pickups+port,std::size_t(ports)};}
const WingPlan* wing_plan(std::string_view id){
    for(const auto& item:plans)if(item.id==id)return &item;
    return nullptr;
}

void WingFeed::fill(const FuelTanks& layout,double capacity,double fuel){
    if(!plan)plan=wing_plan(layout.model);
    if(!plan)throw std::logic_error("missing wing circuit");
    if(!cells.empty()){settle(fuel);return;}
    cells.resize(plan->count);
    exchanged_kg.resize(plan->links);
    rated_kg=capacity;
    const auto geometry=plan->cells();
    double volume[2]{};
    double bank=0.,flap_volume=0.;
    for(const auto& c:geometry){
        volume[c.auxiliary]+=c.volume_m3;
        if(c.bank>=0)bank+=c.volume_m3;
        if(plan->pack_inlet>=0 && c.bay<0)flap_volume+=c.volume_m3;
    }
    flap_limit_kg=capacity*flap_volume/(volume[0]+volume[1]);
    const double flap=std::clamp(fuel-(capacity-flap_limit_kg),0.,flap_limit_kg);
    const double outer=layout.auxiliary.mass(capacity,fuel);
    bank_limit_kg=capacity*bank/(volume[0]+volume[1]);
    const double supplied=std::min(fuel-outer,bank_limit_kg);
    const auto& spec=airframe(layout.model);
    // Mains are serviced for equal endurance: each takes the same share of
    // what its own engines burn, until the smaller one is full.
    std::array<double,max_engines/2> room{},load{};
    for(const auto& c:geometry)if(c.bank>=0)room.at(c.bank)+=bank_limit_kg*c.volume_m3/bank;
    for(int e=0;e<spec.engine_count;++e){
        unsigned served=0;
        for(const auto& tap:plan->pickups())
            if(geometry[tap.cell].bank>=0 && (tap.pairs&(1u<<(e/2))))served|=1u<<geometry[tap.cell].bank;
        for(std::size_t b=0;b<banks.size();++b)if(served&(1u<<b))
            banks[b].rated_kg_s+=.5*design_fuel_flow(spec.units[e])/std::popcount(served);
    }
    double due=supplied;
    for(std::size_t round=0;round<room.size() && due>1.e-9;++round){
        double sum=0.;
        for(std::size_t b=0;b<room.size();++b)if(load[b]<room[b])sum+=banks[b].rated_kg_s;
        if(sum<=0.)break;
        const double offered=due;
        for(std::size_t b=0;b<room.size();++b)if(load[b]<room[b]){
            const double kg=std::min(room[b]-load[b],offered*banks[b].rated_kg_s/sum);
            load[b]+=kg;due-=kg;
        }
    }
    // What is left belongs to a bank without an engine of its own.
    double free=0.;
    for(std::size_t b=0;b<room.size();++b)free+=room[b]-load[b];
    if(free>0.)for(std::size_t b=0;b<room.size();++b)load[b]+=std::min(1.,due/free)*(room[b]-load[b]);
    for(std::size_t i=0;i<cells.size();++i){
        const auto& box=geometry[i];
        auto& c=cells[i];
        c.limit_kg=rho*box.volume_m3;
        c.wave_number=std::numbers::pi/(2.*std::max(box.half.x*std::hypot(1.,box.sweep),box.half.z));
        space_kg[box.auxiliary]+=c.limit_kg;
        if(box.bank>=0){
            banks.at(box.bank).usable_kg+=bank_limit_kg*box.volume_m3/bank;
            c.kg=load[box.bank]*(bank_limit_kg*box.volume_m3/bank)/room[box.bank];
        }
        else if(box.auxiliary)c.kg=outer*box.volume_m3/volume[1];
        else if(flap_volume>0. && box.bay<0)c.kg=flap*box.volume_m3/flap_volume;
        else c.kg=std::max(0.,fuel-outer-supplied-flap)*box.volume_m3/(volume[0]-bank-flap_volume);
    }
    for(int j=0;j<plan->ports;++j){
        const int index=plan->pickups()[j].cell;
        auto& box=cells[index];
        auto& pump=pumps[j];
        const auto& tap=plan->pickups()[j];
        const auto& chamber=geometry[index];
        double rated=0.;
        for(int e=0;e<spec.engine_count;e+=2)if(tap.pairs&(1u<<(e/2)))rated+=design_fuel_flow(spec.units[e]);
        // Size the local delivery tube from the sum of engine ratings
        // and the same representative line velocity as the engine runs.
        // The vertical riser ends at the upper wall above its strainer.
        const double length=(chamber.host>=0?2.*geometry[chamber.host].half.y:2.*chamber.half.y)-
            (tap.point.y+chamber.half.y);
        pump.section_m2=rated/(rho*delivery_velocity_mps);
        pump.riser_capacity_kg=rho*length*pump.section_m2;
        if(!(pump.riser_capacity_kg>0. && pump.riser_capacity_kg<box.limit_kg))
            throw std::logic_error(std::string(layout.model)+" fuel riser outside pickup bay");
        capacity_kg+=box.limit_kg;
        // Hot start represents service after priming. A flap retains
        // charge from its immediately adjoining supply only. No remote
        // fuel jumps a dry rib, even on an almost empty aircraft.
        if(pump.open){
            for(const auto& pipe:plan->connections()){
                if(pipe.mode!=WingValve::check || pipe.to!=index || geometry[pipe.from].bank!=geometry[index].bank)continue;
                auto& from=cells[pipe.from];
                const double kg=std::min(std::max(0.,box.limit_kg-box.kg),from.kg);
                box.kg+=kg;
                from.kg-=kg;
            }
            box.riser_kg=std::min(box.kg,pump.riser_capacity_kg);
        }
    }
    accounted_kg=fuel;
    refresh();
}

void WingFeed::refresh(){
    trapped_kg=auxiliary_kg=bank_kg=flap_kg=0.;
    for(auto& b:banks)b.mass_kg=0.;
    for(const auto& outlet:plan->pickups())trapped_kg+=cells[outlet.cell].kg;
    const auto geo=plan->cells();
    for(std::size_t i=0;i<cells.size();++i){
        if(geo[i].auxiliary)auxiliary_kg+=cells[i].kg;
        if(plan->pack_inlet>=0 && geo[i].bay<0)flap_kg+=cells[i].kg;
        if(geo[i].bank>=0){
            banks[geo[i].bank].mass_kg+=cells[i].kg;
            bank_kg+=cells[i].kg;
        }
    }
    if(plan->pack_inlet>=0){
        if(main_deficit()>=plan->open_deficit_kg)receiving=true;
        if(main_deficit()<=1.e-8)receiving=false;
    }
    // A main tank with fuel for longer than another feeds the engines of both
    // through the crossfeed manifold until they are level again. Its pumps then
    // have the higher pressure and the check valves of the others stay shut.
    // On the 747-400 these are the override pumps of mains 2 and 3.
    double shortest=1.e30,longest=-1.;
    int richest=-1;
    for(std::size_t b=0;b<banks.size();++b)if(banks[b].rated_kg_s>0.){
        const double seconds=banks[b].mass_kg/banks[b].rated_kg_s;
        shortest=std::min(shortest,seconds);
        if(seconds>longest){longest=seconds;richest=static_cast<int>(b);}
    }
    if(richest<0)return;
    const auto surplus=[&](int b){return banks[b].mass_kg-shortest*banks[b].rated_kg_s;};
    if(crossfeed>=0 && surplus(crossfeed)<=0.)crossfeed=-1;
    if(crossfeed<0 && surplus(richest)>.02*banks[richest].usable_kg)crossfeed=richest;
}

bool WingFeed::feeds(int pickup,int engine)const{
    const auto taps=plan->pickups();
    if(!pumps[pickup].open)return false;
    if(crossfeed>=0){
        const auto geo=plan->cells();
        for(std::size_t i=0;i<taps.size();++i)
            if(pumps[i].open && geo[taps[i].cell].bank==crossfeed)return geo[taps[pickup].cell].bank==crossfeed;
    }
    return taps[pickup].pairs&(1u<<(engine/2));
}

void WingFeed::equilibrate(const FuelTanks& layout,int side,Vec down){
    // A trimmed flight begins with a common free surface in each set
    // of communicating cells. Do not equalise through check valves,
    // isolated feed tanks or powered lines. No time elapses in trim.
    if(!plan || accounted_kg<=0. || down.squared()<1.e-9)return;
    if(!side)down.x=-down.x;
    down=down.normalized();
    const auto geo=plan->cells();
    std::vector<int> group(cells.size());
    for(int i=0;i<plan->count;++i)group[i]=i;
    for(const auto& p:plan->connections())if(p.mode==WingValve::hole){
        const int a=group[p.from],b=group[p.to];
        if(a!=b)for(auto& family:group)if(family==b)family=a;
    }
    for(int j=0;j<plan->count;++j){
        auto& c=cells[j];
        c.relaxed=c.down=down;
        c.gradient=geo[j].gradient(down);
        c.acceleration=1.;
    }
    for(int g=0;g<plan->count;++g)if(group[g]==g){
        std::vector<int> ids;
        double lo=1.e6,hi=-1.e6,mass=0.;
        for(int j=0;j<plan->count;++j)if(group[j]==g){
            const auto& c=cells[j];
            const auto n=c.gradient,h=geo[j].half;
            const double extent=std::abs(n.x*h.x)+std::abs(n.y*h.y)+std::abs(n.z*h.z);
            const double at=down.dot(geo[j].center);
            lo=std::min(lo,at-extent);hi=std::max(hi,at+extent);
            ids.push_back(j);
            mass+=c.mobile_kg();
        }
        if(ids.size()<2 || mass<=0.)continue;
        auto amount=[&](int j,double level){
            const auto& c=cells[j];
            const auto& box=geo[j];
            const auto u=c.gradient/c.gradient.squared();
            const double intercept=level-down.dot(box.center);
            double volume=(box.volume_m3+(box.recess<0?0.:geo[box.recess].volume_m3))*
                tank_level_at(c.gradient,box.half,u*intercept);
            if(box.recess>=0){
                const auto& well=geo[box.recess];
                volume-=well.volume_m3*tank_level_at(c.gradient,well.half,u*(level-down.dot(well.center)));
            }
            return std::clamp(rho*volume,0.,c.limit_kg-c.riser_kg);
        };
        for(int n=0;n<48;++n){
            const double mid=(lo+hi)*.5;
            double sum=0.;
            for(int j:ids)sum+=amount(j,mid);
            if(sum>mass)lo=mid;
            else hi=mid;
        }
        double remainder=mass;
        for(int j:ids){
            const double kg=amount(j,hi);
            cells[j].kg=cells[j].riser_kg+kg;
            remainder-=kg;
        }
        for(int j:ids){
            auto& c=cells[j];
            const double kg=std::clamp(remainder,-c.mobile_kg(),c.limit_kg-c.kg);
            c.kg+=kg;remainder-=kg;
            if(remainder==0.)break;
        }
    }
    refresh();
    // The trim calculation already balances the aircraft about its
    // registered loaded centre. Do not install that static load twice.
    // Save this offset only at initialisation. All subsequent transports,
    // local damage and withdrawals change the actual first moment.
    initial_offset={};
    moment(layout,side);
    initial_offset=shift;
    shift={};
}

void WingFeed::settle(double fuel){
    // One authoritative debit: the previous interval's measured JSBSim
    // mass difference. Reserve local wall losses first, then feed the
    // engines in proportion to their metered requests. No virtual supply.
    if(!plan || cells.empty())return;
    if(credit_kg>0.){
        const double space=space_kg[0]+space_kg[1]-accounted_kg;
        const double ratio=space>0.?std::min(1.,credit_kg/space):0.;
        for(auto& c:cells)c.kg+=ratio*(c.limit_kg-c.kg);
        accounted_kg+=credit_kg;
        credit_kg=0.;
    }
    double debit=accounted_kg-fuel;
    if(debit==0.){
        for(auto& c:cells)c.leak_kg=0.;
        return;
    }
    const auto taps=plan->pickups();
    if(debit>0.){
        double escaped=0.;
        for(const auto& c:cells)escaped+=c.leak_kg;
        const double paid=std::min(debit,escaped);
        if(escaped>0.)for(auto& c:cells){
            c.kg=std::max(0.,c.kg-c.leak_kg*(paid/escaped));
            c.riser_kg=std::min(c.kg,c.riser_kg);
            c.leak_kg=0.;
        }
        debit-=paid;
        for(std::size_t round=0;round<taps.size() && debit>1.e-12;++round){
            double request=0.;
            for(std::size_t j=0;j<taps.size();++j)
                if(cells[taps[j].cell].kg>0.)request+=pumps[j].rate_kg_s;
            const double owed=debit;
            double weight=0.;
            if(request<=0.)for(const auto& t:taps)weight+=cells[t.cell].kg;
            if(request==0. && weight==0.)break;
            for(std::size_t j=0;j<taps.size();++j){
                auto& c=cells[taps[j].cell];
                const double portion=request>0.?pumps[j].rate_kg_s/request:c.kg/weight;
                const double draw=std::min(owed*portion,c.kg);
                c.riser_kg=std::max(0.,c.riser_kg-draw);
                c.kg-=draw;debit-=draw;
            }
        }
        if(debit>1.e-10){
            // Instantaneous disconnection, test fixture reload or bulk
            // inventory reduction. Record separately from pumped flow.
            unassigned_kg+=debit;
            double remaining=0.;
            for(const auto& c:cells)remaining+=c.kg;
            const double ratio=remaining>0.?std::clamp(fuel/remaining,0.,1.):0.;
            for(auto& c:cells){c.kg*=ratio;c.riser_kg*=ratio;}
        }
    }else{
        double space=0.;
        for(const auto& c:cells)space+=std::max(0.,c.limit_kg-c.kg);
        const double fraction=space>0.?std::min(1.,-debit/space):0.;
        for(auto& c:cells){
            c.kg+=std::max(0.,c.limit_kg-c.kg)*fraction;
            c.leak_kg=0.;
        }
    }
    accounted_kg=fuel;
    refresh();
}

void WingFeed::step(const FuelTanks& layout,int side,Vec at_datum,double power,double dt,
                    Vec omega,Vec alpha,double electrical){
    const auto geo=plan->cells();
    const auto pipes=plan->connections();
    const auto taps=plan->pickups();
    for(std::size_t i=0;i<cells.size();++i){
        auto& c=cells[i];
        c.in=c.out=c.transfer_kg_s=0.;
        Vec arm=geo[i].center;
        if(!side)arm.x=-arm.x;
        Vec pull=at_datum-(alpha.cross(arm)+omega.cross(omega.cross(arm)))/gravity;
        if(!side)pull.x=-pull.x;
        // First free-surface mode of a rectangular bay, in the
        // overdamped limit. Lag the direction, not the available head:
        // an unloaded line cannot retain a fictitious gravity pressure.
        c.acceleration=pull.length();
        const double k=c.wave_number,h=2.*geo[i].half.y*c.pool_fraction();
        const double frequency=std::sqrt(gravity*c.acceleration*k*std::tanh(k*std::max(0.,h)));
        if(c.kg<=1.e-9)c.relaxed=pull;
        else c.relaxed+=(pull-c.relaxed)*(-std::expm1(-dt*frequency));
        c.down=c.relaxed.normalized()*c.acceleration;
        c.gradient=geo[i].gradient(c.down);
        c.plane=pocket_plane(geo,geo[i],c.gradient,c.pool_fraction());
    }
    // All links see the same old surfaces. A node may divide its charge
    // among many neighbours, or be filled by several donors. Scale
    // outgoing and incoming sums *before* applying any exchange.
    through_kg=0.;
    for(auto& bank:banks)bank.incoming_kg=0.;
    for(std::size_t i=0;i<pipes.size();++i){
        const auto& p=pipes[i];
        auto& a=cells[p.from];
        auto& b=cells[p.to];
        double drive=power;
        if(p.mode==WingValve::flap)drive=receiving?flap_drive*std::sqrt(plan->flap_pa/delivery_pa):0.;
        else if(p.mode==WingValve::electric)drive=electrical;
        else if(p.mode==WingValve::motive)drive=shaft_drive;
        else if(p.mode==WingValve::ejector || p.mode==WingValve::scavenge){
            // Scavenge requires motive flow from the receiving main's
            // own boost circuit, not another engine's electrical supply.
            drive=0.;
            for(std::size_t j=0;j<taps.size();++j)if(taps[j].cell==p.to)
                drive=power*std::sqrt(pumps[j].pressure);
        }else if(p.mode==WingValve::valve && accounted_kg-auxiliary_kg>layout.auxiliary.transfer_at_kg)
            drive=0.;
        double transfer=p.transfer(a,b,geo,drive,dt);
        if(p.mode==WingValve::flap)transfer=std::min(transfer,main_deficit());
        // A scavenge pickup makes good what the engines on that pump draw
        // at their rating, and no more.
        if(p.mode==WingValve::scavenge || p.mode==WingValve::motive)for(std::size_t j=0;j<taps.size();++j)if(taps[j].cell==p.to)
            transfer=std::min(transfer,pumps[j].section_m2*rho*delivery_velocity_mps*dt);
        exchanged_kg[i]=transfer;
        if(geo[p.to].bank>=0 && geo[p.from].bank<0)banks[geo[p.to].bank].incoming_kg+=transfer;
        if(transfer>0.){a.out+=transfer;b.in+=transfer;}
        else{b.out-=transfer;a.in-=transfer;}
    }
    for(auto& c:cells){
        c.in=c.in>0.?std::clamp((c.limit_kg-c.kg)/c.in,0.,1.):1.;
        c.out=c.out>0.?std::min(1.,c.mobile_kg()/c.out):1.;
    }
    for(std::size_t i=0;i<pipes.size();++i){
        double kg=exchanged_kg[i];
        if(kg==0.)continue;
        const auto& p=pipes[i];
        auto& a=cells[p.from];
        auto& b=cells[p.to];
        if(geo[p.to].bank>=0 && geo[p.from].bank<0){
            // The level valves are independent. An emptied inboard
            // receiver cannot grant space to an already full outer one.
            const auto& bank=banks[geo[p.to].bank];
            kg*=std::clamp((bank.usable_kg-bank.mass_kg)/bank.incoming_kg,0.,1.);
        }
        kg*=kg>0.?std::min(a.out,b.in):std::min(a.in,b.out);
        exchanged_kg[i]=kg;
        a.kg-=kg;b.kg+=kg;
        a.transfer_kg_s-=kg/dt;b.transfer_kg_s+=kg/dt;
        through_kg+=std::abs(kg);
    }
    for(auto& c:cells)if(c.kg<0. && c.kg> -1.e-10)c.kg=0.;
    refresh();
    for(std::size_t i=0;i<taps.size();++i){
        const auto& t=taps[i];
        auto& c=cells[t.cell];
        const auto& box=geo[t.cell];
        auto& pump=pumps[i];
        c.plane=plane(c.gradient,box.half,c.pool_fraction());
        const double g=c.acceleration;
        const bool liquid=g>1.e-6 && c.mobile_kg()>1.e-9;
        const Vec top{t.point.x,-t.point.y,t.point.z};
        pump.lower=liquid?wetted(c.depth(t.point),t.radius_m*g):0.;
        pump.upper=liquid && t.opposed?wetted(c.depth(top),t.radius_m*g):0.;
        pump.wet=std::max(pump.lower,pump.upper);
        pump.exposed_s=pump.wet>0.?0.:pump.exposed_s+dt;
        const double depth=t.opposed?std::max(c.depth(top),c.depth(t.point)):c.depth(t.point);
        const double head_pa=rho*gravity*std::max(0.,depth);
        const double drive_pa=delivery_pa*power*power;
        const double refill=.62*pump.section_m2*pump.wet*std::sqrt(2.*rho*(drive_pa+head_pa));
        const double moved=std::min({c.mobile_kg(),std::max(0.,pump.riser_capacity_kg-c.riser_kg),dt*refill});
        c.riser_kg+=moved;
        pump.refill_kg_s=moved/dt;
        // The downstream pump can draw a primed column until the liquid
        // is exhausted. An uncovered inlet supplies no extra fuel. The
        // measured debit, not a pressure timer, runs down that column.
        const double prime=c.riser_kg/pump.riser_capacity_kg;
        pump.pressure=std::clamp(power*power*prime,0.,1.);
        pump.open=power>0. && c.kg>0. && pump.pressure>(pump.open?.115:.22);
        pump.rate_kg_s=0.;
    }
    moment(layout,side);
}

void WingFeed::moment(const FuelTanks& layout,int side){
    const auto geo=plan->cells();
    // Use the instantaneous first moment, including losses and refills.
    // Remove only the nominal contribution already included by wing_shift.
    const double outer=layout.auxiliary.mass(rated_kg,accounted_kg);
    const double reference[]{(accounted_kg-outer)/space_kg[0],space_kg[1]>0.?outer/space_kg[1]:0.};
    shift={};
    if(accounted_kg>1.e-7){
        for(std::size_t i=0;i<cells.size();++i){
            auto at=geo[i].center;
            if(geo[i].recess>=0){
                const auto& seat=geo[geo[i].recess];
                at+=(at-seat.center)*(seat.volume_m3/geo[i].volume_m3);
            }
            shift+=at*(cells[i].kg-cells[i].limit_kg*reference[geo[i].auxiliary]);
        }
        shift=shift/accounted_kg;
        if(!side)shift.x=-shift.x;
        shift-=initial_offset;
    }
}

WingRelease WingFeed::uncouple(const FuelTanks& layout,int side,double fuel_kg)const{
    // The last FDM withdrawal can follow the surface solve. Take a
    // snapshot on departure only, without advancing any pump or valve.
    auto load=*this;
    load.settle(fuel_kg);
    const auto position=[&]{
        load.moment(layout,side);
        return layout.tank[side].center+layout.wing_shift(side,rated_kg,load.accounted_kg)+load.shift;
    };
    WingRelease result;
    result.attached=position();
    // The check valve isolates the bulk liquid in the pickup bay.
    // Only the already primed column of an open branch can escape.
    // The column is part of cell.kg, never an additional fuel mass.
    for(int j=0;j<plan->ports;++j){
        if(!pumps[j].open)continue;
        auto& c=load.cells[plan->pickups()[j].cell];
        const double kg=std::min({c.riser_kg,c.kg,load.accounted_kg});
        if(kg<=0.)continue;
        c.riser_kg-=kg;
        c.kg-=kg;
        load.accounted_kg-=kg;
        result.discharge_kg+=kg;
    }
    result.carried=load.accounted_kg>1.e-7?position():result.attached;
    return result;
}

double WingFeed::pressure(int engine)const{
    if(!plan)return 0.;
    const auto taps=plan->pickups();
    double pressure=0.;
    for(std::size_t i=0;i<taps.size();++i)if(feeds(static_cast<int>(i),engine))
        pressure=std::max(pressure,pumps[i].pressure);
    return pressure;
}

void WingFeed::request(int engine,double kg_s){
    if(!plan)return;
    const auto taps=plan->pickups();
    double sum=0.;
    for(std::size_t i=0;i<taps.size();++i)if(feeds(static_cast<int>(i),engine))
        sum+=pumps[i].pressure;
    if(sum>0.)for(std::size_t i=0;i<taps.size();++i)if(feeds(static_cast<int>(i),engine))
        pumps[i].rate_kg_s+=kg_s*pumps[i].pressure/sum;
}

int WingFeed::locate(int panel,int bay,Vec position)const{
    if(!plan)return -1;
    position.x=std::abs(position.x);
    double best=1.e30;
    int at=-1;
    int i=0;
    for(const auto& box:plan->cells()){
        if(panel>=0?box.panel==panel:box.bay==bay){
            const auto v=box.local(position);
            const double x=std::max(0.,std::abs(v.x)-box.half.x);
            const double z=std::max(0.,std::abs(v.z)-box.half.z);
            const double r=x*x+z*z;
            if(box.host>=0 && r<1.e-12 && v.y<=box.half.y)return i;
            if(r<best && box.host<0){best=r;at=i;}
        }
        ++i;
    }
    return at;
}

double WingFeed::breach_head(int index,Vec position,double height_fraction)const{
    // Map the measured lower/upper wall into this one hydraulic element.
    // A point in a neighbouring spar interval cannot set the head here.
    const auto geometry=plan->cells();
    const auto& box=geometry[index];
    const auto& c=cells[index];
    if(c.acceleration<=1.e-6 || c.mobile_kg()<=0.)return 0.;
    position.x=std::abs(position.x);
    auto local=box.local(position);
    local.x=std::clamp(local.x,-box.half.x,box.half.x);
    local.z=std::clamp(local.z,-box.half.z,box.half.z);
    local.y=(2.*saturate(height_fraction)-1.)*box.half.y;
    const double level=pocket_plane(geometry,box,c.gradient,c.pool_fraction());
    return std::max(0.,c.gradient.dot(local)-level);
}

double WingFeed::panel_fill(int panel)const{
    if(!plan)return 0.;
    double mass=0.,capacity=0.;
    for(std::size_t j=0;j<cells.size();++j)if(plan->cells()[j].panel==panel){
        mass+=cells[j].kg;capacity+=cells[j].limit_kg;
    }
    return capacity>0.?std::clamp(mass/capacity,0.,1.):0.;
}
} // namespace aircombat
