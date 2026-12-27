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
    Vec velocity()const{return {east,up,-north};}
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
};
struct WeatherGrid {
    static constexpr int edge=256;
    static constexpr double metres=2500.,period=edge*metres;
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
WeatherSample wind_at(const Mission&,Geo,double seconds);
WeatherSample wind_across(const Mission&,Geo,double seconds,const Frame&,double span,double length);
Transmission transmission(const Mission&,Geo source,Geo dest,double seconds);
double visibility(const Mission&,Geo source,Geo dest,double seconds=0.);
} // namespace aircombat
