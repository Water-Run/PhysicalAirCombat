// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cstdint>
#include <memory>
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

// The atlas is immutable. elevation() and surface() share a four-page LRU
// and belong to the one thread that owns this object. region() decodes into
// its own buffer, so a loader thread may call it while the owner samples.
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
    std::vector<std::int16_t> coarse_;
    // WT01 keeps legacy bit rows. WT02/03 index the sorted wet intervals
    // per latitude so contact cost is independent of the current GPU page.
    std::vector<std::uint8_t> inland_;
    std::vector<std::uint32_t> water_rows_;
    std::vector<std::uint32_t> water_edges_;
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
