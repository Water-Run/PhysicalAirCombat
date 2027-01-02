// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <array>
#include <span>

namespace aircombat {
struct SectionMaterial;

// What a fuselage has to carry, as a beam of bays between nose and tail.
// Stations run aft. Every load is a certification case, never an accident.
struct HullDesign {
    static constexpr int bays=36;
    std::array<double,bays+1> edge{};     // m
    std::array<double,bays> half{},depth{},axis{}; // half width, half height, height of the middle
    std::array<double,bays> kg{},load_kg{},fuel_kg{}; // airframe, payload and full tanks
    double front=0.,rear=0.;              // frames that carry the wing
    double tail=0.,tail_base=0.;          // station of the pitch control, its spars either side
    double trim=0.,trim_base=0.;          // station of the trimming surface, tail or canard
    double elevator_n=0.;                 // limit load of the tail plane at the manoeuvring speed
    double tail_twist_nm=0.;              // limit moment about the axis from one side of the trimming surface
    double trim_share=0.;                 // of the lift that it may carry either way
    double fore=0.;                       // centre of the lift of the forward body
    double fin=0.,fin_arm=0.,fin_base=0.; // station and height of the fin load, its spars
    double gear=0.,stroke=.42;            // main leg station and piston travel
    bool wing_gear=false;                 // main legs hang on the wing box
    double nose=0.,nose_share=0.;         // nose leg station and its part of the weight
    double braked_share=0.;               // the same while the aircraft pitches on to it
    double drop=0.;                       // axis of the body above the ground, legs half compressed
    double gear_base=.5,nose_base=.5;     // between the frames that take the drag of a leg
    double wing_kg=0.,wing_z=0.;          // wings, pods and legs hung on the wing frames
    double wing_fuel_kg=0.,wing_fuel_z=0.;
    double takeoff_kg=0.,landing_kg=0.;
    double limit_g=2.5,speed_mps=130.;    // manoeuvring speed
    double pressure_pa=0.;                // cabin differential at the relief valve
    double fin_force_n=0.;                // limit side load
};

// Skin and stringers of the shell, and what each cut can bear before it
// parts. Ultimate values, N and N m.
struct HullShell {
    static constexpr int cuts=HullDesign::bays-1;
    struct Cut {
        double station=0.,half=0.,depth=0.;
        double skin=0.,stringer=0.;       // m, stringers spread over the skin
        double area=0.;                   // m2 of metal
        double sag=0.,hog=0.,side=0.;     // belly in tension, crown in tension, sideways
        double shear=0.,torque=0.;
        double need_sag=0.,need_hog=0.;   // ultimate moments that sized it
    };
    std::array<Cut,cuts> cut{};
    double pitch=0.;                      // m between stringers
    double kg=0.;                         // skin and stringers of the whole shell
    Planform::Support panel{};            // mean panel for local crushing
};
// Metals of the forward, middle and aft third.
HullShell size_hull(const HullDesign&,const std::array<SectionMaterial,3>&);
// Distance between rows of stringers and their fasteners. A riveted sheet
// tears along one row, so this is also the length over which it stretches.
double rivet_pitch(double hull_radius);

// Covers of a wing box from the limit root moment, spread over the span like
// the lift of an ellipse. Ribs run from the root cut to the tip of one wing.
struct WingCover {
    Planform::Support panel{};            // mean over the box
    double kg=0.;                         // both covers of one wing
    double root=0.;                       // m, skin and stringers at the root
};
WingCover size_wing(std::span<const Rib> ribs,double limit_moment,double pitch,const SectionMaterial&);
WingCover size_wing(const Airframe&);
// Moment at a share of the exposed span over the one at the root, for the
// lift distribution of an ellipse.
double outboard_moment(double u);

// Resistance of a cut whose fibres keep the given shares of their metal, in
// the order of hull_fibre(). Returned as sag, hog and side moments.
inline constexpr int hull_fibres=24;
Vec hull_fibre(const HullShell::Cut&,int index); // x right, y up from the axis
struct HullBending {double sag=0.,hog=0.,side=0.,area=0.;};
// What each fibre still holds: stretched, and how much of that when pressed.
struct HullMetal {
    std::array<double,hull_fibres> share{},press{};
    HullMetal(){share.fill(1.);press.fill(1.);}
};
HullBending hull_bending(const HullShell::Cut&,double pitch,const SectionMaterial&,
                         const HullMetal&,double axial_n=0.);
// Neutral line for a moment that stretches the side towards pull, a unit
// vector, as its distance from the axis of the shell.
double hull_axis(const HullShell::Cut&,double pitch,const SectionMaterial&,const HullMetal&,Vec pull);
} // namespace aircombat
