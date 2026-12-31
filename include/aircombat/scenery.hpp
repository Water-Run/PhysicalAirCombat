// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/motion.hpp>
#include <aircombat/airfields.hpp>
#include <memory>
#include <string>

namespace aircombat {
enum class SolidKind:int { footprint=100,infill,deck,pier,hangar,light,tower,rail,sign,track,rail_pier,rail_post,platform };
// World-space convex hulls relative to the querying aircraft's tangent
// origin. The broad phase is independent of visibility and visual LOD.
class Scenery {
public:
    // An empty city folder selects the one beside the flight models.
    Scenery(const std::string& model_root,int runway,const std::string& city={});
    ~Scenery();
    Scenery(Scenery&&)noexcept;
    Scenery& operator=(Scenery&&)noexcept;
    void nearby(Geo center,double range,std::vector<SkinCell>& out);
    // Contact points and normals relative to the moving item's initial position.
    FlightSurface sweep(Geo start,Vec displacement,double radius);
    static std::vector<SkinCell> airport(const Runway&);
    static std::vector<SkinCell> bridge(const std::array<Vec,8>& rows,double rail);
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
} // namespace aircombat
