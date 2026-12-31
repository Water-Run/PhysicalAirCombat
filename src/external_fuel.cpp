// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/motion.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr ExternalTank tanks[]{
#include "aircraft/external-stores.inc"
};
// Store numbers are shared with existing recordings. Equipment may be
// inserted between tanks, so the table order is not the mounted store ID.
static_assert(int(Weapon::eagle_tank)==17 && int(Weapon::pl12)==26 && int(Weapon::j8_belly)==27);
static_assert(int(Weapon::idf_tank)==28 && int(Weapon::tc1)==29 && int(Weapon::tc2)==30 && int(Weapon::aim9p4)==31);
constexpr auto by_store=[](){
    std::array<const ExternalTank*,int(Weapon::count)> entries{};
    for(const auto& tank:tanks){
        const auto id=std::size_t(tank.type);
        if(id>=entries.size() || entries[id])throw "Invalid external fuel index";
        entries[id]=&tank;
    }
    return entries;
}();
}

const ExternalTank* external_tank(Weapon w){
    const auto id=std::size_t(w);
    return id<by_store.size()?by_store[id]:nullptr;
}

double ExternalTank::drag_area() const {
    // Fitted form and skin-friction contributions. Emptying a closed
    // external tank changes inertia, not its frontal or wetted area.
    return std::numbers::pi*radius*(.19*radius+.0043*2.*length);
}

double Station::drag_area(const Airframe& a) const {
    if(!attached())return 0.;
    if(const auto* fit=external_tank(store))return fit->drag_area();
    return .000009*a.area_m2*weight_kg;
}

void Station::dent(Vec local,double joules){
    const auto* fit=external_tank(store);
    if(fit && attached())wall.dent(*fit,local-location,joules);
}

void TankWall::settle(Vec local){
    apparent+=(local-apparent)*(-std::expm1(-3.8*fixed_dt));
}

void TankWall::dent(const ExternalTank& fit,Vec p,double joules){
    if(joules<=0. || std::abs(p.z)>.51*fit.length || std::abs(p.x)>1.1*fit.radius ||
       std::abs(p.y)>1.1*fit.radius)return;
    // The fraction crushing the wetted shell comes from the existing
    // contact budget. No part of this work is booked as chemical energy.
    const double area=2.*std::numbers::pi*fit.radius*fit.length;
    const double gauge=fit.shell_mass()/(fit.skin.density*area);
    const double fracture_per_area=.5*fit.skin.yield*fit.skin.ductility*gauge;
    const double patch=std::numbers::pi*fit.radius*fit.radius;
    work_j+=.17*joules;
    const double open=remaining*std::clamp(work_j/fracture_per_area-.035*patch,0.,.067*patch);
    if(open<=area_m2)return;
    aperture+=(p-aperture)*((open-area_m2)/open);
    area_m2=open;
}

TankWall::Spill TankWall::discharge(const ExternalTank& fit,double kg,double qbar)const{
    if(area_m2<=0. || kg<=0. || remaining<=0.)return {};
    const double g=apparent.length();
    if(g<=1.e-5)return {};
    const auto down=apparent/g;
    const Vec half{fit.radius,fit.radius,.5*fit.length};
    const double level=surface_coordinate(down,half,saturate(kg/(remaining*fit.capacity())));
    const double head=down.dot(aperture)-level;
    if(head<=0.)return {};
    const double jet=std::sqrt(2.*gravity*g*head);
    const double lost=std::min(kg,.54*fit.density*area_m2*jet*fixed_dt);
    // Only the dispersed fraction is immediately available for combustion.
    const double dispersed=-std::expm1(-(.042+.014*jet+.000038*std::max(0.,qbar)));
    return {lost,lost*dispersed};
}

void Structure::spill_external(int index,Vec point,double opening,double mass,double mist){
    auto& p=parts_.at(Pylon0+index);
    if(!p.active || p.detached || mass<=0.)return;
    p.vented_kg+=mass-mist;
    p.vent_area=std::max(p.vent_area,opening);
    breach_fuel(Pylon0+index,point,mist,p.heat);
}

void Debris::inherit_store(const Station& m,int index,Vec center){
    store=m.store;station=index;
    const auto* fit=external_tank(store);
    if(!fit)return;
    // A retained rack is steel. Its liquid payload does not strengthen the
    // aluminium skin or provide an additional crushing-work reservoir.
    const double steel=std::max(0.,mass-m.weight_kg);
    const double bracket=work_capacity*steel/std::max(.001,mass);
    work_capacity=bracket+std::max(.001,fit->skin.specific_work()*fit->shell_mass()-m.wall.work_j);
    fuel=m.fuel_kg;
    wall=m.wall;tank_center=center;
    leak_point=tank_center+wall.aperture;
    spray.vent_area=wall.area_m2;
}

void Debris::strike_tank(Vec point,double joules){
    const auto* fit=external_tank(store);
    if(!fit)return;
    wall.dent(*fit,point+removed_center-tank_center,joules);
    leak_point=tank_center+wall.aperture;
    spray.vent_area=wall.area_m2;
}

