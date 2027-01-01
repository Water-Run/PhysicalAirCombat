// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <cstdint>
#include <vector>

namespace aircombat {
struct Mission;
// Preserve the original four identifiers for tapes and saved sorties.
enum class Weather { clear, scattered, overcast, squall, thunder, cyclone };
// Wind velocity gradients in body axes, metres per second per metre.
// Each column comes from the same spatial field as the centre wind.
struct AirGradient {
    Vec lateral{},vertical{},longitudinal{};
    Vec at(Vec arm)const{
        return lateral*arm.x+vertical*arm.y+longitudinal*arm.z;
    }
};
struct WeatherSample {
    double north=0.,east=0.,up=0.,shear=0.;
    double base=0.,top=0.,cover=0.,condensate=0.,rain=0.,convection=0.;
    double pressure_hpa=1013.25,cooling=0.;
    AirGradient gradient{};
    // Lift-weighted mean over the span, set by wind_across. This moves the
    // whole aircraft. velocity() is the air at the centre alone.
    Vec carried{};
    Vec velocity()const{return {east,up,-north};}
};
// State of the air at one point. Bodies outside the airframe, seats,
// debris and sensors read this instead of fitting their own profile.
struct Air {
    double pressure_pa=101325.,temperature_c=15.,density=1.225,sound_mps=340.29,humidity=.5;
    Vec wind{};
    WeatherSample weather{};
};
struct Transmission {
    double visible=1.,infrared=1.,radio=1.;
};
struct StormCell {
    double east,south,charge;
    unsigned phase;
};
struct Discharge {
    int tick;
    double fraction;
    unsigned id;
    std::vector<Geo> channel;
    double excitation=0.; // same convective drive as the lightning event
};
struct WeatherGrid {
    static constexpr int edge=512;
    // Wider than the chart, so no cloud appears twice on it.
    static constexpr double metres=3000.,period=edge*metres;
    // Four channels: base in 20 m units, top in 60 m units, opacity,
    // convective potential. Each value is at the centre of a texel.
    std::vector<std::uint8_t> pixels;
    double eye_east=0.,eye_south=0.;
    std::vector<StormCell> cells;
};
const WeatherGrid& climate_grid(Weather,unsigned seed,int runway);
double prevailing_speed(Weather);
double moisture(const Mission&,const WeatherSample&,double height_m);
double condensate(double degrees_c,double pressure_pa,double relative_humidity,double pressure_drop_pa);
double ice_saturation(double degrees_c,double relative_humidity);
// Hydrostatic column through a sea-level pressure and one observed
// temperature. Same layers and constants as the flight model's column.
Air air_column(double altitude_m,double msl_hpa,double observed_c,double observed_at_m);
Vec prevailing_wind(const Mission&);
Air air_at(const Mission&,Geo,double seconds,double surface_m);
WeatherSample wind_at(const Mission&,Geo,double seconds);
WeatherSample wind_across(const Mission&,Geo,double seconds,const Frame&,double span,double length);
Transmission transmission(const Mission&,Geo source,Geo dest,double seconds);
double visibility(const Mission&,Geo source,Geo dest,double seconds=0.);
} // namespace aircombat
