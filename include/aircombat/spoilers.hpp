// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <aircombat/high_lift.hpp>
#include <array>
#include <span>
#include <string_view>

namespace aircombat {
// Panels on the upper surface of the wing, data/spoilers.json. Roll control,
// speed brake and lift dumping share them. Angles in radians, zero when flush.
struct SpoilerPanel {
    enum Feed {left,right,either,electric};
    double inner=0.,outer=0.;            // span stations, metres
    double front=0.,rear=0.;             // shares of the local chord
    double roll=0.,brake=0.,ground=0.;   // full angle for each use
    int feed=either;
    bool direct=true;                    // still rolls in the direct law of an airliner
    double most()const{return std::max({roll,brake,ground});}
};
struct SpoilerSet {
    static constexpr int most=8;
    int count=0;
    std::array<SpoilerPanel,most> panel{};
    bool roll_first=false;       // the brake gives way to keep the roll command
    bool ailerons=true;
    double onset=0.,full=1.;     // shares of the stick travel
    double rate=1.84;
    double fade_from=0.,fade_to=0.; // shares of the wing sweep, zero without it
    double tail_roll=0.;         // each side of a differential tail
    bool brakes()const{for(int i=0;i<count;++i)if(panel[i].brake>0.)return true;return false;}
    // Angle that panel i of one wing is asked for. drop is the share of the
    // stick that lowers this wing, negative on the rising one.
    double demand(int i,double drop,double lever,bool ground,double sweep,bool direct=false)const;
};
struct SpoilerFit {std::string_view id;SpoilerSet data;};
// An empty set for a type without panels.
const SpoilerSet& spoilers(std::string_view id);
constexpr double elevator_stop=.406; // radians
// Angle by which full stick turns each side of the tail for roll.
double tail_differential(const Airframe&);

// What a raised panel does to the section behind and ahead of it.
struct SpoilerWake {
    // Lift coefficient lost by the wing, and share of the lift of a flap in
    // its wake that is lost with it. height is the share of the chord that the
    // edge stands above the skin.
    static double lift(double height,double angle);
    static double flap(double height);
    // Pressure difference across the panel for the dynamic pressure normal to
    // its hinge. It acts half way along the panel, which makes the moment about
    // the hinge that of a spring: spring * sin(angle), as measured on the 747.
    static double pressure(double angle);
    static constexpr double spring=.92;
    // The flow beside a panel is slowed too, over this many chords of the wing
    // past each free end.
    static constexpr double spill=.05;
    static constexpr double couple=.08; // moment of the lost lift, chords aft of the quarter point
};

// The same panels with their areas, drives and the strips they cover.
class SpoilerBank {
public:
    struct Panel {
        double area=0.,chord=0.,span=0.;
        double normal2=1.;          // dynamic pressure normal to the hinge line
        double inertia=0.,torque=0.;
        bool outboard=false;        // mounted beyond the seam of the wing
        std::array<double,lift_strips> cover{},part{}; // share of the strip, share of the panel
        std::array<std::array<double,lift_strips>,2> spill{}; // share of the strip past the inner and the outer end
        std::array<bool,2> joined{}; // another panel begins within that reach
    };
    explicit SpoilerBank(const Airframe&);
    const SpoilerSet& data()const{return set_;}
    int count()const{return set_.count;}
    const Panel& panel(int i)const{return panel_[i];}
    // Share of a strip that carries a panel used for roll.
    double roll_cover(int strip)const{return roll_cover_[strip];}
    // Losses of each strip for the angles of one wing.
    std::array<SpoilerLoss,lift_strips> losses(std::span<const double> angles)const;
    // Hydraulic oil moved by one panel, litres per radian.
    double litres_per_rad(int i)const{return panel_[i].torque/20700.;}
private:
    const SpoilerSet& set_;
    std::array<Panel,SpoilerSet::most> panel_{};
    std::array<double,lift_strips> roll_cover_{};
};
} // namespace aircombat