void Debris::settle_tank(const Motion& body){
    if(fuel<=0. || !external_tank(store))return;
    const auto dv=stopped?Vec{}:(body.velocity-vel)/fixed_dt;
    const auto angular=stopped?Vec{}:(body.omega-spin)/fixed_dt;
    const auto arm=tank_center-removed_center;
    // No permanent 1 g head in free fall. Rolling and a ground reaction
    // can re-wet a previously dry opening without another contact.
    const auto local=body.basis.body(Vec{0.,-gravity,0.}-dv)-angular.cross(arm)-
                     body.omega.cross(body.omega.cross(arm));
    wall.settle(local/gravity);
}

double Avionics::drag(const Airframe& a) const {
    double area=0.;
    for(const auto& station:mounts)area+=station.drag_area(a);
    return area/a.area_m2;
}

int Avionics::visible_count(const Airframe& a) const {
    // Do not renumber the rails of a legacy tape. Keep released carrier
    // IDs visible so the empty adapter can survive a seek or a break.
    int n=a.carrier_count();
    while(n>a.station_count() && mounts[n-1].store==Weapon::none)--n;
    return n;
}

void AircraftSlot::external_fuel(const DamageEffects& damage){
    auto& f=flight;
    std::array<double,max_stations> request{};
    double total=0.;
    // A bounded bleed-air pressure estimate powers the transfer. This
    // model does not infer pressure from airspeed, heading or elapsed time.
    double compressor=0.;
    if(alive() && systems.state().powered){
        for(int i=0;i<spec.engine_count;++i)if(f.engines[i].running)
            compressor=std::max(compressor,saturate((f.engines[i].n2-12.)/65.)*damage.engine_health[i]);
    }
    const double pressure=.38*std::max(0.,f.static_pressure_pa)*compressor*compressor;
    const Vec omega{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    const Vec load{f.acceleration.x,gravity*(f.wow?std::max(.65,f.nz):f.nz),f.acceleration.z};
    for(int i=0;i<spec.carrier_count();++i){
        auto& m=avionics.mounts[i];
        if(!m.tank())continue;
        m.leak_kg_s=m.transfer_kg_s=0.;
        const auto& support=structure.part(Pylon0+i);
        if(!m.attached() || support.detached || m.fuel_kg<=0.)continue;
        const auto offset=m.location-f.mass_center;
        const Vec local=-(load+f.angular_accel.cross(offset)+omega.cross(omega.cross(offset)))/gravity;
        m.wall.settle(local);
        const double g=m.wall.apparent.length();
        const auto* fit=external_tank(m.store);
        const Vec envelope=Avionics::envelope(m.store);
        const double fill=saturate(m.fuel_kg/m.capacity_kg);
        if(m.wall.area_m2>0.){
            const auto [leaked,mist]=m.wall.discharge(*fit,m.fuel_kg,f.qbar_pa);
            if(leaked>0.){
                m.fuel_kg-=leaked;
                m.leak_kg_s=leaked/fixed_dt;
                m.weight_kg=fit->dry_kg+m.fuel_kg;
                fuel_released_kg+=leaked;
                if(!water_contact)structure.spill_external(i,m.location+m.wall.aperture,m.wall.area_m2,leaked,mist);
                if(!alive()){
                    auto motion=Motion::flight(f);
                    motion.remove_mass(leaked,m.location,{});
                    motion.write_mass(f);
                    f.mass_kg=std::max(0.,f.mass_kg-leaked);
                    structure.station(i,m.weight_kg);
                }
            }
        }
        if(pressure<=0. || m.fuel_kg<=0.)continue;
        // The internal and external pickups share a free-surface integral.
        // A short baffled bay around the drain limits fore/aft runout.
        const Vec bay{envelope.x,envelope.y,.29*envelope.z};
        const double threshold=tank_level_at(m.wall.apparent,bay,{0.,-.992*bay.y,0.});
        const double wet=saturate(g*3.)*saturate((fill-threshold)/.025);
        const double port=.0048*fit->radius*fit->radius;
        const double flow=.66*port*std::sqrt(2.*fit->density*pressure)*wet*support.integrity();
        request[i]=std::min(m.fuel_kg,flow*fixed_dt);
        total+=request[i];
    }
    if(total<=0.)return;
    // Share the receiving manifold. Distribute by actual free space so
    // equal tanks stay balanced even when very little space remains.
    std::array<double,3> free{};
    double room=0.;
    for(int i=0;i<3;++i){
        if(structure.part(i==2?Keel:RootL+i).detached)continue;
        const double limit=spec.fuel_capacity_kg*fuel_tanks(spec).tank[i].share;
        free[i]=std::max(0.,limit-f.tanks_kg[i])*saturate(damage.fuel_path[i]);
        room+=free[i];
    }
    if(room<=0.)return;
    double received=0.;
    for(int i=0;i<3;++i){
        if(free[i]<=0.)continue;
        const double accepted=dynamics.refill(i,std::min(total,room)*free[i]/room);
        systems.credit_transfer(i,accepted);
        received+=accepted;
    }
    const double fraction=saturate(received/total);
    for(int i=0;i<spec.carrier_count();++i)if(request[i]>0.){
        auto& m=avionics.mounts[i];
        const double kg=request[i]*fraction;
        m.transfer_kg_s=kg/fixed_dt;
        m.fuel_kg=std::max(0.,m.fuel_kg-kg);
        m.weight_kg=external_tank(m.store)->dry_kg+m.fuel_kg;
    }
}
} // namespace aircombat
