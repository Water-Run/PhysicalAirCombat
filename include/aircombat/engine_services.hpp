// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/rotor.hpp>

namespace aircombat::rotor {
inline constexpr double pa_per_psi=6894.757293168;

// Positive displacement pump, elastic delivery gallery, bearing clearances
// and a spring relief valve. Quantities in SI except for the gauge reading.
// The pump and metal constants are estimates, not service limits.
struct Lubrication {
    double temperature_k{},pressure_pa{};
    double compliance{},pumped_m3{},returned_m3{};
    double gauge_psi() const {return pressure_pa/pa_per_psi;}
    void step(double mass_kg,double shaft_w,double speed,double metal_k,const Air& air,
              bool running,double dt);
};

// An augmenter branch in the turbine fuel control. Fuel in the header
// has already left the aircraft tank. Its discharge may burn or purge.
// Opening a throttle does not by itself establish a flame.
struct Augmentor {
    double stored_kg{},metered_kg_s{},burned_kg_s{},purged_kg_s{};
    double valve_kg_s{}; // instantaneous flow at the metering spool
    double fraction{},charge_kg{},residence_s{},reaction_s{};
    void step(const Design&,const cycle::Map&,const Air&,double request,double full_n,
              double dry_n,double max_rise_n,double dt);
};
} // namespace aircombat::rotor
