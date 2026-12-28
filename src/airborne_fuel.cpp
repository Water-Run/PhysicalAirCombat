// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double pi=std::numbers::pi;
// Effective dilution and heat uptake in the free wake. These are coarse
// control volumes, not a resolved chemical or pressure-wave calculation.
constexpr double air_per_kg=14.7;
constexpr double visible_heat=jet_fuel_heat_j_kg*.55/(1050.*925.);
constexpr int parcel_limit=128;
}

void AirborneFuel::add(double kg,Geo site,Vec incoming,double temperature,double aperture){
    if(kg<=0.)return;
    const double share=kg/(mass+kg+air+burned);
    if(!mass && !burned){
        position=site;
        velocity=incoming;
        width=std::sqrt(std::max(.01,aperture)/pi);
        radius=width;
    }else{
        position=(Vec::between(position,site)*share).added_to(position);
        velocity+=(incoming-velocity)*share;
    }
    mass+=kg;
    heat=std::max(heat,saturate(temperature));
}

void AirborneFuel::advance(double dt){
    if(!(dt>0.))return;
    const auto slip=velocity-wind;
    const double speed=slip.length();
    const double old=mass+burned+air;
    const double turnover=std::sqrt(gravity*radius);
    // Incoming air supplies oxygen, momentum and a thermal sink. Empty
    // hot gas continues to drift and cool, without releasing more energy.
    const double intake=density*pi*radius*radius*(.33*speed+1.4*turnover+.4)*dt;
    air+=intake;
    const double enabled=saturate((heat-.30)*3.1);
    const double reaction=enabled*(3.6+.087*speed)*std::min(1.1,density/1.225);
    const double oxygen=std::max(0.,air/air_per_kg-burned);
    const double consumed=std::min(oxygen,mass*(-std::expm1(-reaction*dt)));
    mass-=consumed;
    burned+=consumed;
    rate=consumed/dt;
    const double mix=std::max(0.,intake/(old+intake));
    heat=saturate(heat*std::exp(-dt*.64)+consumed/std::max(.0001,mass+consumed));
    thermal=thermal*std::exp(-dt*(1.9+.016*speed/std::max(.35,radius)))+consumed;
    const double thermal_volume=thermal*visible_heat/density;
    const double displacement=mass/fuel_density_kg_m3+thermal_volume;
    const double limit=std::cbrt(width*width*width+displacement*(.75/pi));
    radius=std::lerp(radius,limit,-std::expm1(-dt*(limit>radius?19.:4.2)));
    const auto before=velocity;
    velocity-=slip*mix;
    const double lift=(density*thermal_volume-mass)/std::max(.001,old+intake);
    velocity.y+=gravity*dt*std::clamp(lift,-1.,1.);
    position=((before+velocity)*(.5*dt)).added_to(position);
    travel+=speed*dt;
    age+=dt;
}

void FuelWake::release(int owner,int part,int source,Geo site,Vec velocity,Vec wind,double density,
                       double kg,double heat,double area){
    if(!(kg>0.))return;
    incoming+=kg;
    // Keep adjacent drops in the same volume only while the actual outlet
    // still intersects the freshly shed cloud. Never drag an old plume with
    // the aircraft or join a departing fragment to its former parent.
    for(auto it=parcels.rbegin();it!=parcels.rend();++it){
        auto& cloud=*it;
        if(cloud.owner!=owner || cloud.part!=part || cloud.source!=source)continue;
        if(cloud.travel>std::max(3.,cloud.width*5.) ||
           Vec::between(cloud.position,site).length()>std::max(.55,cloud.width+cloud.radius))break;
        cloud.add(kg,site,velocity,heat,area);
        return;
    }
    if(parcels.size()>=parcel_limit){
        dispersed+=kg;
        return;
    }
    auto& cloud=parcels.emplace_back();
    cloud.id=++serial;
    cloud.owner=owner;cloud.part=part;cloud.source=source;
    cloud.wind=wind;cloud.density=std::max(.035,density);
    cloud.add(kg,site,velocity,heat,area);
}

void FuelWake::advance(double dt,Terrain& ground){
    for(auto& cloud:parcels){
        cloud.advance(dt);
        oxidized+=cloud.rate*dt;
    }
    std::erase_if(parcels,[&](const auto& cloud){
        const bool dilute=cloud.mass<.0001 || cloud.mass*95.<cloud.air;
        const bool cold=cloud.thermal<.0004 && cloud.rate<.001;
        if(!(cold && (dilute || cloud.heat<.30)) &&
           cloud.position.alt>ground.surface(cloud.position.lat,cloud.position.lon))return false;
        dispersed+=cloud.mass;
        return true;
    });
}
} // namespace aircombat
