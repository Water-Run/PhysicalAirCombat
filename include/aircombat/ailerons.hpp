// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <aircombat/high_lift.hpp>
#include <array>
#include <string_view>

namespace aircombat {
// Roll surfaces on the trailing edge of each wing, data/ailerons.json, from the
// root outwards. Types that are not in the table have the one surface of their
// outline. Angles in radians, trailing edge down positive in the wing state.
struct AileronSegment {
    double inner=0.,outer=0.;       // span stations, metres
    double hinge=.72;               // share of the local chord
    double up=0.,down=0.;           // full travel each way
    double rate_up=1.84,rate_down=1.84;
    // Calibrated airspeed above which the surface is no longer sent up or down,
    // zero without a speed. It returns below the lower pair.
    double lock_up=0.,lock_down=0.,free_up=0.,free_down=0.;
    bool flaps_free=false;          // lowered flaps keep it in use
    double lock_s=1.;               // time the lock takes from end to end
    bool locks()const{return lock_up>0. || flaps_free;}
};
struct AileronSet {
    static constexpr int most=3;
    int count=0;
    std::array<AileronSegment,most> segment{};
    // Travel against the stick, both as shares, straight between the points.
    std::array<std::array<double,2>,3> gearing{};
    int points=0;
    double gear_stop=1.;            // share of the travel with the gear up
    double hold=0.;                 // dynamic pressure, Pa, that the drives hold at full travel
};
struct AileronFit {std::string_view id;AileronSet data;};
// The table entry, or null.
const AileronSet* ailerons(std::string_view id);

class AileronBank {
public:
    struct Segment {
        double effect=0.;                       // equivalent incidence per unit of deflection
        double volume=0.,torque=0.;             // of the undamaged surface
        bool outboard=true;                     // mounted beyond the seam of the wing
        std::array<double,lift_strips> cover{}; // share of each strip
    };
    explicit AileronBank(const Airframe&);
    const AileronSet& data()const{return set_;}
    int count()const{return set_.count;}
    int last()const{return set_.count-1;}
    const Segment& segment(int i)const{return segment_[i];}
    // The segment at a span station, -1 without one.
    int at(double span)const;
    // Share of the travel for a share of the stick, both signed.
    double travel(double stick)const;
private:
    AileronSet set_{};
    std::array<Segment,AileronSet::most> segment_{};
};
} // namespace aircombat
