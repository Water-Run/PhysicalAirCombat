// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <aircombat/terrain.hpp>
#include <array>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace aircombat {
struct Mission;

// Standing properties of the water at one place, from tools/water_body.py.
// The renderer reads the same table, so what is seen is what is felt.
struct WaterBody {
    double depth_m=0.;
    double east_mps=0.,north_mps=0.;  // current
    double room_m=0.;                 // open water to the nearest bank
    double fresh=0.,silt=0.;          // 1 is river water, 0 the open sea
};
// Safe on every thread. Each degree is unpacked on first use.
class Waters {
public:
    static std::shared_ptr<const Waters> open(const std::string& path);
    WaterBody at(double lat,double lon)const;
    // One degree, six bytes per cell, rows from the north.
    const std::vector<std::uint8_t>& page(int column,int row)const;
    int west()const noexcept{return west_;}
    int north()const noexcept{return north_;}
    int columns()const noexcept{return nx_;}
    int rows()const noexcept{return ny_;}
    int edge()const noexcept{return n_;}
    static constexpr int planes=6;
private:
    struct Page {std::once_flag once;std::vector<std::uint8_t> cells;};
    std::vector<std::uint8_t> file_;
    std::unique_ptr<Page[]> pages_;
    int west_=0,north_=0,nx_=0,ny_=0,n_=0;
};

// Waves of one flight. A fixed set of wave trains covers the chart. How high
// each one stands at a place follows from the wind, the distance it has blown
// over water, the swell that gets there and the depth. Linear waves on deep
// water: no refraction, no change of the sea while the flight lasts.
struct Waves {
    static constexpr int trains=32,winds=24,grades=24;
    static constexpr double shortest=.8,longest=16.; // peak periods of the grades, s
    // Two waves that cross at a small angle, written as their product. The
    // first half is the wave, the second the slow pattern of its groups. Real
    // crests are short in the same way.
    struct Train {
        double east,south,omega,phase;               // rad/m, rad/s, rad
        double group_east,group_south,group_omega,group_phase;
    };
    std::array<Train,trains> train{};
    // Amplitude of each train for a significant height of one metre. The
    // first 24 depend on the peak period of the local wind sea.
    std::array<std::array<float,trains>,grades> share{};
    // Per cell: height and peak period of the wind sea, height of the swell,
    // wind speed. Rows from the south, over the terrain atlas.
    static constexpr int cells=75;
    int wide=0,high=0;
    double west=0.,south=0.,swell_period=9.;
    std::vector<float> state;
    struct Sea {double wind_height=0.,period=1.,swell=0.,wind=0.;};
    // Significant heights after the size and depth of the water are known.
    Sea at(double lat,double lon,const WaterBody&)const;
    // Position used for the phase. A plain linear map, like the weather.
    static double east_m(double lon){return (lon-119.)*100120.;}
    static double south_m(double lat){return (26.-lat)*110790.;}
};
const Waves& sea_waves(const Mission&,const Terrain&);

struct WaterSurface {
    bool water=false;
    double level=0.;        // still water, metres above the sea
    double height=0.;       // wave above that level
    double significant=0.;  // significant wave height
    double elevation()const{return level+height;}
    Vec normal{0.,1.,0.};
    Vec velocity{};         // of the water at the surface: current and orbits
    WaterBody body{};
};
// Dry places return water=false and the level of the ground.
WaterSurface water_surface(const Mission&,Terrain&,Geo,double seconds);
// The same for a place already known to be water. Rays and wetted panels ask
// for many points of one body: look the body and the sea up once.
void raise_waves(WaterSurface&,const Waves&,const Waves::Sea&,Geo,double seconds);
} // namespace aircombat
