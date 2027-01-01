// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>

namespace aircombat {

struct WingFlex {
    // Generalized displacement of the first two bending modes [m] and
    // torsion [rad]. The renderer samples the shapes continuously along span.
    double bend_m=0, second_m=0, twist_rad=0;
    double load_n=0, root_moment_nm=0, torsion_nm=0, air_normal_n=0;
};

struct ElasticState {
    std::array<WingFlex,2> wing{};
    // Tip travel of each horizontal surface about its fixed root, and the mean.
    std::array<double,2> tail{},tail_normal_n{};
    double tail_m=0;
};

class ElasticAirframe {
public:
    explicit ElasticAirframe(const Airframe&);
    static double wing_fraction(const Airframe& spec){
        // Exposed span relative to the lifting centrebody. A fit to the
        // whole-aircraft polar, shared by strips, spars and body pressures.
        return std::clamp(.91-.71*spec.plan.ribs[0].span/spec.span_m,.673,.875);
    }
    // Spanwise arm of the wing fuel about the root cut.
    static double tank_arm(const Airframe& spec){
        return std::max(0.,fuel_tanks(spec).tank[1].center.x-spec.plan.ribs[0].span);
    }
    static double tank_arm(const Airframe& spec,double kg){
        const auto& layout=fuel_tanks(spec);
        const double capacity=spec.fuel_capacity_kg*layout.tank[1].share;
        return std::max(0.,tank_arm(spec)+layout.wing_shift(1,capacity,kg).x);
    }
    // Root moment of one wing in steady 1 g flight. Same arms as the
    // distributed lift and structural relief below.
    static double level_moment(const Airframe& spec,double mass,double wing_fuel){
        return gravity*((.106*wing_fraction(spec)*mass-.172*.076*spec.dry_mass)*spec.span_m-
                        tank_arm(spec,wing_fuel)*wing_fuel);
    }
    // First mass moment of the engines on one wing about the root cut.
    static double pod_moment(const Airframe& spec){
        double first=0.;
        for(int i=0;i<spec.engine_count;++i)if(spec.wing_pod(i))
            first+=.5*spec.engine_mass()*(std::abs(spec.units[i].point.x)-spec.plan.ribs[0].span);
        return first;
    }
    // Limit load of the root section. The certified case is the worse of
    // full payload without fuel, which has no relief in the wings, and
    // maximum takeoff mass. Aircraft without certified masses in the table
    // use empty mass plus three quarters of internal fuel.
    static double design_moment(const Airframe& spec){
        if(spec.design_mass_kg<=0.)
            return spec.limit_g*level_moment(spec,spec.dry_mass+.75*spec.fuel_capacity_kg,0.);
        const double dry=spec.zero_fuel_kg>0.?spec.zero_fuel_kg:spec.dry_mass;
        const double fuel=std::min(spec.fuel_capacity_kg,spec.design_mass_kg-dry);
        return spec.limit_g*(std::max(level_moment(spec,dry,0.),
                                      level_moment(spec,spec.design_mass_kg,fuel_load(spec,fuel)[1]))-
                             gravity*pod_moment(spec));
    }
    // Step once per fixed flight integration interval, never at graphics rate.
    void step(const FlightState&, const Actuators&, std::array<double,2> integrity={1.,1.},
              const ElasticState* measured=nullptr);
    // Static displacement under the current lift, fuel and station loads.
    // No integration time is consumed during airborne trim.
    void equilibrate(const FlightState&,const Actuators&,std::array<double,2> integrity={1.,1.});
    void couple(AeroCondition&) const;
    const ElasticState& state() const {return state_;}
    // Shape of the surfaces h later, where the forces of that step act.
    ElasticState arriving(double h)const;

    // One half of the horizontal tail as a cantilever, from its own sections.
    // Lengths and arms are relative to the exposed semispan. Stiffness is per
    // kilogram: the gauge follows from the installed mass, as for the wing.
    struct TailBox {
        double length=0.,air_arm=0.,mass_arm=0.,stiffness_per_kg=0.,hz=0.,yield_m=0.;
    };
    static TailBox tail_box(const Airframe&);

private:
    void solve(const FlightState&,const Actuators&,std::array<double,2>,bool equilibrium,const ElasticState* measured=nullptr);
    struct Mode {
        double position=0, rate=0;
        double advance(double equilibrium, double hz, double damping);
    };
    struct Spar { Mode primary, secondary, torsion; };
    std::array<Spar,2> spars_{};
    TailBox tail_box_;
    std::array<Mode,2> stabilizers_{};
    ElasticState state_{};
    double span_,wing_mass_,bending_,frequency_,sweep_,wing_share_,fuel_arm_;
    const FuelTanks* grouped_=nullptr;
    double side_capacity_{};
    std::array<double,max_stations> arms_{};
    std::array<double,max_legs> outrigger_arm_{};
    double torsional_stiffness_=0.; // N m/rad, generalized tip twist
};

} // namespace aircombat
