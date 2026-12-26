// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/terrain.hpp>
#include <cmath>
#include <numbers>
#include <string_view>
#include <span>

namespace aircombat {
struct Runway {
    std::string_view airport, number;
    Geo threshold;
    double heading_deg, length_m, width_m;
    Geo point(double forward, double right=0, double height=0) const {
        const double course=heading_deg*std::numbers::pi/180.;
        return offset(threshold, {forward*std::sin(course)+right*std::cos(course),
                                  forward*std::cos(course)-right*std::sin(course),height});
    }
    Local position(Geo geo) const {
        const auto d=relative(threshold,geo);
        const double course=heading_deg*std::numbers::pi/180.;
        return {d.east*std::cos(course)-d.north*std::sin(course),
                d.east*std::sin(course)+d.north*std::cos(course),d.up};
    }
};

std::span<const Runway> runways();
} // namespace aircombat
