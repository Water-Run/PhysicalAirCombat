// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <aircombat/oleo.hpp>
#include <string_view>

namespace aircombat {
#include "../../src/aircraft/gear.inc"
// Angles in body coordinates. These are a fitted linkage path, not
// engineering drawings. Travel includes unlocking and door lead/lag.
struct GearPose {
    double pitch,roll,swivel,shortening,door,leaves,exposed;
    Vec pivot;
    Vec upright_link{};
    double bogie_pitch{};
    Vec point(Vec p,double compression=0.)const{
        Vec a=p-pivot-upright_link;
        a.y+=shortening+compression;
        const double y=a.y*std::cos(roll)+a.x*std::sin(roll);
        return pivot+upright_link+Vec{a.x*std::cos(roll)-a.y*std::sin(roll),
                         y*std::cos(pitch)-a.z*std::sin(pitch),
                         a.z*std::cos(pitch)+y*std::sin(pitch)};
    }
    std::array<double,7> angles()const{return {pitch,roll,swivel,shortening,door,leaves,exposed};}
    // Wheel centres rotate as a rigid beam about the journal, not as
    // three points attached to the same moving strut.
    Vec axle(const GearLegData& leg,int row)const{
        const double half=.5*(leg.axles-1)*leg.axle_spacing;
        const double z=row*leg.axle_spacing-half;
        const double sine=std::sin(bogie_pitch),cosine=std::cos(bogie_pitch);
        return leg.axle+Vec{0.,leg.journal_height*(1.-cosine)-z*sine,
                            half-leg.journal_height*sine+z*cosine};
    }
};

// Distance along the body between the two frames that take the drag of a leg.
// The trunnion holds its top, a brace at about 45 degrees holds its middle.
// Fitted to drawings of common legs, the real lengths differ by type.
inline double brace_base(const GearLegData& leg){return std::max(.3,.5*(leg.pivot.y-leg.axle.y));}
inline double gear_wheel_radius(const Airframe& spec,int i){
    if(const auto* leg=gear_leg(spec.id,i))return leg->radius;
    return i==0?.228:.33;
}
// Landing masses of the tabulated airliners stand 6% above zero fuel.
inline double landing_mass(const Airframe& a){
    return a.zero_fuel_kg>0.?1.06*a.zero_fuel_kg:a.dry_mass+.35*a.fuel_capacity_kg;
}
inline int tyre_count(const Airframe& spec,int index){
    const auto* leg=gear_leg(spec.id,index);
    return leg && leg->support.active()?leg->transverse_count*leg->axles:1;
}
// Mass on one modelled contact with 75% fuel.
inline double contact_share(const Airframe& a,int i){
    const auto* leg=gear_leg(a.id,i);
    const double nose=a.nose_load(loaded_center(a,.75*a.fuel_capacity_kg));
    // A nose wheel set to one side takes weight off the main leg on that side.
    const auto* front=gear_leg(a.id,0);
    const double lean=front?.5*nose*front->axle.x/a.main_y_m:0.;
    const double fraction=leg && leg->support.active()?leg->support.spring_share:
        i?.5*(1.-nose)+(i==1?lean:-lean):nose;
    return (a.dry_mass+.75*a.fuel_capacity_kg)*fraction/tyre_count(a,i);
}
// Usable piston travel. Without a figure in data/gear: transports follow the
// strokes of eight airliners by weight (NASA TM-110392, table 8), fighters
// stop 10 ft/s at 2.5 g over 0.8 of the stroke. Fitted.
inline double strut_stroke(const Airframe& a,int i){
    const auto* leg=gear_leg(a.id,i);
    if(leg && leg->stroke>0.)return leg->stroke;
    if(const double known=i?a.main_stroke_m:a.nose_stroke_m;known>0.)return known;
    return a.role==Role::fighter?.24:.42*std::pow(landing_mass(a)/70000.,.2);
}
inline double tyre_stiffness(const Airframe& a,int i){
    const auto* leg=gear_leg(a.id,i);
    if(leg && leg->tyre_pa>0.){
        const int wheels=leg->support.active()?1:std::max(1,leg->transverse_count)*std::max(1,leg->axles);
        return wheels*tyre_rate(leg->radius,leg->width,leg->tyre_pa);
    }
    // Tyres are rated at about a third of their section height, 0.17 of
    // the radius. Wheel size by load, fitted to the types in data/gear.
    const double reference=a.dry_mass+.75*a.fuel_capacity_kg;
    const double full=contact_share(a,i)*(a.design_mass_kg>0.?a.design_mass_kg:a.dry_mass+a.fuel_capacity_kg)/reference;
    const double wheels=std::ceil(full/25000.);
    const double radius=leg?leg->radius:.026*std::pow(full/wheels,.315);
    return full*gravity/(.17*radius);
}
inline bool outrigger(const GearLegData* leg){
    return leg && leg->support.active() && leg->support.clearance>0. &&
        (leg->support.mount==GearMount::wingL || leg->support.mount==GearMount::wingR);
}
// Tyre sag and piston travel under the reference load. Transports keep about
// 16% of the stroke beyond the static position (Currey, quoted in chapter 5 of
// archive.aoe.vt.edu/mason/Mason_f/M96SC05.pdf). A static to extended pressure
// ratio of 4 with a tenth of the volume in reserve gives 0.825. No source for
// fighters, where the figure is an extrapolation. Fitted. The heights of
// tests/strut_travel.cpp hold it at ordinary loads, not at the heaviest.
inline double static_travel(const Airframe& a,int i){
    const double sag=contact_share(a,i)*gravity/tyre_stiffness(a,i),stroke=strut_stroke(a,i);
    // An extra leg beside the main legs sinks as far as they do. It keeps its
    // part of the load at every weight if the gas left in it is as long as theirs.
    if(i>2 && !outrigger(gear_leg(a.id,i)))
        return sag+Oleo::reserve*stroke-(Oleo::reserve-.84)*strut_stroke(a,1);
    return sag+.84*stroke;
}
// Travel of one leg when the aircraft stands at its parked height. A leg with
// less than the main legs hangs higher by the difference. Without a leg table
// every wheel hangs level, and a nose strut of known stroke has its own travel.
inline double parked_travel(const Airframe& a,int i){
    const auto* leg=gear_leg(a.id,i);
    if(outrigger(leg) || (!leg && !i && a.nose_stroke_m>0.))return static_travel(a,i);
    return a.reference_compression_m-(leg?leg->raised:0.);
}
// One modelled contact.
inline Oleo strut(const Airframe& a,int i){
    return Oleo(contact_share(a,i),parked_travel(a,i),tyre_stiffness(a,i),strut_stroke(a,i));
}
inline bool strut_instrumented(const Airframe& spec){
    // Gear generation requires a full set of pressure-bearing legs.
    // A tricycle with one wheel per leg can have the same channels as a truck.
    const auto* first=gear_leg(spec.id,0);
    return first && first->stroke>0.;
}
// A support at rest, pushed in by the given travel.
inline void rest_on(const Airframe& a,int i,double travel,Wheel& wheel){
    const auto r=strut(a,i).rest(travel);
    wheel.compression_m=travel;
    wheel.piston_m=r.piston_m;wheel.tyre_m=r.tyre_m;wheel.buffer_m=r.buffer_m;
}
// Piston, tyre and end buffer of one support, or nothing if they do not add up
// to the travel of the contact.
inline bool strut_divided(const Wheel& wheel){
    return std::abs(wheel.piston_m+wheel.tyre_m+wheel.buffer_m-wheel.compression_m)<1.e-6;
}
inline int brake_channel(const Airframe& spec,int index){
    const auto* leg=gear_leg(spec.id,index);
    return leg && leg->support.active()?leg->support.brake:index==1?0:index==2?1:-1;
}
inline double tyre_offset(const GearLegData& leg,int tyre){
    if(leg.transverse_count==4)return (tyre<2?-1.:1.)*
        (.5*leg.centre_spacing+((tyre==0 || tyre==3)?leg.spacing:0.));
    return (tyre-.5*(leg.transverse_count-1))*leg.spacing;
}
inline GearPose gear_pose(const Airframe& spec,int i,double travel,double compression=0.){
    if(const auto* leg=gear_leg(spec.id,i)){
        const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
        const double folded=1.-ramp((travel-.105)/.796);
        const double doors=ramp(travel/.104);
        // An offset clevis delays only the inside panel. The wheel
        // remains locked until both lips have passed one another.
        const double lead=leg->leaf_start;
        const double leaves=ramp((travel-lead)/(.104-lead))*ramp((1.-travel)/.143);
        // A compound link can swing clear of the duct before it draws the
        // tyre inward. Every axis is a function of the same measured stroke.
        const double reach=std::sin(folded*std::numbers::pi);
        // A lightly loaded two-axle truck hangs rear-low. Close its
        // trimmer stroke with the measured leg compression and remove
        // trailing pitch before the truck enters the wheel well.
        const double free_stroke=.5*(leg->axles-1)*leg->axle_spacing*std::abs(std::sin(leg->trail_pitch));
        const double trail=free_stroke>0.?leg->trail_pitch*ramp((travel-.8)/.105)*
            (1.-ramp(compression/free_stroke)):0.;
        const double tuck=leg->roll_start>0.?ramp((folded-leg->roll_start)/(1.-leg->roll_start)):folded;
        return {leg->pitch*folded+leg->pitch_sine*reach,leg->roll*tuck+leg->roll_sine*reach,
                leg->swivel*ramp((folded-leg->turn_start)/(leg->turn_end-leg->turn_start)),leg->shorten*ramp((folded-.055)/(.82-leg->draw_lead)),
                leg->door*doors,leg->leaves*leaves,std::cos(folded*std::numbers::pi*.5),leg->pivot,leg->upright_link,
                trail+leg->bogie_pitch*ramp((folded-leg->pitch_start)/(leg->pitch_end-leg->pitch_start))};
    }
    // An auxiliary leg with no geometry stays stowed.
    if(i>2)return {};
    const bool nose=!i;
    const bool f20=spec.id=="F-20",f5a=spec.id=="F-5A";
    const double side=nose?0.:i==1?-1.:1.;
    const auto ramp=[](double t){ t=saturate(t);return t*t*(3.-2.*t); };
    const double folded=1.-ramp((travel-.105)/.796);
    const double doors=ramp(travel/.104);
    const double leaves=doors*ramp((1.-travel)/.143);
    const double pitch=nose?1.84:.06;
    const double offset=(f20||f5a)?0.:nose?.228*.56*.69:side*.33*.68*.64;
    const Vec pivot{nose?-offset:side*(spec.main_y_m+(f20?-.08:f5a?-.06:.015)),
                    nose?-.395:(f20?-.28:f5a?-.22:-.23),
                    nose?spec.nose_x_m-.11:spec.main_x_m+.066};
    const double roll=nose?0.:-side*folded*(f20?1.56:1.58);
    // These bays were cut for wheels hanging 0.112 m below the parked height.
    const double drawn=(spec.reference_compression_m-.112)*ramp((folded-.055)/.82);
    return {pitch*folded,roll,0.,drawn,
            (nose?-1.:side)*1.46*doors,1.51*leaves,std::cos(folded*std::numbers::pi*.5),pivot};
}
} // namespace aircombat
