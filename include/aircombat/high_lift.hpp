// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <array>
#include <optional>
#include <string_view>

namespace aircombat {
inline constexpr int lift_strips=10;
// Projected area and quarter-chord centre of one horizontal panel.
struct Horizontal {
    double area{},aspect{};
    Vec center{};
    double inner{},outer{}; // span stations of its root and tip
    double slope()const;
};
// Box of the horizontal panel on one side, used where no outline exists.
struct TailBox {Vec center{},half{};};
std::optional<TailBox> tail_box(const Airframe&,int side);
Horizontal horizontal(const Airframe&,int side,const TailBox& box);
// Spanwise cut of the strip solution, metres from the plane of symmetry.
double strip_edge(const Planform&,int index);

// Installed flaps and leading edge devices, data/high-lift.json.
struct HighLiftData {
    struct Flap {
        int slots=-1;           // -1 without flaps, 0 plain or split
        bool split=false;       // the upper skin stays in place
        double angle=0.;        // full deflection, chord weighted over the segments
        double aft=0.;          // rearward travel at full deflection, share of chord
        double chord=0.;        // share of the wing chord
        double inner=0.,outer=0.,gap_inner=0.,gap_outer=0.; // metres of span
        double hold_mps=0.,retract_mps=0.; // automatic retraction, zero without it
    } flap{};
    enum class Nose {none,slat,krueger,droop};
    struct Edge {
        Nose kind=Nose::none;
        double angle=0.,chord=0.;
        bool automatic=false;   // already part of the clean polar when it matters
        double inner=0.,outer=0.;
    } nose{};
    // Whole horizontal tail, where no outline of it exists.
    struct Tail {double area=0.,span=0.;} tail{};
};
struct HighLiftFit {std::string_view id;HighLiftData data;};
const HighLiftData& high_lift(std::string_view id);
// Share of the flap that the aircraft's own speed switch allows.
double permitted_flaps(const Airframe&,double cas_mps);

// Thin aerofoil with a hinge at the given share of chord from the trailing
// edge. Glauert (1927). All angles in radians.
struct HingedPlate {
    double arc=0.,sine=0.;      // pi minus the hinge station, and its sine
    double turn=0.;             // equivalent incidence per unit deflection
    double couple=0.;           // moment about the quarter chord per unit deflection
    // Normal force on the flap per flap chord and its moment about the hinge per
    // flap chord squared, for unit incidence and unit deflection.
    double normal_alpha=0.,normal_turn=0.,hinge_alpha=0.,hinge_turn=0.;
    HingedPlate()=default;
    explicit HingedPlate(double chord);
};

// Deflection that still turns the flow, and the attached share of it. Flow
// stays attached up to an angle that grows with the number of slots. Past it
// the lift grows at a quarter of the rate. blown is the share of the
// separated angle that wall blowing reattaches.
struct Turning {double angle=0.,attached=1.;};
Turning flap_turning(double angle,int slots,double blown=0.);
// Droop of a leading edge that has the effect of this device.
double nose_droop(const HighLiftData::Edge&,double share,double thickness);

// What the devices do to one chordwise strip.
struct Camber {
    double shift=0.;            // degrees added to the incidence felt by the nose
    double rear=0.;             // lift carried behind the nose, no nose suction
    double growth=0.;           // added chord, share of the clean chord
    double couple=0.;           // moment about the quarter chord, nose up positive
};

// What a raised spoiler takes from one strip: section lift, and the share of
// the lift of the flap behind it.
struct SpoilerLoss {double cut=0.,flap=0.;};

class HighLiftWing {
public:
    explicit HighLiftWing(const Airframe&);
    bool flapped()const{return data_->flap.slots>=0;}
    bool drooped()const{return data_->nose.kind!=HighLiftData::Nose::none;}
    // Span over which the leading edge itself turns. Krueger flaps inboard of
    // it fold out of the lower skin and leave the edge where it is.
    bool nose_at(double span)const{return drooped() && span>=turning_ && span<data_->nose.outer;}
    const HighLiftData& data()const{return *data_;}
    // Full stroke of the moving nose, radians. A Krueger panel is modelled by
    // the droop that gives the same lift.
    double nose_stop()const{return nose_stop_;}
    double flap_share(int strip)const{return strips_[strip].flap;}
    double nose_share(int strip)const{return strips_[strip].nose;}
    // Angles in radians for one strip. scheduled is the nose angle that the
    // clean polar already contains.
    struct Setting {double flap=0.,nose=0.,scheduled=0.,blown=0.;};
    // The strips act on each other through their trailing vortices. The other
    // wing is taken as a mirror image, except for the spoilers, which rise on
    // one wing to roll. own and other are the losses of the two wings.
    using Losses=std::array<SpoilerLoss,lift_strips>;
    std::array<Camber,lift_strips> camber(const std::array<Setting,lift_strips>&,
                                          const Losses* own=nullptr,const Losses* other=nullptr)const;
    // Lift of the strip with its devices. flow is the incidence in degrees and
    // grip the attached share of the lift behind the nose.
    double lift(const Camber&,double incidence,double stall)const;
    // Moment of the section about the quarter point of its clean chord. The
    // extended chord carries the whole lift cl behind that point.
    static double moment(const Camber& bent,double cl){
        const double size=1.+bent.growth;
        return bent.couple*size*size-.25*bent.growth*cl;
    }
    // Force of the flap in one strip at unit dynamic pressure.
    struct Load {double normal=0.,hinge=0.,drag=0.;};
    Load load(int strip,double angle,double incidence,double blown=0.)const;
    // Body lift that follows the circulation of the wing roots.
    double carry()const{return carry_;}
    // Station of the quarter point of the mean aerodynamic chord, metres aft of
    // the origin. Moments of the devices are taken about it.
    double balance()const{return balance_;}
    // Nose angle that an automatic device holds at this incidence (degrees) and
    // dynamic pressure, as a share of its stroke.
    double schedule(double incidence,double qbar,double mach)const;
    // Downwash at the horizontal tail, radians for one unit of added lift
    // coefficient in this strip of both wings.
    double tail_wash(int strip)const{return tail_wash_[strip];}
    // Hydraulic or electric drive of one wing's flap, sized to hold the full
    // angle at the flap limit speed of 14 CFR 25.335(e).
    double flap_torque()const{return flap_torque_;}
    double flap_inertia()const{return flap_inertia_;}
    double flap_limit_mps()const{return flap_limit_;}
    // Lift coefficient of the whole undamaged aircraft without trim loads.
    double total(double alpha_deg,double flaps,double nose=-1.)const;
    double peak(double flaps)const;
    // Lift coefficient of an approach with full flaps: 1.3 times the stalling
    // speed, at no more than 10 degrees.
    double approach_lift()const{return approach_;}
    // Moment coefficient that the devices of the undamaged aircraft add about
    // the quarter point of the mean chord, nose up positive. It holds the
    // change of downwash at the tail.
    double pitch(double alpha_deg,double flaps)const;
private:
    struct Strip {
        double span=0.,area=0.,weight=0.,flap=0.,nose=0.,chord=0.,sweep=1.,front=1.,thickness=.1;
    };
    double induce(double slope);
    void trail(const Horizontal& tail,double scale);
    const Airframe& spec_;
    const HighLiftData* data_;
    std::array<Strip,lift_strips> strips_{};
    // Induced angle at one strip for unit equivalent incidence of another.
    std::array<std::array<double,lift_strips>,lift_strips> wash_{};
    // The same with the source on one wing only, felt there and on the other.
    std::array<std::array<double,lift_strips>,lift_strips> near_{},far_{};
    std::array<double,lift_strips> tail_wash_{};
    double tail_lift_=0.,tail_z_=0.; // lift slope of both tail panels on the wing area, and their station
    HingedPlate tail_{},extended_{},edge_{};
    double plane_=1.,nose_stop_=0.,turning_=0.,carry_=0.,balance_=0.,approach_=0.;
    double flap_torque_=0.,flap_inertia_=0.,flap_limit_=0.;
};

// The horizontal tail as a trimming surface. Incidence is in radians, leading
// edge up positive.
struct TailTrim {
    double power=0.;  // nose-down moment coefficient per radian
    double travel=0.; // incidence of the full manual setting
    std::array<double,5> flap{}; // incidence that balances the flaps, quarter steps
    double follow(double flaps)const;
};
TailTrim tail_trim(const Airframe&);
} // namespace aircombat
