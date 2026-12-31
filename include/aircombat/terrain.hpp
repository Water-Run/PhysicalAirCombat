// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace aircombat {

// The atlas is immutable. elevation() and surface() share a four-page LRU
// and belong to the one thread that owns this object. region() decodes into
// its own buffer, so a loader thread may call it while the owner samples.
class Terrain {
public:
    explicit Terrain(const std::string& path);
    explicit Terrain(std::vector<std::uint8_t> atlas);
    bool contains(double lat_deg, double lon_deg) const noexcept;
    // The first western degree is padded for terrain filtering.
    double chart_west() const noexcept { return west_==113 ? 113.75 : double(west_); }
    int west() const noexcept { return west_; }
    int columns() const noexcept { return nx_; }
    double elevation(double lat_deg, double lon_deg);
    double surface(double lat_deg, double lon_deg);
    bool river(double lat_deg,double lon_deg) const;
    double overview(double lat_deg, double lon_deg) const;
    // Copy an exact grid for a renderer-owned region. Rows run south to
    // north and adjacent pages share the identical boundary sample.
    std::vector<float> region(int left,int bottom,int width,int height) const;
    std::vector<float> coarse(bool include_margin=false) const;
    double north_limit() const noexcept { return 29.+margin_rows_/900.; }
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
    int west_=115, nx_=10;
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
