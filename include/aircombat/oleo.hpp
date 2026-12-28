// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
// A wheel group carries one physical leg. For a level runway the share of
// stiffness, fluid flow and stored work per wheel must sum to one leg.
struct StrutResponse {
    double load_n=0.,piston_m=0.,tyre_m=0.,buffer_m=0.;
    double elastic_j=0.,dissipation_w=0.,buffer_n=0.;
};

class Oleo {
    double rate{},damper{},moving_mass{},full_static{};
    double tyre_fraction{},travel{},buffer_rate{},buffer_damper{};
public:
    Oleo()=default;
    Oleo(double share_kg,double compression_m,double full_fuel_m,double piston_limit_m,
         double radius_m,double width_m,double pressure_pa){
        // Approximate the footprint as an ellipse spanning the tread width.
        // Pressure * area fixes its chord. Its sagitta is the equivalent
        // static tyre compliance, not a measurement of carcass deflection.
        const double nominal=share_kg*gravity;
        const double half=2.*nominal/(std::numbers::pi*width_m*pressure_pa);
        if(!(half>0. && half<radius_m && compression_m>0. && piston_limit_m>compression_m))
            throw std::invalid_argument("Unphysical strut geometry or tyre pressure");
        const double tyre=radius_m-std::sqrt(radius_m*radius_m-half*half);
        if(!(tyre>0. && tyre<compression_m))throw std::invalid_argument("Tyre exhausts static travel");
        tyre_fraction=tyre/compression_m;
        travel=piston_limit_m/(1.-tyre_fraction);
        if(!(full_fuel_m>=compression_m && full_fuel_m<travel))
            throw std::invalid_argument("No suspension reserve at full fuel");
        full_static=full_fuel_m;
        moving_mass=share_kg;
        rate=nominal/compression_m;
        damper=1.28*std::sqrt(share_kg*rate);
        // Once the shoulder reaches the gland, the load path changes to
        // the bumper and bearing. Fit its characteristic deflection to the
        // tyre sag at reference load. No velocity or energy is discarded.
        buffer_rate=rate*travel/tyre;
        buffer_damper=1.28*std::sqrt(share_kg*buffer_rate);
    }
    double bottom()const{return travel;}
    StrutResponse evaluate(double compression_m,double closing_mps)const{
        StrutResponse result;
        if(compression_m<=0. || travel<=0.)return result;
        const double x=std::min(compression_m,travel);
        const double extra=compression_m-x;
        result.tyre_m=tyre_fraction*x;
        result.piston_m=x-result.tyre_m;
        result.buffer_m=extra;
        // The height measurements span the entire simulated fuel range.
        // Extrapolate only beyond full static load, where a common linear
        // compliance would miss the rapidly rising end of the gas spring.
        // Integrate the force law exactly for recoverable work.
        const double gap=travel-full_static;
        const double u=std::max(0.,x-full_static);
        const double spring=rate*(x+u*u/gap);
        const double elastic=spring+buffer_rate*extra;
        result.elastic_j=rate*(.5*x*x+u*u*u/(3.*gap))+(spring+.5*buffer_rate*extra)*extra;
        // Linear low-speed seal loss, metered oil flow on compression
        // and a short progressive engagement of the end buffer. The
        // quadratic term is scaled by kinetic energy per usable stroke.
        const double v=closing_mps;
        const double engagement=std::min(1.,extra/(travel*tyre_fraction));
        const double cushion=buffer_damper*engagement*v;
        const double flow=.5*moving_mass*v*std::max(0.,v)/travel;
        const double force=elastic+damper*v+flow+cushion;
        // A runway cannot pull the wheel downward. Work that cannot be
        // returned to the aircraft on rebound is lost to the damper.
        result.load_n=std::max(0.,force);
        result.dissipation_w=(result.load_n-elastic)*v;
        result.buffer_n=std::min(result.load_n,std::max(0.,buffer_rate*extra+cushion));
        return result;
    }
};
} // namespace aircombat
