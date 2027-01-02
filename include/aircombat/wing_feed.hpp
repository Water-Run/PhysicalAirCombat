// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>

namespace aircombat {
// A sheared, volume-equivalent element of the actual spar/rib interval.
// P(x,y,z) = centre + (x, y + x*rise, z + x*sweep). Stored starboard.
struct WingPocket {
    Vec center,half;
    double rise,sweep,volume_m3;
    int bay,panel,bank;
    bool auxiliary;
    int recess=-1,host=-1;
    Vec local(Vec world) const {
        const Vec d=world-center;
        return {d.x,d.y-rise*d.x,d.z-sweep*d.x};
    }
    Vec position(Vec local)const{
        return center+Vec{local.x,local.y+rise*local.x,local.z+sweep*local.x};
    }
    Vec gradient(Vec down) const {
        return {down.x+rise*down.y+sweep*down.z,down.y,down.z};
    }
};
enum class WingValve { hole,check,pump,valve,electric,ejector,flap,scavenge,motive };
struct WingCharge;
struct WingPassage {
    int from,to;
    WingValve mode;
    Vec inlet,outlet;
    double radius_m;
    double transfer(const WingCharge& a,const WingCharge& b,std::span<const WingPocket> geometry,
                    double drive,double dt)const;
};
struct WingPickup {
    int cell;
    Vec point;
    double radius_m;
    unsigned pairs;
    bool opposed=false; // upper and lower auxiliary impellers share one outlet
};
struct WingPlan {
    std::string_view id;
    int first,count,link,links,port,ports;
    int pack_inlet=-1;
    double open_deficit_kg{},pack_pa{},flap_pa{};
    std::span<const WingPocket> cells()const;
    std::span<const WingPassage> connections()const;
    std::span<const WingPickup> pickups()const;
};
const WingPlan* wing_plan(std::string_view id);

struct WingCharge {
    double kg{}, limit_kg{}, leak_kg{}, transfer_kg_s{};
    // Liquid retained behind the delivery check is already part of kg.
    double riser_kg{};
    Vec relaxed{0.,-1.,0.},down{},gradient{};
    double acceleration{},wave_number{};
    double plane{},in{},out{};
    double depth(Vec p)const{return gradient.dot(p)-plane;}
    double fraction()const{return limit_kg>0.?kg/limit_kg:0.;}
    double mobile_kg()const{return std::max(0.,kg-riser_kg);}
    double pool_fraction()const{return limit_kg>0.?mobile_kg()/limit_kg:0.;}
};
struct WingSupply {
    double wet{},pressure{},exposed_s{},rate_kg_s{};
    double lower{},upper{};
    double section_m2{},riser_capacity_kg{},refill_kg_s{};
    bool open{};
};
struct WingRelease {
    Vec attached{},carried{}; // aircraft axes, before and after the coupling empties
    double discharge_kg{};
};
struct WingFeed {
    const WingPlan* plan=nullptr;
    std::vector<WingCharge> cells;
    std::vector<double> exchanged_kg;
    std::array<WingSupply,max_engines/2> pumps{};
    double accounted_kg{},trapped_kg{},auxiliary_kg{},capacity_kg{},rated_kg{};
    double through_kg{},unassigned_kg{},credit_kg{};
    std::array<double,2> space_kg{};
    double bank_kg{},bank_limit_kg{};
    double flap_kg{},flap_limit_kg{},flap_drive{},pack_access{};
    double shaft_drive=1.; // pump on the accessory drives, for jet pumps with their own motive fuel
    bool receiving=false;
    double main_deficit()const{return std::max(0.,rated_kg-flap_limit_kg-accounted_kg+flap_kg);}
    struct Bank {
        double usable_kg{},mass_kg{},incoming_kg{},rated_kg_s{};
    };
    std::array<Bank,max_engines/2> banks{};
    int crossfeed=-1; // main tank whose pumps now override the others
    Vec shift{},initial_offset{};
    void fill(const FuelTanks&,double capacity,double fuel);
    void equilibrate(const FuelTanks&,int side,Vec gravity_at_datum);
    void moment(const FuelTanks&,int side);
    WingRelease uncouple(const FuelTanks&,int side,double fuel_kg)const;
    void settle(double fuel);
    void step(const FuelTanks&,int side,Vec at_datum,double power,double dt,
              Vec omega={},Vec alpha={},double electrical=0.);
    void refresh();
    double pressure(int engine)const;
    bool feeds(int pickup,int engine)const;
    void request(int engine,double kg_s);
    int locate(int panel,int bay,Vec position)const;
    double breach_head(int index,Vec position,double height_fraction)const;
    double panel_fill(int panel)const;
};
} // namespace aircombat
