// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <array>

namespace aircombat {
// A wind direction indicator of size 2 in FAA AC 150/5345-27B, 1982: twelve
// feet long and 36 inches across the throat. ICAO Annex 14, 5.1.1.3 asks for
// at least 3.6 and 0.9 m. By 3.3 of the circular a frame holds the cloth in a
// rigid position for three eighths of its length.
struct WindCone {
    static constexpr int links=16,framed=6;
    static constexpr double length=3.66,mouth=.457,tail=.23;
    static constexpr double cloth=.15; // kg/m2, coated nylon
    // Below the horizontal, radians. Zero over the frame.
    std::array<double,links> droop{};
    // Share of the round section that the air inside holds open.
    std::array<double,links> filled{};
    // On the swivel: downwind and upward, newtons.
    double drag=0.,lift=0.;
    // Largest moment left over at a joint, newton metres.
    double residual=0.;
    static constexpr double radius(double share){return mouth+(tail-mouth)*share;}
};
// The cloth at rest in a steady horizontal wind. Much shorter than any eddy
// of the wind field, it follows the gusts without a state of its own.
WindCone wind_cone(double speed_mps,double density);
} // namespace aircombat
