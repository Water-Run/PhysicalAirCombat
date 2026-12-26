// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/gear.hpp>
#include <aircombat/systems.hpp>

#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double rad = std::numbers::pi / 180.;
constexpr double military_detent = .84;
double unit(double x) { return std::clamp(x, 0., 1.); }
double norm(double x) { return std::clamp(x, -1., 1.); }
double approach(double x, double target, double rate) {
    return x + std::clamp(target-x, -rate*fixed_dt, rate*fixed_dt);
}
void enter(Powerplant& plant, EngineStage next) {
    if (plant.stage==next) return;
    plant.stage = next;
    plant.time = 0;
}
} // namespace

Systems::Systems(const Start& start) : spec_(airframe(start.aircraft)) {
    pitch_integral_ = start.elevator_bias;
    const auto in = initial(start);
    state_.controls.gear = in.gear_down ? 1 : 0;
    state_.controls.flaps = in.flaps;
    state_.controls.pitch = start.elevator_bias;
    state_.controls.brake = in.parking ? 1 : 0;
    state_.controls.left_store_kg = in.stores_kg[0];
    state_.controls.right_store_kg = in.stores_kg[1];
    if (start.hot && start.fuel > 0) {
        for (int i=0;i<spec_.engine_count;++i) {
            state_.engines[i].stage = EngineStage::running;
            state_.controls.engines[i] = {false,false,start.airborne ? start.starting_power : 0};
        }
        state_.bus_volts = 28;
        state_.powered = state_.generator = true;
        state_.hydraulic = {1,1};
    }
}

Commands Systems::initial(const Start& start) {
    Commands c;
    c.battery = start.hot;
    std::fill_n(c.run.begin(),airframe(start.aircraft).engine_count,start.hot);
    c.gear_down = c.parking = !start.airborne;
    c.flaps = start.hot && !start.airborne ? .5 : 0;
    c.stick.throttle = start.airborne && start.hot ? start.starting_power * military_detent : 0;
    c.stores_kg.fill(start.store_kg/2);
    return c;
}

void Systems::engine(int i, const FlightState& flight, const Commands& in,
                     const DamageEffects& damage, bool busy) {
    using enum EngineStage;
    auto& plant = state_.engines[i];
    auto& cmd = state_.controls.engines[i];
    const auto& turbine = flight.engines[i];
    const double health = unit(damage.engine_health[i]);
    const double split = spec_.engine_count>1 ? in.split : 0.;
    const double lever = unit(in.stick.throttle) * (1. - unit(i%2==0 ? split : -split));
    const bool fuel = (spec_.engine_count==1 ? flight.fuel_kg : flight.tanks_kg[i%2]+flight.tanks_kg[2]) > .001;
    plant.time += fixed_dt;
    plant.blocked = Inhibit::none;
    cmd = {};
    if (health<.12) {
        enter(plant, failed);
        plant.blocked = Inhibit::damaged;
    } else if (!in.run[i] || !fuel) {
        if (!fuel && in.run[i]) plant.blocked = Inhibit::fuel;
        enter(plant, turbine.n2 > 1 ? winddown : off);
    } else if (plant.stage==failed) {
        plant.blocked = Inhibit::timeout; // cycle the switch before retrying
    } else if (plant.stage==running && turbine.running) {
        cmd.cutoff = false;
        const bool can_augment = spec_.units[i].augmented && turbine.n2>96 && health>.74 && state_.powered;
        const double wet = can_augment ? unit((lever-military_detent)/(1.-military_detent)) : 0;
        plant.augmentation = approach(plant.augmentation, wet, wet>0 ? 1.25 : 5.);
        const double dry = unit(lever/military_detent);
        cmd.power = (dry + (dry>=.999 ? plant.augmentation : 0)) * std::sqrt(health);
        return;
    } else if (turbine.running && plant.stage==ignition) {
        enter(plant, running);
        cmd.cutoff = false;
    } else if (!state_.powered || !in.battery) {
        plant.blocked = Inhibit::power;
        enter(plant, off);
    } else if (busy) {
        plant.blocked = Inhibit::waiting;
        enter(plant, off);
    } else if (lever>.12 && plant.stage!=ignition && plant.stage!=cranking) {
        plant.blocked = Inhibit::idle;
        enter(plant, off);
    } else {
        // The FlightGear turbine integrates starter torque, N2, ignition,
        // temperature and fuel flow. These switches merely sequence it.
        enter(plant, turbine.n2 >= 18 ? ignition : cranking);
        if (plant.time>32) {
            enter(plant, failed);
            plant.blocked = Inhibit::timeout;
        } else {
            cmd.starter = true;
            cmd.cutoff = plant.stage==cranking;
        }
    }
    plant.augmentation = 0;
}

