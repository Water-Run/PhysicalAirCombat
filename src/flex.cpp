// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/shell.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <vector>

namespace aircombat {
namespace {
constexpr double g=9.80665;
}

// Exact damped oscillator response to load held constant over one interval.
// The analytic update is stable even for a higher mode near the tick rate.
double ElasticAirframe::Mode::advance(double equilibrium,double hz,double damping) {
    const double w=2.*std::numbers::pi*hz;
    const double q=w*damping;
    const double wd=w*std::sqrt(1.-damping*damping);
    const double c=std::cos(wd*fixed_dt), s=std::sin(wd*fixed_dt)/wd;
    const double decay=std::exp(-q*fixed_dt);
    const double x=position-equilibrium;
    const double v=rate;
    position=equilibrium+decay*(x*c+(v+q*x)*s);
    rate=decay*(v*c-(q*v+w*w*x)*s);
    return position;
}

ElasticAirframe::ElasticAirframe(const Airframe& a)
    : span_(a.span_m), wing_mass_(a.dry_mass*.076),
      bending_(a.id=="MiG-29A"?1.23e6:a.id=="F-20"?9.8e5:a.id=="F-5E"?1.08e6:
               (a.dry_mass+.75*a.fuel_capacity_kg)*gravity*std::clamp(a.limit_g/9.,.17,1.26)*122./a.span_m),
      frequency_(a.id=="MiG-29A"?5.9:a.id=="F-20"?7.5:a.id=="F-5E"?8.3:
                 std::clamp(69.5/a.span_m,.81,10.4)),
      sweep_(std::clamp((a.plan.ribs[a.plan.count-1].leading-a.plan.ribs[0].leading)/
               (a.span_m*.5),.01,1.21)) {
    wing_share_=wing_fraction(a);
    if(!a.elevons())tail_box_=tail_box(a);
    // Legacy fits use an effective tank arm. A measured relative travel
    // supplies the moment compliance with the same tank station as JSB.
    fuel_arm_=tank_arm(a);
    if(const auto& tanks=fuel_tanks(a);tanks.auxiliary.share>0.){
        grouped_=&tanks;
        side_capacity_=a.fuel_capacity_kg*tanks.tank[1].share;
    }
    if(a.plan.moment_per_bend_n>0.)bending_=a.plan.moment_per_bend_n/(.212*span_);
    // Single-cell closed box. Integrate GJ (d mode/dx)^2 on the same
    // material stations as the lifting surface. Stock fraction, box
    // dimensions and Poisson ratio are estimates, not manufacturer data.
    for(int j=0;j<max_stations;++j)arms_[j]=a.body_station(j)?-1.:std::abs(a.stations[j].x);
    for(int i=0;i<a.leg_count;++i){
        const auto* leg=gear_leg(a.id,i);
        if(!leg || !leg->support.active() || leg->support.clearance<=0.)continue;
        if(leg->support.mount==GearMount::wingL || leg->support.mount==GearMount::wingR)
            outrigger_arm_[i]=std::copysign(std::max(0.,std::abs(leg->pivot.x)-a.plan.ribs[0].span),leg->pivot.x);
    }
    const auto alloy=section_material(a,RootL);
    const double shear=alloy.young/(2.*(1.+.33));
    const double inner=a.plan.ribs[0].span;
    const double length=a.plan.ribs[a.plan.count-1].span-inner;
    constexpr int n=24;
    const double dx=length/n;
    double wall_area=0.,bending_per_gauge=0.;
    for(int j=0;j<n;++j){
        const double u=(j+.5)/n;
        const auto rib=a.plan.at(inner+u*length);
        const double width=.48*rib.chord(),height=.79*rib.depth;
        const double box=width*height,perimeter=2.*(width+height);
        wall_area+=dx*perimeter;
        const double derivative=2.*u/length;
        torsional_stiffness_+=shear*4.*box*box/perimeter*derivative*derivative*dx;
        // Same thin-walled section, flat caps and the two vertical webs.
        // The primary shape used by frame_rails is u^2(3-u)/2. Integrate
        // E I (d^2 shape/dx^2)^2 for its generalized tip stiffness.
        const double second_per_gauge=height*height*(.5*width+height/6.);
        const double curvature=3.*(1.-u)/(length*length);
        bending_per_gauge+=alloy.young*second_per_gauge*curvature*curvature*dx;
    }
    const double thickness=.32*wing_mass_/(alloy.density*wall_area);
    torsional_stiffness_*=thickness;
    if(a.plan.moment_per_bend_n>0.){
        // A tank near the fuselage has very little leverage. Extrapolating
        // an estimated fuel-only sag to a distributed flight load can make
        // even the intact 1 g reference exceed the cap's elastic strain.
        // Reject that calibration, not the applied moment. Convert the
        // box's equivalent tip force back to a root moment with its arm.
        const double nominal=design_moment(a)/a.limit_g;
        const double travel=nominal/a.plan.moment_per_bend_n;
        const double cap_distance=.5*.79*a.plan.ribs[0].depth;
        const double root_strain=3.*travel*cap_distance/(length*length);
        if(root_strain>alloy.yield/alloy.young)
            bending_=bending_per_gauge*thickness*length/(.212*span_);
    }
}

ElasticAirframe::TailBox ElasticAirframe::tail_box(const Airframe& a){
    // Sections of the rendered and structural tail. Types without a table use
    // the plain rectangle of their structural module.
    std::vector<std::array<double,3>> rows; // span, chord, depth
    for(const auto& row:ShellProfile::lookup(a,StabL).rows)
        rows.push_back({row.station,row.high-row.low,2.*row.half});
    if(rows.size()<2){
        const double chord=.116*a.length_m;
        rows={{.21*a.span_m,chord,.1*chord},{.42*a.span_m,chord,.1*chord}};
    }
    TailBox box;
    box.length=rows.back()[0]-rows.front()[0];
    const auto alloy=section_material(a,StabL);
    constexpr int n=24;
    const double dx=box.length/n;
    double wall=0.,rigidity=0.,chord_sum=0.,air=0.,stock=0.,mass=0.,modal=0.;
    size_t k=1;
    for(int j=0;j<n;++j){
        const double u=(j+.5)/n,x=rows.front()[0]+u*box.length;
        while(k+1<rows.size() && x>rows[k][0])++k;
        const double v=(x-rows[k-1][0])/std::max(1.e-9,rows[k][0]-rows[k-1][0]);
        const double chord=std::lerp(rows[k-1][1],rows[k][1],v),depth=std::lerp(rows[k-1][2],rows[k][2],v);
        const double width=.48*chord,height=.79*depth;
        const double shape=.5*u*u*(3.-u),curvature=3.*(1.-u)/(box.length*box.length);
        wall+=2.*(width+height)*dx;
        rigidity+=alloy.young*height*height*(.5*width+height/6.)*curvature*curvature*dx;
        chord_sum+=chord;air+=chord*shape;
        const double section=chord*depth;
        stock+=section;mass+=section*shape;modal+=section*shape*shape;
    }
    box.air_arm=air/chord_sum;box.mass_arm=mass/stock;
    // The same share of the mass works in the box as in the wing.
    box.stiffness_per_kg=.32*rigidity/(alloy.density*wall);
    box.hz=std::sqrt(box.stiffness_per_kg*stock/modal)/(2.*std::numbers::pi);
    box.yield_m=alloy.yield/alloy.young*box.length*box.length/(3.*.5*.79*rows.front()[2]);
    return box;
}

void ElasticAirframe::step(const FlightState& s,const Actuators& a,
                           std::array<double,2> integrity,const ElasticState* measured) {
    solve(s,a,integrity,false,measured);
}
void ElasticAirframe::equilibrate(const FlightState& s,const Actuators& a,std::array<double,2> integrity){
    solve(s,a,integrity,true);
}
void ElasticAirframe::solve(const FlightState& s,const Actuators& a,
                            std::array<double,2> integrity,bool equilibrium,const ElasticState* measured){
    const auto settle=[&](Mode& mode,double target,double frequency,double damping){
        if(!equilibrium)return mode.advance(target,frequency,damping);
        mode.position=target;mode.rate=0.;
        return target;
    };
    const double q=std::clamp(s.qbar_pa,0.,175000.);
    const double aeroLoad=std::clamp(s.aero_normal_n,-1.6e7,1.6e7);
    const double common=aeroLoad*.5*wing_share_;
    // A restoring rolling moment both unloads one wing and loads the other.
    // Positive body roll moment = a larger upward load on the left.
    // Local wind is already in the strip contributions to this moment.
    // A second, independent gust term would double-load the two spars.
    const double differential=.5*s.aero_roll_nm/(.213*span_);
    const bool resolved=std::any_of(a.mounts_kg.begin(),a.mounts_kg.end(),[](double kg){return kg>0.;});
    for(int i=0;i<2;++i) {
        auto& spar=spars_[i];
        auto& sample=state_.wing[i];
        const double sign=i==0?1.:-1.;
        const double intact=std::clamp(integrity[i],0.,1.);
        double suspended=resolved?0.:(i==0?a.left_store_kg:a.right_store_kg);
        // Side totals alone do not distinguish rail loads from fuselage
        // fittings. Resolve the actual spar load when arms are known.
        if(resolved)for(int j=i;j<max_stations;j+=2)if(arms_[j]>=0.)suspended+=a.mounts_kg[j];
        const double storeLoad=std::clamp(s.nz,-8.,20.)*g*suspended;
        const double fuel=std::max(0.,s.tanks_kg[i])*intact;
        const double nominal=grouped_?grouped_->wing_shift(1,side_capacity_,s.tanks_kg[i]).x:0.;
        const double fuel_arm=std::max(0.,fuel_arm_+nominal+(i?1.:-1.)*a.wing_fuel_shift[i].x);
        const double proper=std::clamp(s.nz,-8.,20.)*g;
        const double inertia=proper*(wing_mass_*intact+fuel);
        const auto* cut=measured?&measured->wing[i]:nullptr;
        const double lift=cut?cut->air_normal_n:(common+sign*differential)*intact;
        // Different spanwise moment arms for lift, distributed structure and
        // removable stores. On the ground lift disappears and the wing sags.
        double carried=0.,first=0.;
        for(int j=i;j<max_stations;j+=2){
            if(arms_[j]<0.)continue;
            carried+=a.mounts_kg[j];first+=a.mounts_kg[j]*arms_[j];
        }
        const double store_arm=carried>0.?first/carried:.3305*span_;
        // A pod loads the support at its own span station. The pod is
        // already a structural part, so only add its generalized moment,
        // not another mass or another vertical reaction to sample.load_n.
        // A wingtip wheel carries load only when it actually meets the
        // ground. Its reaction enters the wing mode here, while JSBSim
        // and the attached leg already account for the physical force.
        double support_moment=0.;
        for(int j=0;j<max_legs;++j){
            const double arm=outrigger_arm_[j];
            if((i?arm:-arm)>0.)support_moment+=std::abs(arm)*s.wheels[j].load_n;
        }
        const double moment=cut?cut->root_moment_nm:.5*span_*(.424*lift-.344*proper*wing_mass_*intact)
            -proper*(fuel_arm*fuel+a.aero.pod_first_kg_m[i])-store_arm*storeLoad+support_moment;
        const double stiffness=std::max(.165,intact*intact);
        const double target=std::clamp(moment/(.212*span_*bending_*stiffness),-.054*span_,.079*span_);
        const double mass_factor=std::sqrt(wing_mass_/(wing_mass_+suspended*.84+fuel*.54+a.aero.pod_modal_kg[i]));
        const double hz=frequency_*mass_factor*std::sqrt(stiffness);
        const double damping=.073+.116*std::min(1.,q/32000.);
        const double second=(.08*lift-.153*storeLoad)*.39/(bending_*stiffness);
        const double section_torque=cut?cut->torsion_nm:a.aero.twist_torque_nm[i];
        const double torque=-sweep_*target/span_*.91
           + section_torque/(torsional_stiffness_*stiffness)
           + .008*a.flaps*q/21000.;
        sample.bend_m=settle(spar.primary,target,hz,damping);
        sample.second_m=settle(spar.secondary,std::clamp(second,-.003*span_,.003*span_),hz*3.34,.106);
        sample.twist_rad=settle(spar.torsion,std::clamp(torque,-.057,.057),hz*2.41,.137);
        sample.air_normal_n=lift;
        sample.load_n=cut?cut->load_n:lift-inertia-storeLoad;
        sample.root_moment_nm=moment;
        sample.torsion_nm=section_torque;
    }
    // The root stays on its fitting. Only the difference between the air load
    // and the weight of the surface itself bends it.
    const double held=std::max(.165,std::clamp(a.aero.tail*a.aero.tail,0.,1.));
    if(tail_box_.hz>0.)for(int i=0;i<2;++i){
        const double kg=a.aero.tail_kg[i];
        state_.tail_normal_n[i]=a.aero.tail_normal_n[i];
        const double bend=kg>0.?(a.aero.tail_normal_n[i]*tail_box_.air_arm-
            std::clamp(s.nz,-8.,20.)*g*kg*tail_box_.mass_arm)/(kg*tail_box_.stiffness_per_kg*held):0.;
        state_.tail[i]=settle(stabilizers_[i],std::clamp(bend,-tail_box_.yield_m,tail_box_.yield_m),
            tail_box_.hz*std::sqrt(held),.073+.116*std::min(1.,q/32000.));
    }
    state_.tail_m=.5*(state_.tail[0]+state_.tail[1]);
}

ElasticState ElasticAirframe::arriving(double h)const{
    auto s=state_;
    for(int i=0;i<2;++i){
        s.wing[i].bend_m+=spars_[i].primary.rate*h;
        s.wing[i].second_m+=spars_[i].secondary.rate*h;
        s.wing[i].twist_rad+=spars_[i].torsion.rate*h;
        s.tail[i]+=stabilizers_[i].rate*h;
    }
    s.tail_m=.5*(s.tail[0]+s.tail[1]);
    return s;
}

void ElasticAirframe::couple(AeroCondition& a) const {
    const auto& left=state_.wing[0];
    const auto& right=state_.wing[1];
    const double washout=.5*(left.twist_rad+right.twist_rad);
    // First-order load redistribution. Keep the intact reference trim
    // virtually unchanged while retaining response to asymmetry and gusts.
    a.lift*=std::clamp(1.+.48*washout,.952,1.03);
    a.roll_bias+=.084*(left.twist_rad-right.twist_rad);
    a.drag+=.11*washout*washout;
}

} // namespace aircombat
