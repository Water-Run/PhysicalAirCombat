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
    // Same arms as the distributed lift and structural relief below.
    static double design_moment(const Airframe& spec){
        return (.106*wing_fraction(spec)*(spec.dry_mass+.75*spec.fuel_capacity_kg)-.172*.076*spec.dry_mass)
               *gravity*spec.limit_g*spec.span_m;
    }
    // Step once per fixed flight integration interval, never at graphics rate.
    void step(const FlightState&, const Actuators&, std::array<double,2> integrity={1.,1.},
              const ElasticState* measured=nullptr);
    // Static displacement under the current lift, fuel and station loads.
    // No integration time is consumed during airborne trim.
    void equilibrate(const FlightState&,const Actuators&,std::array<double,2> integrity={1.,1.});
    void couple(AeroCondition&) const;
    const ElasticState& state() const {return state_;}

private:
    void solve(const FlightState&,const Actuators&,std::array<double,2>,bool equilibrium,const ElasticState* measured=nullptr);
    struct Mode {
        double position=0, rate=0;
        double advance(double equilibrium, double hz, double damping);
    };
    struct Spar { Mode primary, secondary, torsion; };
    std::array<Spar,2> spars_{};
    Mode stabilizer_{};
    ElasticState state_{};
    double span_,wing_mass_,bending_,frequency_,sweep_,wing_share_,fuel_arm_;
    std::array<double,max_stations> arms_{};
    std::array<double,max_legs> outrigger_arm_{};
    double torsional_stiffness_=0.; // N m/rad, generalized tip twist
};

} // namespace aircombat
