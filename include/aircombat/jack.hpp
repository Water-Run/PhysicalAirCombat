// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/gear.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
// A hydraulic jack behind a control valve. Oil flow follows the root of the
// pressure left after the load, so the speed is a result: it falls as the
// supply sags or the load grows and ends at zero when the jack stalls.
// load is the share of the full stall force that opposes an increase of x.
// Without supply the check valves hold the position.
inline double jack(double x,double target,double free_rate,double supply,double load){
    if(supply<=0.)return x;
    const double left=std::max(0.,supply-(target>x?load:-load));
    const double step=free_rate*std::sqrt(left)*fixed_dt;
    return x+std::clamp(target-x,-step,step);
}
// The same jack with an open line and no check valve. A load above the
// supply pressure drives the oil back and x falls towards zero.
inline double open_jack(double x,double target,double free_rate,double supply,double load){
    if(target<x)return std::max(target,x-free_rate*std::sqrt(std::max(0.,supply+load))*fixed_dt);
    const double left=supply-load;
    const double step=free_rate*std::copysign(std::sqrt(std::abs(left)),left)*fixed_dt;
    return std::clamp(x+step,0.,target);
}

constexpr double line_pressure=21.e6; // Pa at full supply, 3000 psi

// Landing gear cylinders. No cylinder drawings are public, so each one is
// sized as a designer would: it lifts its own leg at 2 g (the flaps-down
// load factor of 14 CFR 25.345) against the wind at the gear limit speed,
// with 15 % in hand. The restrictor in its line is set by the wheel speed.
struct LegJack {
    double stall_j=0.;     // work of a full stroke at full pressure
    double free_rate=0.;   // strokes per second without load
    double litres()const{return stall_j/line_pressure*1000.;}
};
constexpr double seal_friction=.05; // share of the stall force, fitted
// Mean speed of the wheel along its path without load, m/s. The only
// calibrated number: it gives the F-14 the 9 s retraction of the F-14A
// manual (NAVAIR 01-F14A-1, 1972). The times printed for the F-5E,
// MiG-21bis and MiG-29 only check the result, see tests/actuator_checks.cpp.
constexpr double wheel_speed=.31;
// Speed limit for moving the gear, m/s.
inline double gear_limit_mps(const Airframe& spec){
    if(spec.id=="F-5E")return 133.8;      // 260 KIAS, T.O. 1F-5E-1
    if(spec.id=="MiG-21bis")return 166.7; // 600 km/h, pilot's manual
    if(spec.id=="MiG-29A")return 190.3;   // 370 KIAS, GAF T.O. 1F-MIG29-1
    if(spec.id=="B737-800")return 120.9;  // 235 kt retraction limit
    if(spec.id=="A320-214")return 113.2;  // 220 kt retraction limit, EASA.A.064
    return 128.6; // 250 kt, shared
}
// Drag area of one lowered leg, m2. The same share enters the drag table.
inline double leg_drag_area(const Airframe& spec,int i){
    const auto* leg=gear_leg(spec.id,i);
    return spec.area_m2*(leg && leg->support.active()?.0194*leg->support.mass_share/.047:i==0?.0046:.0074);
}
// Work per unit travel against weight and wind, J. Positive opposes
// extension, negative opposes retraction. centre is the leg's mass centre
// when lowered. Door loads and wheel spin are not included.
inline double leg_load_j(const Airframe& spec,int i,Vec centre,double mass,double x,double lift_g,double qbar){
    constexpr double h=.01;
    const double a=std::max(0.,x-h),b=std::min(1.,x+h);
    const auto path=(gear_pose(spec,i,b).point(centre)-gear_pose(spec,i,a).point(centre))/(b-a);
    return mass*gravity*lift_g*path.y-qbar*leg_drag_area(spec,i)*gear_pose(spec,i,x).exposed*path.z;
}
inline LegJack leg_jack(const Airframe& spec,int i,Vec centre,double mass){
    const Vec wheel{centre.x,gear_wheel_radius(spec,i)-spec.gear_height_m,centre.z};
    const double v=gear_limit_mps(spec),q=.5*1.225*v*v;
    double worst=0.,length=0.;
    Vec last=gear_pose(spec,i,0.).point(wheel);
    for(int k=1;k<=100;++k){
        worst=std::max(worst,std::abs(leg_load_j(spec,i,centre,mass,k*.01,2.,q)));
        const Vec next=gear_pose(spec,i,k*.01).point(wheel);
        length+=(next-last).length();
        last=next;
    }
    return {worst/.85,length>0.?wheel_speed/length:0.};
}

// Airbrake on the fuselage. Its jack holds the full angle up to the dynamic
// pressure hold_pa; above that the wind pushes the panel back.
struct AirbrakeJack {
    double area_m2,chord_m,angle_rad,hold_pa;
    // Hinge moment of a plate as a share of the stall moment at full supply.
    double load(double x,double qbar)const{
        return qbar/hold_pa*std::sin(x*angle_rad)/std::sin(angle_rad);
    }
    double litres()const{
        constexpr double plate=1.2; // normal force coefficient of a flat plate
        const double moment=hold_pa*plate*area_m2*std::sin(angle_rad)*.5*chord_m;
        return moment*angle_rad/line_pressure*1000.;
    }
    // The selector passes the full pump flow. A small panel is held to a
    // fitted hinge speed so that it does not slam open.
    double free_rate(double pump_l_s)const{
        constexpr double hinge_rad_s=.9;
        return std::min(pump_l_s/litres(),hinge_rad_s/angle_rad);
    }
};
inline AirbrakeJack airbrake_jack(const Airframe& spec){
    // The MiG-29 handbook gives blow-back above 540 KIAS. Shared by fighters.
    constexpr double hold=47270.;
    // Panels of this project's models: a dorsal one and a ventral pair.
    if(spec.id=="F-15C")return {3.1,2.585,.785398,hold};
    if(spec.id=="J-12")return {.265,.663,.91,hold};
    // No drawing: share of the wing area. Large aircraft use rows of narrow
    // wing panels. The 737 forbids them above 320 KIAS, taken as their limit.
    const double area=.035*spec.area_m2;
    if(spec.role!=Role::fighter && spec.role!=Role::attack)return {area,.13*spec.plan.mean_chord,.91,16600.};
    return {area,std::sqrt(area),.91,hold};
}
} // namespace aircombat
