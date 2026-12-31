// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {

// Drops of one rain rate in mm/h. Sizes follow Marshall and Palmer (1948),
// N(D)=N0 exp(-slope D). Still-air fall speeds follow Atlas et al. (1973),
// 9.65-10.3 exp(-600 D) m/s at sea level, and rise in thin air. The water
// content is set from the rate, so that content times speed returns it.
struct RainSpectrum {
    double slope=0.;      // 1/m
    double water=0.;      // kg/m3
    double number=0.;     // drops per m3
    double fall=0.;       // m/s, weighted by mass
    double median=0.;     // m, half of the water is in larger drops
    double extinction=0.; // 1/m, visible light
};
inline double drop_speed(double diameter_m,double density=1.225){
    return std::max(0.,9.65-10.3*std::exp(-600.*diameter_m))*std::pow(1.225/std::max(.05,density),.4);
}
// Visibility of 11.6 R^-0.63 km (Atlas 1953) at a 2 % contrast threshold.
inline double rain_extinction(double rate){return rate>0.?3.37e-4*std::pow(rate,.63):0.;}
inline RainSpectrum rain_spectrum(double rate,double density=1.225){
    RainSpectrum out;
    if(!(rate>0.))return out;
    out.slope=4100.*std::pow(rate,-.21);
    const double fourth=std::pow(out.slope/(out.slope+600.),4);
    out.fall=std::max(.3,9.65-10.3*fourth)*std::pow(1.225/std::max(.05,density),.4);
    out.water=rate/3600./out.fall;
    out.number=out.water*std::pow(out.slope,3)/(1000.*std::numbers::pi);
    out.median=3.67/out.slope;
    out.extinction=rain_extinction(rate);
    return out;
}
// Rate left after falling some way below the cloud base, where the air is
// saturated, towards drier air at the surface. "deficit" is 1-RH at sea
// level and falls linearly to zero at the base. Ventilated evaporation of
// the spectrum above grows as rate^0.595, so light drizzle is lost first.
inline double evaporated(double rate,double fallen_m,double base_m,double deficit){
    if(rate<=0. || fallen_m<=0.)return std::max(0.,rate);
    const double path=deficit*fallen_m*fallen_m/(2.*std::max(fallen_m,base_m));
    const double left=std::pow(rate,.405)-.405*.0029*path;
    return left>0.?std::pow(left,1./.405):0.;
}
// Rain in one cloud column. It takes a deep cloud that covers its column.
// Between the clouds and in the dry air there is none.
inline double column_rain(double base,double top,double cover,double activity,double height,double deficit){
    const auto ramp=[](double a,double b,double x){
        const double t=std::clamp((x-a)/(b-a),0.,1.);
        return t*t*(3.-2.*t);
    };
    const double depth=std::max(80.,top-base);
    const double source=cover*ramp(.2,.55,cover)*ramp(600.,2100.,depth)*(1.7+39.*activity*activity);
    const double aloft=source*(1.-ramp(.06,.72,(height-base)/depth));
    const double rate=evaporated(aloft,base-height,base,deficit);
    return rate<.03?0.:rate;
}
} // namespace aircombat