void Systems::surfaces(const FlightState& f, const Commands& in, const DamageEffects& dmg) {
    auto& a = state_.controls;
    const double pressure = std::max(state_.hydraulic[0], state_.hydraulic[1]);
    const double actuation = unit((pressure-.14)/.66);
    const double arm = unit(std::sqrt(12200/std::max(12000.,f.qbar_pa)));
    const double x = norm(in.stick.roll), y = norm(in.stick.pitch), rudder = norm(in.stick.yaw);
    // Pilot and augmentation commands act on surfaces, never on attitude.
    double pitch = y, roll = x, yaw = rudder;
    const bool airborne = !f.wow && f.tas_mps>48;
    if (in.assist && state_.powered && airborne) {
        const double margin = spec_.critical_aoa_deg-f.alpha_deg;
        // JSBSim's accelerometer measures body-normal specific force in
        // standard g. A local level trajectory does not read exactly 1.000 g.
        // Account for latitude, altitude, Earth curvature and eastward motion.
        const double lat = f.latitude_deg*rad;
        const double sin2 = std::sin(lat)*std::sin(lat);
        const double local_g = 9.7803253*(1.+.00193185*sin2)/std::sqrt(1.-.00669438*sin2)
                             - 3.086e-6*f.altitude_m;
        const double curvature = (f.north_mps*f.north_mps + f.east_mps*f.east_mps)/6371000.;
        const double normal = local_g - curvature - .0001458423*f.east_mps*std::cos(lat);
        const double target_g = normal/9.80665*std::cos(f.pitch_deg*rad)
                              + y*(y>0 ? spec_.limit_g-1. : 3.5);
        const double error = std::clamp(target_g-f.nz, -5., 6.);
        // At full pressure the augmentation has finite authority. Persistent
        // asymmetry, a jam or a departed wing cannot be hidden by this loop.
        if (actuation>.4 && margin>2) {
            pitch_integral_ = std::clamp(pitch_integral_ + error*.15*fixed_dt, -.175,.205);
        }
        pitch = (y*.53 + .066*error)*arm + pitch_integral_
              - f.q_rad_s*.49 - unit((1.4-margin)/5.5)*.58;
        // Schedule rudder authority with dynamic pressure. The pedals keep
        // their full low-speed travel, including steering on the runway.
        const double authority=.186+.814/(1.+std::max(0.,f.qbar_pa)/4580.);
        yaw = rudder*arm*authority - .56*(f.r_rad_s - 9.81*std::sin(f.roll_deg*rad)/f.tas_mps)
             + .026*f.beta_deg;
        // Feed forward the dihedral, rudder and yaw-rate terms of the
        // generated rolling moment. The controller moves the ailerons,
        // so hydraulic or structural failure still limits compensation.
        const double commanded=unit(std::abs(rudder)*8.)*unit((.41-std::abs(x))/.32);
        const double adverse=.075*f.beta_deg*rad-.012*a.yaw
                            -.135*spec_.span_m*.5*f.r_rad_s/std::max(45.,f.tas_mps);
        const double roll_power=spec_.roll_power;
        const double ff=std::clamp(adverse/roll_power,-.268,.268);
        rudder_compensation_=approach(rudder_compensation_,commanded*ff,.83);
        if(commanded>.1 && actuation>.52 && dmg.aero.roll>.76) {
            roll_hold_=std::clamp(roll_hold_-f.p_rad_s*.57*fixed_dt,-.053,.053);
        } else roll_hold_=approach(roll_hold_,0.,.088);
        roll = x*arm - .115*f.p_rad_s+rudder_compensation_+roll_hold_;
    } else {
        // Keep the trim that was established at handover. Switching to
        // stick/gyro must not introduce a spurious nose-down transient.
        if(airborne)pitch+=pitch_integral_;
        else pitch_integral_ = approach(pitch_integral_,0,.28);
        rudder_compensation_=roll_hold_=0.;
        if (in.assist && f.wow) {
            // Dampen rapid rotation while the main gear still carries weight.
            pitch -= .78*f.q_rad_s;
        }
    }
    state_.trim = norm(in.elevator_trim)*.38 + pitch_integral_;
    pitch += norm(in.elevator_trim)*.38;
    // Metered control reversion with both hydraulic systems down.
    a.roll = approach(a.roll,norm(roll + in.aileron_trim*.192 + dmg.roll_jam), 4.25*actuation+.033);
    a.pitch = approach(a.pitch,norm(pitch + dmg.pitch_jam), 3.4*actuation+.028);
    a.yaw = approach(a.yaw,norm(yaw + in.rudder_trim*.25), 2.9*actuation+.03);
    a.steer = approach(a.steer, rudder*unit(1.1-f.tas_mps/62.), 2.8*actuation);
    const double effectiveness=.2+.8*actuation;
    const double pressure_demand=in.runup && f.wow ? 1. : unit(in.brake);
    a.brake = approach(a.brake,in.parking?1.:pressure_demand*effectiveness,6.);
    for(int side=0;side<2;++side)
        a.pedal[side]=approach(a.pedal[side],unit(in.pedal[side])*effectiveness,7.6);
    a.flaps = approach(a.flaps,unit(in.flaps)*unit((160.-f.cas_mps)/30.),actuation/4.2);
    a.speed_brake = approach(a.speed_brake,unit(in.speed_brake),actuation*.72);

    const double requested = in.gear_down ? 1. : 0.;
    state_.gear_lock = GearLock::none;
    if (a.gear!=requested) {
        if (!in.gear_down && (f.wow || f.agl_m<spec_.gear_height_m+.75))
            state_.gear_lock = GearLock::wheels;
        else if (in.gear_down && f.cas_mps>155) state_.gear_lock = GearLock::speed;
        else if (actuation==0) state_.gear_lock = GearLock::pressure;
        else a.gear = approach(a.gear,requested,actuation/gear_duration(spec_,in.gear_down));
    }
    if (dmg.gear_fault)state_.gear_lock=GearLock::broken;
    a.aero = dmg.aero;
    a.left_store_kg = in.stores_kg[0];
    a.right_store_kg = in.stores_kg[1];
    a.leak_kg_s = dmg.leak_kg_s;
}

