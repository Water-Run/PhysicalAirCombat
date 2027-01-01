// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/motion.hpp>
#include <aircombat/airfields.hpp>
#include <memory>
#include <string>
#include <string_view>

namespace aircombat {
enum class SolidKind:int { footprint=100,infill,deck,pier,hangar,light,tower,rail,sign,track,rail_pier,rail_post,platform };
// Distance signs beside a runway: 1 for the right side, then metres from the
// threshold. Their centres stand sign_offset_m out from the edge.
struct DistanceSigns {std::string_view airport,number;int side;double at[5];};
const DistanceSigns* distance_signs(const Runway&);
inline constexpr double sign_offset_m=23.545;
// World-space convex hulls relative to the querying aircraft's tangent
// origin. The broad phase is independent of visibility and visual LOD.
class Scenery {
public:
    // An empty city folder selects the one beside the flight models.
    Scenery(const std::string& model_root,int runway,const std::string& city={});
    ~Scenery();
    Scenery(Scenery&&)noexcept;
    Scenery& operator=(Scenery&&)noexcept;
    // The distance signs of the chosen runway give way to what hits them. Who
    // works that out with Fittings asks for everything else.
    void nearby(Geo center,double range,std::vector<SkinCell>& out,bool signs=true);
    // Contact points and normals relative to the moving item's initial position.
    FlightSurface sweep(Geo start,Vec displacement,double radius,bool signs=true);
    void fell(Geo foot); // the sign there has left its place
    static std::vector<SkinCell> airport(const Runway&);
    static std::vector<SkinCell> bridge(const std::array<Vec,8>& rows,double rail);
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};
} // namespace aircombat
