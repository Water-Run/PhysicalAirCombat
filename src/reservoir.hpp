// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/flight.hpp>
#include <optional>
#include <span>

namespace aircombat {
// A remaining rigid shell and a single liquid inventory. A closed valve,
// a high damage ratio or the loss of an outer panel alone is insufficient
// evidence of a missing reservoir. Look for actual support in both the
// parent's surviving material and the independently moving sections.
inline std::optional<Vec> empty_unbacked_tank(Motion& body,const PartState& shell,
        const MaterialGrid& grid,const Installation& tank,Vec liquid_at,double liquid,
        std::span<const Debris> pieces,int owner){
    const double dry=body.mass-liquid;
    if(!grid.lost || grid.lost>=MaterialGrid::size || liquid<=0. || dry<=0. ||
       std::abs(dry-shell.mass)>1.e-6*body.mass)return {};
    const auto half=MaterialGrid::point(shell,6.5,2.5,2.5)-shell.center;
    const auto point=[&](int i){return MaterialGrid::point(shell,i/16+.5,i/4%4+.5,i%4+.5);};
    const auto covers=[&](Vec p){
        const auto d=p-tank.center,h=tank.half+half;
        return std::abs(d.x)<h.x && std::abs(d.y)<h.y && std::abs(d.z)<h.z;
    };
    bool pierced=false;
    Vec first{};
    int count=0;
    for(int i=0;i<MaterialGrid::size;++i){
        const auto p=point(i);
        if(grid.strain[i]>=1.f){pierced|=covers(p);continue;}
        if(covers(p))return {};
        first+=p;
        ++count;
    }
    if(!pierced || !count)return {};
    for(const auto& piece:pieces)if(piece.owner==owner && piece.part==tank.carrier){
        for(const auto& cell:piece.cluster)if(cell.tile>=0 && covers(point(cell.tile)))return {};
    }
    // The original aircraft inertia fit is not a usable location for a
    // small remnant after most of its mass has left. Integrate equal cell
    // masses around their measured centroid. Split the old linear momentum
    // with the relative velocity of two points in the rotating frame.
    const auto centre=first/double(count);
    Vec inertia=Motion::box_tensor(dry,half);
    for(int i=0;i<MaterialGrid::size;++i)if(grid.strain[i]<1.f)
        inertia+=Motion::box_tensor(3.*dry/count,point(i)-centre);
    const auto relative=body.basis.world(body.omega.cross(centre-liquid_at));
    const auto velocity=body.velocity-relative*(dry/body.mass);
    body.velocity+=relative*(liquid/body.mass);
    body.mass=dry;
    body.mass_center=centre;
    body.inertia=inertia;
    return velocity;
}
}
