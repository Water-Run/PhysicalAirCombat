// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace aircombat {

// Published limits of the map in degrees. The stored terrain may be wider,
// so that filters and distant relief have data beyond the edge.
struct Chart {
    double west=113.75,south=21.,east=125.,north=29.;
    bool contains(double lat,double lon) const noexcept {
        return lat>=south && lat<north && lon>=west && lon<east;
    }
    // The single definition of the map is data/strait.json.
    static Chart read(const std::string& definition);
};

// What lies under a contact. The order matches tools/ground_kind.py.
// Paved is added at run time from the airfield table.
enum class Soil : std::uint8_t { field, forest, bare, marsh, built, paved };

// Representative values for the upper two metres, taken from the middle of
// the NEHRP site classes (E below 180 m/s, D to 360, C to 760). They are not
// a survey of the place. "loose" is the share of the surface that a blow can
// throw up.
struct Subsoil {
    double shear_mps=170.,density=1700.,loose=1.;
    double stiffness_pa() const { return density*shear_mps*shear_mps; }
    static Subsoil of(Soil soil);
};

class Waters;
struct WaterBody;

// The atlas is immutable. Point samples protect the four-page LRU through
// interpolation. Region loaders decode into private buffers without it.
class Terrain {
public:
    explicit Terrain(const std::string& path);
    explicit Terrain(std::vector<std::uint8_t> atlas);
    bool contains(double lat_deg, double lon_deg) const noexcept;
    const Chart& chart() const noexcept { return chart_; }
    int west() const noexcept { return west_; }
    int south() const noexcept { return south_; }
    int columns() const noexcept { return nx_; }
    int rows() const noexcept { return ny_; }
    double elevation(double lat_deg, double lon_deg);
    double surface(double lat_deg, double lon_deg);
    // Height of a node of the 900 per degree grid, as region() gives it,
    // without the finer islets of the shoreline edition.
    double node(int east,int north);
    bool river(double lat_deg,double lon_deg) const;
    // Width of a round pond with the area of the connected inland water at a
    // place. Infinite where it is dry, the water is wider than pond_limit_m or
    // it meets the sea: that is a flat or the mouth of a river.
    static constexpr double pond_limit_m=3000.;
    double pond(double lat_deg,double lon_deg);
    // Whether a whole body of inland water, PondRow::body, meets the sea.
    bool joined(std::uint32_t body);
    // Every stretch of small inland water in a window, in rows of the mask.
    // Rows of one body of water share its number.
    struct PondRow {double lat,west,east,step,width;std::uint32_t body,row;};
    std::vector<PondRow> pond_rows(double west,double south,double east,double north) const;
    // Whether a row of inland water touches ground below sea level, by the
    // heights of the nodes, height(east,north).
    template<class Height> static bool meets_sea(const PondRow& p,Height&& height){
        const int count=int(std::lround((p.east-p.west)/p.step));
        for(int j=-1;j<=1;++j){
            const double y=(p.lat+j*p.step)*900.;
            const int iy=int(std::floor(y));const double v=y-iy;
            for(int i=-1;i<=count;++i){
                const double x=(p.west+(i+.5)*p.step)*900.;
                const int ix=int(std::floor(x));const double u=x-ix;
                const double a=height(ix,iy),b=height(ix+1,iy),c=height(ix,iy+1),d=height(ix+1,iy+1);
                if(std::min({a,b,c,d})<=0. && (1.-v)*((1.-u)*a+u*b)+v*((1.-u)*c+u*d)<=0.)return true;
            }
        }
        return false;
    }
    // Depth, current and make-up of the water at a wet place. Safe on every
    // thread. See water.hpp, which adds the waves.
    WaterBody water(double lat_deg,double lon_deg) const;
    const std::shared_ptr<const Waters>& waters() const noexcept { return waters_; }
    double overview(double lat_deg, double lon_deg) const;
    // Safe on every thread. An atlas without ground data is open field.
    Soil soil(double lat_deg,double lon_deg) const;
    // Copy an exact grid for a renderer-owned region. Rows run south to
    // north and adjacent pages share the identical boundary sample.
    std::vector<float> region(int left,int bottom,int width,int height) const;
    std::vector<float> coarse(bool include_margin=false) const;
    double north_limit() const noexcept { return south_+ny_+margin_rows_/900.; }
    unsigned resident() const noexcept;
    // Scenery of the same map, next to the elevation file. Empty for an
    // atlas that was read from memory.
    const std::string& city() const noexcept { return city_; }
private:
    std::string city_;
    struct Page {
        int key = -1;
        std::uint64_t access = 0;
        std::vector<std::int16_t> height;
    };
    int west_=115, south_=21, nx_=10, ny_=8;
    Chart chart_;
    std::vector<std::uint8_t> atlas_, margin_;
    int margin_rows_=0;
    std::array<Page,4> pages_;
    mutable std::mutex page_mutex_;
    std::vector<std::int16_t> coarse_;
    // WT01 keeps legacy bit rows. WT02/03 index the sorted wet intervals
    // per latitude so contact cost is independent of the current GPU page.
    std::vector<std::uint8_t> inland_;
    std::vector<std::uint32_t> water_rows_;
    std::vector<std::uint32_t> water_edges_;
    // Width of the water that each interval belongs to, made when first asked.
    struct Ponds;
    std::shared_ptr<Ponds> ponds_;
    const std::vector<float>& pond_widths() const;
    PondRow pond_row(std::uint32_t) const;
    struct Shoreline;
    std::shared_ptr<const Shoreline> shoreline_;
    std::shared_ptr<const Waters> waters_;
    // GK01: kinds of ground, run-length coded per row from the south.
    std::vector<std::uint8_t> soils_;
    unsigned inland_w_ = 0;
    unsigned inland_h_ = 0;
    double inland_west_ = 0.;
    double inland_north_ = 0.;
    double inland_step_ = 0.;
    std::uint64_t tick_ = 0;
    const Page& load(int tile);
    void decode(int tile,std::vector<std::int16_t>& height) const;
};

struct Geo {
    double lat, lon, alt;
};

struct Local {
    double east, north, up;
    double distance() const;
    double horizontal() const;
    double bearing_deg() const;
};

Local relative(const Geo& origin, const Geo& target);
Geo offset(const Geo& origin, Local delta);
double wrap_deg(double angle);
double signed_deg(double angle);

} // namespace aircombat