const Actuators& Systems::update(const FlightState& f, const Commands& in, const DamageEffects& damage) {
    state_.generator = false;
    std::array<double,2> pumps{};
    int starter=-1;
    for (int i=0;i<spec_.engine_count;++i) {
        const auto& e=f.engines[i];
        if (e.running && e.n2>43 && damage.engine_health[i]>.36) state_.generator=true;
        pumps[i%2]=std::max(pumps[i%2],unit((e.n2-12.)/34.));
        if (state_.controls.engines[i].starter && in.run[i]) starter=i;
    }
    if(spec_.engine_count==1) pumps[1]=pumps[0];
    for (int i=0; i<2; ++i) {
        const double drive = pumps[i];
        const double target = drive*unit(damage.hydro_health[i]);
        double& pressure = state_.hydraulic[i];
        const double rate = target>pressure ? .52 : (.16 + (1.-damage.hydro_health[i])*.91);
        pressure = approach(pressure,target,rate);
    }
    const bool starting = starter>=0;
    const double drain = in.battery ? (starting ? .0037 : .00025) : 0.;
    state_.charge = unit(state_.charge + fixed_dt*(state_.generator && in.battery ? .00093 : -drain));
    state_.bus_volts = damage.bus_short ? 0 : state_.generator ? 28 :
        in.battery && state_.charge>0 ? 19.2+5.6*state_.charge-(starting ? 1.6 : 0) : 0;
    state_.powered = state_.bus_volts>=20;
    // The active starter keeps ownership if the second switch is changed.
    for(int i=0; i<spec_.engine_count; ++i) {
        engine(i,f,in,damage,starter>=0 && starter!=i);
        if (state_.controls.engines[i].starter) starter=i;
    }
    surfaces(f,in,damage);
    state_.stall = !f.wow && f.tas_mps>18 && f.alpha_deg>spec_.critical_aoa_deg-2.5;
    state_.over_g = f.nz>spec_.limit_g || f.nz < -3.3;
    state_.low_fuel = f.fuel_kg < spec_.fuel_capacity_kg*.135;
    return state_.controls;
}
} // namespace aircombat
