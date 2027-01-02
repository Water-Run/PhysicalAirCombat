// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/math.hpp>
#include <aircombat/terrain.hpp>
#include <algorithm>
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
    double room_m=0.;                 // widest distance to a bank within 2 km
    double fresh=0.,silt=0.;          // 1 is river water, 0 the open sea
    double bank=.022;                 // slope of the floor at the nearest coast
};
// Safe on every thread. Each degree is unpacked on first use.
class Waters {
public:
    static std::shared_ptr<const Waters> open(const std::string& path);
    WaterBody at(double lat,double lon)const;
    // One degree, seven bytes per cell, rows from the north.
    const std::vector<std::uint8_t>& page(int column,int row)const;
    int west()const noexcept{return west_;}
    int north()const noexcept{return north_;}
    int columns()const noexcept{return nx_;}
    int rows()const noexcept{return ny_;}
    int edge()const noexcept{return n_;}
    static constexpr int planes=7;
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

// Signed distance to the coast at the nodes of the terrain grid, positive at
// sea, exact within four cells. Heights run in rows of 900 cells per degree;
// south is the latitude of the first row and the rows go north. One byte per
// node: metres = 2 b - 60.
std::vector<std::uint8_t> shore_distance(const float* heights,int columns,int rows,double south);
// Room that the waves have where the table of 200 m cells is too coarse: it
// takes a reservoir in the hills of an island, or a pond behind the beach, for
// a part of the sea next to it. The room is the size of a round pond with the
// area of the connected water. Inland water is joined in the mask of 20 m
// cells, water below sea level in the nodes of the terrain, where 255 stands
// for more than enclosed_nodes of them or for the edge of the page. One byte
// per node, on the scale of that table. Dry nodes have that of the water next
// to them.
inline constexpr int enclosed_nodes=400;
std::vector<std::uint8_t> shore_room(Terrain&,const float* heights,int columns,int rows,double west,double south);
// The sea floor rises to the coast at the slope of the body there: a mud flat,
// a beach, a rocky foot or a sea wall. Within 300 m of the coast this caps the
// depth of the 200 m table. Without a slope it is a sandy beach.
inline constexpr double beach_slope=.022;
inline double beach_depth(double off,double slope=beach_slope){
    return std::max(.05,slope*off)+.5*std::max(0.,off-300.);
}
// Salt water that the terrain grid takes for land is a flat.
inline constexpr double flat_depth=.35;
// Water that land cuts off from the sea has no tide and no salt current, but
// its cell of 200 m may be one of the sea. Depth as for the idle water of
// tools/water_body.py, which is dug or dammed. Rain keeps it fresh: an
// approximation, a salt pan is not.
inline constexpr double pond_depth=1.5,pond_silt=.02;

// Slopes of 160 short waves on a square that repeats, 10 to 28 lengths across,
// spread around the first axis. Two bytes per texel, 255 stands for +3
// deviations. For the ripples of the renderer, which no hull can feel.
std::vector<std::uint8_t> ripple_tile(int edge);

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
// Dry places return water=false and the level of the ground. The body in the
// result has the depth of the beach; pass that one on to Waves::at.
// Waves shorter than two to four times the grain are left out.
WaterSurface water_surface(const Mission&,Terrain&,Geo,double seconds,double grain=0.);
// The same for a place already known to be water. Rays and wetted panels ask
// for many points of one body: look the body and the sea up once.
void raise_waves(WaterSurface&,const Waves&,const Waves::Sea&,Geo,double seconds,double grain=0.);

// The sea around one body, for its many wetted points. A lattice at rest on the
// chart holds the waves at two moments 1/30 s apart, straight lines between. So
// the surface has no jumps, and it is the same at every step rate. The nodes lie
// a sixteenth of the body apart. It bridges the waves that fall between them.
class SeaPatch {
public:
    struct Place {double height=0.;Vec normal{0.,1.,0.},velocity{};};
    void cover(const Mission&,Terrain&,Geo centre,double reach,double seconds);
    void leave(){rough_=false;}
    bool rough()const noexcept{return rough_;}
    // Height above still water at an offset in metres east, up and south.
    Place at(Geo from,Vec offset)const;
private:
    struct Node {double height=0.,east=0.,south=0.;Vec velocity{};};
    std::array<std::vector<Node>,2> moment_;
    long beat_=-1;
    int i0_=0,j0_=0,n_=0;
    double grain_=1.,blend_=0.,east_=1.,south_=1.;
    bool rough_=false;
};
} // namespace aircombat
