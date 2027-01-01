// SPDX-License-Identifier: GPL-3.0-or-later
// Roll and yaw of an airliner with flight control computers. The stick asks
// for a rate of bank, and the same rate carries the bank limits: it falls with
// the bank beyond the one that is kept with a released stick, and reaches zero
// for a full stick at the largest bank. Sources are in docs/flight-controls.md.
#pragma once
#include <algorithm>
#include <cmath>

namespace aircombat {

struct LateralLaw {
    double rate=0.;                 // bank rate for the whole stick, rad/s, zero without this law
    // Degrees of bank: kept with a released stick, reached with a full one,
    // the same while the incidence limit acts, the same beyond the speed limit.
    double hold=33.,most=67.,stalled=45.,fast=45.;
    double vmo_mps=1.e3,mmo=9.;
    // Attitudes and speeds far outside the envelope, from where the law gives
    // up for the rest of the flight.
    struct Upset {
        double bank=125.,nose_up=50.,nose_down=-30.,alpha_up=30.,alpha_down=-10.;
        double slow_mps=0.,fast_mps=1.e3,mach=9.;
    } upset{};
    // Yaw after a failure: stroke of the damper as a share of the rudder with
    // the flaps up and down, and whether turns are still coordinated with flaps.
    double damper=0.,damper_flaps=0.;
    bool coordinated=false;
    bool gear_direct=false;         // the gear brings the elevator into direct law
    double to_flight_s=5.,to_ground_s=2.;

    // The rate the computer asks for, rad/s.
    double demand(double stick,double bank_deg,bool stalling,bool speeding)const{
        const double neutral=speeding?0.:hold;
        const double end=speeding?fast:stalling?stalled:most;
        const double beyond=std::max(0.,std::abs(bank_deg)-neutral)/(end-neutral);
        return rate*std::clamp(stick-std::copysign(beyond,bank_deg),-1.,1.);
    }
    bool lost(double bank,double pitch,double alpha,double cas,double mach)const{
        return std::abs(bank)>upset.bank || pitch>upset.nose_up || pitch<upset.nose_down ||
            alpha>upset.alpha_up || alpha<upset.alpha_down || cas<upset.slow_mps || cas>upset.fast_mps || mach>upset.mach;
    }
};

class LateralControl {
public:
    struct Air {
        double bank_deg=0.,pitch_deg=0.,alpha_deg=0.,cas_mps=0.,tas_mps=0.,mach=0.;
        double bank_rate=0.,p=0.,r=0.;
        // Acceleration in roll from the whole command, rad/s^2, and share of
        // the command that holds one rad/s against the damping of the wing.
        double power=1.,holding=0.;
        bool airborne=true,stalling=false,generators=true;
        double flaps=0.;
    };
    void reset(bool airborne){*this={};blend_=airborne?1.:0.;}
    // Modes first, then the two commands.
    void watch(const LateralLaw&,const Air&,double dt);
    double roll(const LateralLaw&,const Air&,double stick,double dt);
    // `damping` is the gain on the yaw rate that the normal law uses too.
    double yaw(const LateralLaw&,const Air&,double damping,double coordination,double dt);
    bool direct()const{return direct_;}      // the stick moves the surfaces
    bool upset()const{return upset_;}        // still outside the envelope
    double flight()const{return blend_;}
private:
    double blend_=1.,asked_=0.,bias_=0.,turning_=0.,unfed_s_=0.;
    bool direct_=false,upset_=false,given_up_=false,was_direct_=false;
};

} // namespace aircombat
