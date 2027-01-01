// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/structure.hpp>
#include <span>

namespace aircombat {
// A sampled envelope in reference coordinates. The same station list
// shapes the rendered loft, the structural bounds and the contact patches.
struct ShellProfile {
    struct Section {
        double station,half,low,high,shift=0.,power=1.;
        double incline=0.; // local thickness normal measured from horizontal
    };
    enum Axis {Body,Horizontal,Upright};
    std::span<const Section> rows;
    Axis axis=Body;
    Vec origin{};
    double side=1.;
    Vec tail_pin{};
    double tail_slope=0.;
    Vec rudder{}; // chord fraction, lower and upper bearing stations
    // Fixed appendage carried by the same material grid and mass as
    // the tail barrel. Do not expand its inertia box to fill empty space.
    std::span<const Section> ventral{};
    // Zero is the existing all-moving tail. A swept hinge splits the
    // elevator from a fixed stabilizer carried by the same structure.
    double elevator_sweep{};
    std::span<const Section> dorsal_duct{};
    std::span<const Section> sponson{};
    // All-moving surfaces may have a swept spindle without a fixed carrier.
    double tail_sweep{};
    // A split rudder leaves the horizontal stabilizer free to pass through.
    std::array<double,2> rudder_gap{};
    Vec trim_pivot{}; // incidence bearing on the airframe, separate from tail_pin
    explicit operator bool()const{return !rows.empty();}
    static ShellProfile lookup(const Airframe& spec,int id);
    // Body of a type whose barrels have no measured outline: a round
    // section with the slenderness of the class, on its own nose station.
    static std::span<const Section> round_body(const Airframe& spec,int id);
    void bounds(Vec& center,Vec& half)const;
    // Chord fraction of the fixed fin at a station. The rudder behind it
    // reacts through its bearings and is no part of the bending box.
    double hinge(double station)const{
        return axis==Upright && rudder.x>0. && station>rudder.y && station<rudder.z?rudder.x:1.;
    }
    Vec point(const Section& row,double u,double v)const;
};
} // namespace aircombat
