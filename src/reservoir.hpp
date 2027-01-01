// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/flight.hpp>
#include <algorithm>
#include <optional>
#include <span>

namespace aircombat {
// The ballast held by each structural tile is geometric and independent
// of the current load. Reuse only on the same unchanging reference grid.
// Never use an enclosing box to decide if a tile in a dry duct is wet.
inline double retained_cell_volume(const FuelCell& c,const PartState& shell,int i){
    struct Map {
        int first;
        Vec origin,extent;
        std::array<double,MaterialGrid::size> volumes{};
    };
    const auto half=MaterialGrid::point(shell,6.5,2.5,2.5)-shell.center;
    const auto measure=[&](int tile){
        const auto at=MaterialGrid::point(shell,tile/16+.5,tile/4%4+.5,tile%4+.5);
        return c.volume_inside(at,half);
    };
    if(!c.face_count)return measure(i);
    static thread_local std::vector<Map> maps;
    auto found=std::ranges::find(maps,c.first_vertex,&Map::first);
    if(found==maps.end()){
        maps.push_back({c.first_vertex,{},{}});
        found=maps.end()-1;
    }
    if((found->origin-shell.center).squared()>0. || (found->extent-shell.half).squared()>0.){
        found->origin=shell.center;
        found->extent=shell.half;
        for(int j=0;j<MaterialGrid::size;++j)found->volumes[j]=measure(j);
    }
    return found->volumes[i];
}

// Share of the body tank that still has material of the airframe around it.
// Each block of the shell keeps the liquid within its own bounds. When it
// goes, that liquid goes too, whatever the blocks beside it do. A block that
// has torn off is open on the torn sides and holds nothing for the aircraft.
inline double held_share(const Structure& frame,std::span<const FuelCell> tank){
    double all=0.,held=0.;
    for(const auto& c:tank){
        const double volume=c.volume();
        all+=volume;
        const auto& shell=frame.part(c.carrier);
        if(shell.detached)continue;
        const auto& grid=frame.volume(c.carrier);
        if(!grid.lost){held+=volume;continue;}
        double within=0.,backed=0.;
        for(int i=0;i<MaterialGrid::size;++i){
            const double part=retained_cell_volume(c,shell,i);
            within+=part;
            if(grid.strain[i]<1.f)backed+=part;
        }
        if(within>0.)held+=volume*backed/within;
    }
    return all>0.?held/all:1.;
}

// Liquid leaves a shell that is all that remains of the aircraft. The
// original inertia fit is not a usable location for a small remnant after
// most of its mass has left. Integrate equal cell masses around their
// measured centroid. Split the old linear momentum with the relative velocity
// of two points in the rotating frame. Returns the velocity of the liquid.
inline Vec free_shell(Motion& body,const PartState& shell,const MaterialGrid& grid,Vec liquid_at,double liquid){
    const auto half=MaterialGrid::point(shell,6.5,2.5,2.5)-shell.center;
    const auto point=[&](int i){return MaterialGrid::point(shell,i/16+.5,i/4%4+.5,i%4+.5);};
    const double dry=body.mass-liquid;
    Vec first{};
    int count=0;
    for(int i=0;i<MaterialGrid::size;++i)if(grid.strain[i]<1.f){first+=point(i);++count;}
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

// A remaining rigid shell and a single liquid inventory. A closed valve,
// a high damage ratio or the loss of an outer panel alone is insufficient
// evidence of a missing reservoir. Look for actual support in both the
// parent's surviving material and the independently moving sections.
inline std::optional<Vec> empty_unbacked_tank(Motion& body,const PartState& shell,
        const MaterialGrid& grid,std::span<const FuelCell> tank,Vec liquid_at,double liquid,
        std::span<const Debris> pieces,int owner){
    const double dry=body.mass-liquid;
    if(!grid.lost || grid.lost>=MaterialGrid::size || liquid<=0. || dry<=0. ||
       std::abs(dry-shell.mass)>1.e-6*body.mass)return {};
    const auto covers=[&](int tile){
        return std::ranges::any_of(tank,[&](const FuelCell& c){
            return c.carrier==Keel && retained_cell_volume(c,shell,tile)>1.e-10;
        });
    };
    bool pierced=false;
    int count=0;
    for(int i=0;i<MaterialGrid::size;++i){
        if(grid.strain[i]>=1.f){pierced|=covers(i);continue;}
        if(covers(i))return {};
        ++count;
    }
    if(!pierced || !count)return {};
    for(const auto& piece:pieces)if(piece.owner==owner && piece.part==Keel){
        for(const auto& cell:piece.cluster)if(cell.tile>=0 && cell.tile<MaterialGrid::size && covers(cell.tile))return {};
    }
    return free_shell(body,shell,grid,liquid_at,liquid);
}
}
