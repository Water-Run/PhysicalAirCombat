// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include "aircraft/av90.inc"
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
// Equivalent forged-alloy card. Material work and effective plastic hinge
// lengths are fits; no measured AV-90 blade damage data are assumed.
constexpr SectionMaterial alloy{2780.,71.e9,330.e6,.091};
constexpr double rpm_to_rad=std::numbers::pi/30.;
}

std::array<double,2> Structure::propeller_load(int engine)const {
    // A strip sees a dynamic pressure proportional to omega² r². Retain
    // that radial second moment on each row before combining their loads.
    constexpr double root=av90::span[0].radius;
    std::array<double,2> total{};
    for(int i=0;i<8;++i){
        const double r=blade_tip(engine,i);
        total[i/4]+=.25*saturate((r*r*r-root*root*root)/(1.-root*root*root));
    }
    return total;
}

Patch Structure::blade_ground(Motion& body,const Floor& floor,const SkinCell& cell,
                              Vec local,double h,FlightState& f){
    const int i=cell.rotor,id=cell.bounds.part;
    auto& stock=blades_.at(i).at(cell.blade);
    const auto& mount=part(id);
    if(mount.detached || av90::span[cell.segment+1].radius>stock.tip)return {};
    const auto& drive=spec_.units[i];
    auto& state=f.engines[i];
    const double radius=.5*drive.diameter;
    const double sign=(cell.blade<4?1.:-1.)*drive.sense;
    const Vec hub=drive.point+wing_state(i%2).offset(spec_.plan,drive.point)+
                  Vec{0.,0.,(cell.blade<4?-.5:.5)*av90::gap};
    const Vec radial{local.x-hub.x,local.y-hub.y,0.};
    const double r=radial.length();
    if(r<1.e-6)return {};
    const Vec axis=radial/r;
    const Vec tangent=Vec{-axis.y,axis.x,0.}*sign;
    const auto arm=body.basis.world(tangent*r);
    const double omega=state.shaft_rpm*rpm_to_rad;
    auto candidate=body;
    candidate.velocity+=arm*omega;
    auto patch=strike_floor(candidate,floor,local,cell.area,cell.depth,h,compaction(id));
    if(patch.impulse.squared()<1.e-16)return patch;
    const auto before=body.point_velocity(local)+arm*omega;
    const auto direction=patch.impulse.normalized();
    const double lever=arm.dot(direction);
    const double inverse=body.inverse_mass(local,direction)+lever*lever/av90::inertia;
    const double stop=std::max(0.,-before.dot(direction))/inverse;
    double applied=std::min(stop,patch.impulse.length());
    if(lever<0.)applied=std::min(applied,omega*av90::inertia/-lever);
    // Every inboard section transfers the same impulse but with a
    // different moment arm. The first section to reach its remaining
    // plastic moment limits the impulse actually applied to the mount.
    const Vec local_direction=body.basis.body(direction);
    const double lateral=axis.cross(local_direction).length();
    double resistance=0.;
    int yielding=-1;
    for(int k=0;k<=cell.segment;++k){
        const auto& section=av90::span[k];
        const double reach=(r-section.radius*radius)*lateral;
        if(reach<=0.)continue;
        const double width=section.chord,depth=width*section.thickness;
        const double modulus=std::numbers::pi*width*depth*depth/32.;
        const double strength=alloy.yield*(1.-.68*mount.fatigue)*(1.-.79*mount.fire);
        const double limit=modulus*strength*h/reach;
        if(limit>=applied)continue;
        yielding=k;
        applied=limit;
        const double hinge_length=std::min(.4*width,1.45*depth);
        resistance=strength*alloy.work_strain()*std::numbers::pi*.25*width*depth*hinge_length;
    }
    if(yielding>=0){
        // The last substep only spends the plastic work still required
        // to part the section. Solve E = J(v - J m^-1 / 2) for the
        // smaller impulse. Overshooting it charged the mount a different
        // amount at each sample rate.
        const double available=std::max(.0,resistance-stock.plastic[yielding]);
        const double speed=std::max(.0,-before.dot(direction));
        if(applied*(speed-.5*applied*inverse)>=available && speed>1.e-9)
            applied=2.*available/(speed+std::sqrt(std::max(.0,speed*speed-2.*available*inverse)));
    }
    patch.impulse=direction*applied;
    body.apply(local,patch.impulse);
    const double after=std::max(0.,omega+lever*applied/av90::inertia);
    state.shaft_rpm=after/rpm_to_rad;
    state.n1=100.*state.shaft_rpm/drive.rpm;
    patch.measure(before,body.point_velocity(local)+arm*after,floor.normal);
    if(yielding<0)return patch;
    auto& work=stock.plastic[yielding];
    patch.blade_work=std::min(patch.dissipated,std::max(0.,resistance-work));
    work+=patch.blade_work;
    if(work+1.e-8<resistance)return patch;
    const double cut=av90::span[yielding].radius;
    double first=0.,mass=0.;
    for(size_t k=yielding;k<std::size(av90::blade) && av90::span[k+1].radius<=stock.tip;++k){
        const auto& slice=av90::blade[k];
        mass+=slice.kg;
        first+=slice.radius*radius*slice.kg;
    }
    if(mass<=0.)return patch;
    const double center=first/mass;
    // The stock is already contained in dry nacelle mass. Releasing it
    // uses the existing mass, reaction and fragment ledger exactly once.
    mass=std::min(mass,std::max(0.,mount.mass-1.));
    if(mass>0.){
        const double half=.5*(stock.tip-cut)*radius;
        const double width=.5*av90::span[yielding].chord;
        const Vec extent{half*std::abs(axis.x)+width*std::abs(axis.y),
                         half*std::abs(axis.y)+width*std::abs(axis.x),width*.41};
        const double carried=mass*center*center;
        const auto momentum=tangent*(mass*center*after);
        // The FDM's reference inertia is fixed. Deduct the tangential
        // kinetic energy assigned to the fragment from that same shaft.
        state.shaft_rpm*=std::sqrt(std::max(0.,1.-carried/av90::inertia));
        state.n1=100.*state.shaft_rpm/drive.rpm;
        skin_loss_.push_back({id,hub+axis*center,extent,mass,patch.blade_work,momentum});
        removed_[id]+=mass;
        remass(id,mount.mass-mass);
    }
    stock.tip=cut;
    return patch;
}
} // namespace aircombat
