// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/gear.hpp>
#include "aircraft/eagle.inc"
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

void Inlet::step(const EngineState& engine,double cas,double gear,double pressure,double health){
    const double speed=std::max(0.,cas);
    const double drive=unit((engine.n2-21.)/66.);
    const double pressure_authority=unit((pressure-.09)/.71)*unit((health-.13)/.64);
    const bool guard=gear>.86 && speed<55.56 && engine.n2>35.;
    const double wedge=unit((speed/338.-1.23)*.91)*.46;
    const double demand=guard?1.:wedge;
    ramp=approach(ramp,demand,(demand>ramp?.63:.96)*pressure_authority);
    const double flow=drive*(.28+.72*drive);
    double bypass=0.;
    for(double leaf:angle)bypass+=.17*std::sin(leaf);
    const double primary=(1.-ramp)*(.77+unit(speed/163.));
    const double imbalance=std::max(0.,flow-.694*primary-.81*bypass);
    depression+=(-std::expm1(-fixed_dt*18.))*(imbalance-depression);
    for(int i=0;i<5;++i){
        const double hinge=pressure<.06 && !engine.running?0.:depression*(1.36+.049*i);
        const double torque=hinge-.34*angle[i]-.026-.042*rate[i];
        rate[i]+=fixed_dt*torque/(.0026+.00012*i);
        angle[i]+=fixed_dt*rate[i]*unit((health-.11)/.38);
        if(angle[i]<0. || angle[i]>.916){angle[i]=std::clamp(angle[i],0.,.916);rate[i]=0.;}
    }
    delivery=unit((primary+1.22*bypass+.26)/(flow+.05));
}

Systems::Systems(const Start& start) : spec_(airframe(start.aircraft)) {
    pitch_integral_ = start.elevator_bias;
    fit_={installation(spec_.id,"tank1"),installation(spec_.id,"tank2"),installation(spec_.id,"tank3")};
    const auto in = initial(start);
    state_.controls.gear = in.gear_down ? 1 : 0;
    state_.controls.flaps = in.flaps;
    state_.controls.pitch = start.elevator_bias;
    for(int i=0;i<spec_.engine_count;i++)state_.engines[i].lever=unit(in.stick.throttle);
    state_.controls.brake = in.parking ? 1 : 0;
    last_gear_=state_.controls.gear;
    last_brake_=state_.controls.brake;
    last_axes_[1]=state_.controls.pitch;
    state_.controls.left_store_kg = in.stores_kg[0];
    state_.controls.right_store_kg = in.stores_kg[1];
    if (start.hot && start.fuel > 0) {
        for (int i=0;i<spec_.engine_count;++i) {
            state_.engines[i].stage = EngineStage::running;
            state_.controls.engines[i] = {false,false,start.airborne ? start.starting_power : 0};
        }
        for(auto& tank:state_.tanks){tank.pressure=1.;tank.open=true;}
        state_.bus_volts = 28;
        state_.powered = state_.generator = true;
        state_.hydraulic = {1,1};
    } else if (start.hot) {
        // Hot airborne spawn with empty fuel still starts on live battery bus.
        state_.bus_volts = 24.8;
        state_.powered = true;
    }
}

Commands Systems::initial(const Start& start) {
    Commands c;
    c.battery = start.hot;
    std::fill_n(c.run.begin(),airframe(start.aircraft).engine_count,start.hot);
    c.parking = !start.airborne;
    c.gear_down = c.parking || start.gear_down;
    c.flaps = start.hot && !start.airborne ? .5 : 0;
    c.stick.throttle = start.airborne && start.hot ? start.starting_power * military_detent : 0;
    c.stores_kg.fill(start.store_kg/2);
    return c;
}

namespace {
// Project a rectangular tank on its local apparent-gravity vector.
// The CDF is the exact submerged fraction at a test point for a planar
// free surface. Zero-length axes reduce to the 1D/2D cases.
double level_at(Vec pull,Vec half,Vec point){
    const double span[]{std::abs(pull.x*half.x),std::abs(pull.y*half.y),std::abs(pull.z*half.z)};
    double d[3]{},offset=-pull.dot(point),scale=1.;
    int n=0;
    for(double a:span)if(a>.00001){
        offset+=a;d[n++]=2.*a;scale*=2.*a*n;
    }
    if(n==0)return 1.;
    double sum=0.;
    for(int mask=0;mask<(1<<n);++mask){
        double t=offset,s=1.;
        for(int i=0;i<n;i++)if(mask&(1<<i)){t-=d[i];s=-s;}
        if(t>0.)sum+=s*t*(n>=2?t:1.)*(n==3?t:1.);
    }
    return saturate(sum/scale);
}

// Invert the same wetted-volume function used by the pickups. Both
// outlets and pickups sample the baffle-filtered apparent acceleration.
double surface_coordinate(Vec down,Vec half,double fill){
    const double span=std::abs(down.x)*half.x+std::abs(down.y)*half.y+std::abs(down.z)*half.z;
    if(fill>=1.)return -span;
    double low=-span,high=span;
    for(int step=0;step<18;++step){
        const double mid=.5*(low+high);
        if(level_at(down,half,down*mid)>fill)low=mid;
        else high=mid;
    }
    return .5*(low+high);
}

void discharge(TankFeed& tank,const DamageEffects& damage,int index,Vec center,Vec half,
               double fuel,double capacity){
    tank.vent_m2=0.;
    tank.outflow_kg_s=0.;
    tank.exit_point=center;
    if(damage.apertures.empty())return;
    const double g=tank.apparent.length();
    const auto down=g>1.e-5?tank.apparent/g:Vec{};
    Vec centroid{};
    double level=0.;
    bool sampled=false;
    for(const auto& cut:damage.apertures){
        if(cut.tank!=index || cut.area_m2<=0.)continue;
        tank.vent_m2+=cut.area_m2;
        if(fuel<=0. || g<=1.e-5 || capacity<=0.)continue;
        if(!sampled){
            level=surface_coordinate(down,half,saturate(fuel/capacity));
            sampled=true;
        }
        const double head=down.dot(cut.offset)-level;
        if(head<=0.)continue;
        // Vented orifice. Effective contraction includes folded sheet.
        // The pump pressure is downstream, not the ullage pressure.
        constexpr double contraction=.54,density=790.;
        const double flow=contraction*density*cut.area_m2*std::sqrt(2.*gravity*g*head);
        tank.outflow_kg_s+=flow;
        centroid+=cut.offset*flow;
    }
    if(tank.outflow_kg_s>0.)tank.exit_point+=centroid/tank.outflow_kg_s;
    tank.outflow_kg_s=std::min(tank.outflow_kg_s,fuel/fixed_dt);
}
} // namespace

void Systems::fuel_network(const FlightState& f,const Commands& in,const DamageEffects& damage){
    const Vec omega{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    const Vec load{f.acceleration.x,gravity*(f.wow?std::max(.65,f.nz):f.nz),f.acceleration.z};
    const auto& tanks=f.tanks_kg;
    const bool aggregate_only=f.fuel_kg>0. && tanks[0]+tanks[1]+tanks[2]<1.e-6;
    auto& supply=state_.feed;
    const bool agile=spec_.role==Role::fighter || spec_.role==Role::attack;
    const double flow_scale=std::clamp(spec_.fuel_capacity_kg*.00086,.27,6.);
    for(int i=0;i<3;++i){
        auto& tank=state_.tanks[i];
        const double ratio=i==2?.55:.225,side=i==2?0.:i?1.:-1.;
        const double capacity=spec_.fuel_capacity_kg*ratio;
        const double fuel=aggregate_only?ratio*f.fuel_kg:tanks[i];
        const Vec center=fit_[i]?fit_[i]->center:Vec{side*spec_.span_m*.171,-.024,i==2?-.09:.11};
        const Vec half=fit_[i]?fit_[i]->half:Vec{i==2?.36:.093*spec_.span_m,i==2?.34:.094,i==2?.086*spec_.length_m:.42*spec_.plan.mean_chord};
        const Vec pickup{-.53*side*half.x,-.991*half.y,.018*half.z};
        const Vec local=-(load+f.angular_accel.cross(center)+omega.cross(omega.cross(center)))/gravity;
        // Baffles delay migration. No change of Euler angle alone can
        // uncover a port during a coordinated positive-g roll.
        tank.apparent+=(local-tank.apparent)*(-std::expm1(-fixed_dt*(i==2?3.3:4.6)));
        const double prior_loss=state_.controls.leak_kg_s[i]*fixed_dt;
        discharge(tank,damage,i,center,half,fuel,capacity);
        state_.controls.leak_kg_s[i]=std::clamp(tank.outflow_kg_s+damage.leak_kg_s[i],0.,std::max(0.,fuel/fixed_dt));
        const bool dual=spec_.id=="MiG-29A" && i==2;
        // In the MiG, the two pickups are in the feed compartment, not
        // at mid-length in a single unbaffled tank running fore to aft.
        // Model the smaller effective longitudinal free surface, with
        // check valves retaining the charged feed volume (included in kg).
        Vec compartment=half;
        if(dual)compartment.z*=.42;
        Vec port=pickup;
        if(dual)port.z*=.42;
        const double threshold=level_at(tank.apparent,compartment,port);
        const double other=dual?level_at(tank.apparent,compartment,-port):1.;
        // The two boosts at opposite ends of the MiG feed compartment
        // drive a common manifold. A pressurised accumulator in the aft
        // tank bridges a loss of head. The collector is part of, and
        // preferentially filled within, the lumped fuselage fuel mass.
        const double fill=std::min(1.,fuel/(capacity*(dual?.42:1.)));
        const double height=saturate(tank.apparent.length()*3.);
        tank.ports={height*saturate((fill-threshold)/.031),height*saturate((fill-other)/.031)};
        tank.wet=std::max(tank.ports[0],tank.ports[1]);
        const double collector_cap=flow_scale*(agile?(i==2?5.1:1.37):(i==2?.83:.32));
        // The collector is part of this tank's fuel, never added again to
        // JSBSim mass. Debits come from the actual last FDM fuel balance.
        if(tank.last_kg<0.)tank.collector=std::min(fuel,collector_cap);
        const double drawn=std::max(0.,tank.last_kg-fuel-prior_loss);
        tank.last_kg=fuel;
        double driven=0.;
        for(int e=0;e<spec_.engine_count;++e)
            if(i==2 || e%2==i || spec_.engine_count==1)
                driven=std::max(driven,saturate((f.engines[e].n2-9.)/33.));
        const double electric=state_.powered?1.:0.;
        const double pump=std::max(electric,driven*.91)*damage.fuel_path[i];
        const double inflow=flow_scale*(i==2?3.48:2.34)*pump*tank.wet;
        tank.collector=std::clamp(tank.collector+inflow*fixed_dt-drawn,0.,std::min(collector_cap,fuel));
        const double charge=tank.collector/std::max(.001,collector_cap);
        const double buffer=dual?std::sqrt(charge/(1.54-.54*charge)):saturate(charge/.059);
        const double inlet=std::max(tank.wet,buffer);
        const double target=fuel>.001?inlet*pump:0.;
        tank.pressure+=(target-tank.pressure)*(-std::expm1(-fixed_dt*(target>tank.pressure?11.:18.)));
        const bool flowing=fuel>.001 && tank.pressure>(tank.open?.115:.22) && damage.fuel_path[i]>.04;
        tank.open=flowing;
        state_.controls.tank_priority[i]=flowing?(i==2?2:1):0;
    }
    for(int i=0;i<spec_.engine_count;i++){
        const auto& left=state_.tanks[i%2];
        const auto& common=state_.tanks[2];
        double pressure=left.open?left.pressure:0.;
        if(spec_.engine_count==1 && state_.tanks[1].open)pressure=std::max(pressure,state_.tanks[1].pressure);
        if(common.open)pressure=std::max(pressure,common.pressure);
        const double flow=std::max(0.,f.engines[i].fuel_kg_h/3600.);
        supply[i]=saturate(pressure-.026*flow/flow_scale);
        if(!in.run[i])supply[i]=0.;
    }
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
    plant.lever=lever;
    const bool fuel=state_.feed[i]>.083 || (plant.stage==off && !state_.powered && flight.fuel_kg>.001);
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
        cmd.power = (dry + (dry>=.999 ? plant.augmentation : 0)) * std::sqrt(health)*unit(state_.feed[i]/.68);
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
        const double g_base = normal/9.80665*std::cos(f.pitch_deg*rad);
        const double g_span_pos = std::max(1., spec_.limit_g - 1.);
        const double g_hi = in.limit_g ? std::max(g_base, in.max_g) : spec_.limit_g;
        const double g_lo = in.limit_g ? std::min(g_base, in.min_g) : -3.0;
        const double target_g = y >= 0.
            ? g_base + y * std::max(0., g_hi - g_base)
            : g_base + y * std::max(0., g_base - g_lo);
        const double y_eff = in.limit_g
            ? (y >= 0. ? (target_g - g_base) / g_span_pos : (target_g - g_base) / 3.5)
            : y;
        const double error = std::clamp(target_g-f.nz, -5., 6.);
        // Dynamic-pressure-scaled rate damping keeps the inner loop well damped
        // across low-speed approach and high-qbar dash without exciting servo lag.
        const double damp_q = std::clamp(std::sqrt(16500./std::max(12000.,f.qbar_pa)), .35, 1.0);
        // Smooth C1 AoA limiter (no hard piecewise corner driving short-period ringing).
        const double aoa_t = unit((3.0 - margin) / 6.5);
        const double aoa_push = aoa_t * aoa_t * (3. - 2. * aoa_t) * .48 * arm;
        const double raw_pitch = (y_eff*.53 + .068*error)*arm + pitch_integral_
                               - f.q_rad_s*(.54*damp_q) - aoa_push;
        // Conditional anti-windup: freeze the integrator when saturated or rate-limited
        // in the same direction as the tracking error, or when approaching the AoA stop.
        const bool windup = (raw_pitch > .96 && error > 0.) || (raw_pitch < -.96 && error < 0.)
                         || (std::abs(a.pitch - raw_pitch) > .20 && (raw_pitch - a.pitch) * error > 0.)
                         || (in.limit_g && y >= 0. && error > 0. && f.nz > in.max_g - .05);
        if (actuation>.4 && margin>2. && !windup) {
            pitch_integral_ = std::clamp(pitch_integral_ + error*.15*fixed_dt, -.175,.205);
        }
        pitch = (y_eff*.53 + .068*error)*arm + pitch_integral_
              - f.q_rad_s*(.54*damp_q) - aoa_push;
        // Schedule rudder authority with dynamic pressure. The pedals keep
        // their full low-speed travel, including steering on the runway.
        const double authority=.186+.814/(1.+std::max(0.,f.qbar_pa)/4580.);
        yaw = rudder*arm*authority - (.56*damp_q)*(f.r_rad_s - 9.81*std::sin(f.roll_deg*rad)/f.tas_mps)
             + .026*f.beta_deg;
        // Feed forward the dihedral, rudder and yaw-rate terms of the
        // generated rolling moment. The controller moves the ailerons,
        // so hydraulic or structural failure still limits compensation.
        // Retain the coupling through pedal release while sideslip and yaw
        // rate decay. The blend returns to zero as the pilot commands roll.
        if(std::abs(rudder)>.01)pedal_coupling_=true;
        else if(std::abs(x)>.41 || (std::abs(f.beta_deg)<.35 && std::abs(f.r_rad_s)<.01))pedal_coupling_=false;
        const double commanded=pedal_coupling_?unit(std::abs(rudder)*8.+std::abs(f.beta_deg)*.35+
                                    std::abs(f.r_rad_s)*2.)*unit((.41-std::abs(x))/.32):0.;
        const double adverse=.075*f.beta_deg*rad-.012*a.yaw
                            -.135*spec_.span_m*.5*f.r_rad_s/std::max(45.,f.tas_mps);
        const double roll_power=spec_.roll_power;
        const double ff=std::clamp(adverse/roll_power,-.268,.268);
        rudder_compensation_=approach(rudder_compensation_,commanded*ff,.83);
        // The same rate gyro senses an uncommanded bank in a cross-gust.
        // Capture the current bank at neutral stick, not a wings-level
        // attitude. Pilot roll and manual trim both release this loop.
        const double manual=std::abs(x)+std::abs(in.aileron_trim);
        const double neutral=unit(1.-manual/.055);
        const double hold=std::max(commanded,.25*neutral);
        if(hold>.1 && actuation>.52 && dmg.aero.roll>.76) {
            const double tilt=std::clamp(f.pitch_deg,-65.,65.)*rad;
            const double bank_rate=f.p_rad_s+std::tan(tilt)*
                (f.q_rad_s*std::sin(f.roll_deg*rad)+f.r_rad_s*std::cos(f.roll_deg*rad));
            roll_hold_=std::clamp(roll_hold_-hold*bank_rate*1.06*fixed_dt,-.214,.214);
        } else roll_hold_=approach(roll_hold_,0.,.088);
        roll = x*arm - (.115*damp_q)*f.p_rad_s+rudder_compensation_+roll_hold_;
    } else {
        // Keep the trim that was established at handover. Switching to
        // stick/gyro must not introduce a spurious nose-down transient.
        if(airborne)pitch+=pitch_integral_;
        else pitch_integral_ = approach(pitch_integral_,0,.28);
        rudder_compensation_=roll_hold_=0.;pedal_coupling_=false;
        if (in.assist && f.wow) {
            // Dampen rapid rotation while the main gear still carries weight.
            pitch -= .78*f.q_rad_s;
        }
    }
    // Separate manual trim at the inceptor from automatic stability
    // augmentation and from the actual hydraulic surface response.
    // Commands contain trim position, not physical switch travel. An
    // overdamped spring driven by changes of the manual trim setting
    // estimates thumb motion, independent of the automatic pitch bias.
    // tau is a visual fit. No force is added to the control surfaces.
    const Vec setting{in.aileron_trim,norm(in.elevator_trim),in.rudder_trim};
    const Vec change=setting-state_.manual_trim;
    state_.manual_trim=setting;
    constexpr double tau=.115;
    const double decay=std::exp(-fixed_dt/tau);
    const Vec hat=state_.trim_hat*decay+change*(tau*(1.-decay)*38./fixed_dt);
    state_.trim_hat={norm(hat.x),norm(hat.y),norm(hat.z)};
    const Vec trim{setting.x*.192,setting.y*.38,setting.z*.25};
    state_.column={norm(x+trim.x),norm(y+trim.y),norm(rudder+trim.z)};
    state_.trim = trim.y + pitch_integral_;
    pitch += trim.y;
    // Metered control reversion with both hydraulic systems down.
    a.roll = approach(a.roll,norm(roll + trim.x + dmg.roll_jam), 4.25*actuation+.033);
    a.pitch = approach(a.pitch,norm(pitch + dmg.pitch_jam), 3.4*actuation+.028);
    a.yaw = approach(a.yaw,norm(yaw + trim.z), 2.9*actuation+.03);
    // Steering follows rolling speed, not airspeed. A stationary aircraft
    // in a headwind retains full travel. The centring cam aligns the fork
    // when the nose strut is unloaded or begins retraction.
    const auto& nose=f.wheels[0];
    const double road_speed=std::hypot(f.north_mps,f.east_mps);
    const bool grounded=nose.down && nose.load_n>0. && in.gear_down && a.gear>.99;
    const double demand=grounded?rudder*unit(1.1-road_speed/62.):0.;
    a.steer=approach(a.steer,demand,grounded?2.8*actuation:3.6);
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
}

// Gas accumulator + line compliance. Pressure is normalized to the pump
// regulator setting. Volume is litres; flows are litres per second. The
// installed volumes, leakage and servo displacements are simulator fits.
void Systems::receive_surge(double joules){
    if(std::isfinite(joules) && joules>0.)state_.surge_heat_j+=joules;
}

void Systems::hydraulics(const FlightState&,const DamageEffects& damage,std::array<double,2> rpm){
    const bool common=spec_.id=="MiG-29A";
    const double lower=std::min(rpm[0],rpm[1]);
    if(common)rpm.fill(std::max(rpm[0],rpm[1]));
    if(spec_.engine_count==1)rpm[1]=rpm[0];
    const bool backup=common && lower>=85. && state_.hydraulic[0]<10./21. &&
        state_.hydraulic[1]<10./21. && state_.feed[0]>.5 && state_.feed[1]>.5;
    auto& ctrl=state_.controls;
    const double scale=std::clamp(std::sqrt(spec_.area_m2/38.),.45,3.8);
    const double gear=std::abs(ctrl.gear-last_gear_)/fixed_dt;
    const double brakes=std::max(0.,ctrl.brake-last_brake_)/fixed_dt;
    last_gear_=ctrl.gear;last_brake_=ctrl.brake;
    std::array<double,3> axes{ctrl.roll,ctrl.pitch,ctrl.yaw};
    double stroke=0.;
    for(int i=0;i<3;++i)stroke+=std::abs(axes[i]-last_axes_[i])/fixed_dt;
    last_axes_=axes;
    const double flight_flow=actuator_flow_>=0.?actuator_flow_:.089*stroke;
    actuator_flow_=-1.;
    // For the MiG use an 8 MPa nitrogen precharge and a nominal 21 MPa
    // regulator within the 19..22 MPa band (GAF T.O. 1F-MIG29-1, hydraulic power supply).
    constexpr double exponent=1.3;
    const double precharge=common?8./21.:.36;
    const double shell=1.45*scale,line=.046*scale;
    const double max_stock=line+shell*(1.-std::pow(precharge,1./exponent));
    for(int i=0;i<2;++i){
        const double health=unit(damage.hydro_health[i]);
        double& pressure=state_.hydraulic[i];
        const double before=pressure<precharge?line*pressure/precharge:
            line+shell*(1.-std::pow(precharge/pressure,1./exponent));
        const double cycle=common?(i==0?1.:0.):.5;
        const double work=scale*(.5*flight_flow+cycle*(1.9*gear+.065*brakes));
        // A stalled accessory drive supplies nothing. A windmilling rotor
        // can still turn the pump, with poor low-speed volumetric efficiency.
        const double speed=std::clamp(rpm[i]/60.,0.,1.32);
        const double volume=1.08*scale*speed*unit((rpm[i]-6.)/19.)*health;
        const double emergency=(backup && i==1)?.12*scale:0.;
        const double leak=scale*(.0048*pressure+1.65*(1.-health)*std::sqrt(pressure));
        const double outlet=work+leak;
        const double pump=std::min(volume+emergency,outlet+(max_stock-before)/fixed_dt);
        const double after=std::clamp(before+fixed_dt*(pump-outlet),0.,max_stock);
        pressure=after<line?precharge*after/line:
            precharge*std::pow(shell/(shell+line-after),exponent);
        state_.reserve_l[i]=after;
        state_.pump_l_s[i]=pump;
        state_.outlet_l_s[i]=pump+(before-after)/fixed_dt;
    }
}

const Actuators& Systems::update(const FlightState& f, const Commands& in, const DamageEffects& damage) {
    state_.generator = false;
    double amps=0.;
    state_.generator_load.fill(0.);
    std::array<double,2> pumps{};
    int starter=-1;
    for (int i=0;i<spec_.engine_count;++i) {
        const auto& e=f.engines[i];
        if(e.running && damage.engine_health[i]>.36){
            const double available=148.*unit((e.n2-40.)/16.)*damage.generator_health[i%2];
            amps+=available;state_.generator_load[i%2]+=available;
        }
        pumps[i%2]=std::max(pumps[i%2],e.n2);
        if (state_.controls.engines[i].starter && in.run[i]) starter=i;
    }
    hydraulics(f,damage,pumps);
    const bool starting = starter>=0;
    // Equivalent DC loads. The generator carries excess load first. A
    // partially severed feeder raises the voltage drop across the trunk.
    state_.generator=amps>1.;
    const double load=7.5+(starting?68.:0.)+(in.light_load?6.5:0.)+(in.ventilation?2.4:0.)
        +(in.radar_load?17.5:0.)+(in.infrared_load?4.6:0.)+2.4*spec_.engine_count;
    const double available=in.battery?damage.battery_health*unit(state_.charge*25.):0.;
    const double battery_draw=std::min(load, std::max(0.,load-amps));
    const double charging=std::min(std::max(0.,amps-load),21.5)*available;
    state_.charge=unit(state_.charge+fixed_dt*(charging-battery_draw*available)/(3600.*11.));
    const double battery_voltage=available*(19.2+5.6*state_.charge-.025*battery_draw);
    const double generator_voltage=28.*unit(amps/load);
    const double voltage=std::max(battery_voltage,generator_voltage);
    const double resistance=(1.-damage.distribution)/std::max(.01,damage.distribution)*.25;
    // Equivalent heated current limiter with exponential heat rejection.
    // This is an installation-scale game proxy, not aircraft certification data.
    const double limiter=state_.surge_heat_j/(95.+18.*spec_.engine_count);
    state_.bus_volts=damage.bus_short?0.:std::max(0.,voltage-resistance*load)/(1.+limiter);
    state_.surge_heat_j*=std::exp(-fixed_dt/.091);
    state_.bus_current=state_.bus_volts>.1?load:0.;
    for(auto& branch:state_.generator_load)branch*=std::min(1.,(state_.bus_current+charging)/std::max(1.,amps));
    state_.powered=state_.bus_volts>=20;
    fuel_network(f,in,damage);
    // The active starter keeps ownership if the second switch is changed.
    for(int i=0; i<spec_.engine_count; ++i) {
        engine(i,f,in,damage,starter>=0 && starter!=i);
        if (state_.controls.engines[i].starter) starter=i;
    }
    if(spec_.id=="MiG-29A"){
        for(int i=0;i<2;++i){
            auto& inlet=state_.intake[i];
            inlet.step(f.engines[i],f.cas_mps,state_.controls.gear,state_.hydraulic[0],damage.engine_health[i]);
            state_.controls.engines[i].power*=.31+.69*inlet.delivery;
        }
    }else if(spec_.id=="F-15C"){
        // Fitted kinematics, not an inlet controller schedule. The lip
        // follows local incidence as ram pressure replaces static suction.
        // No extra thrust multiplier on top of the installed engine map.
        const double flight=unit(f.qbar_pa/(f.qbar_pa+2100.));
        const double incidence=unit(f.alpha_deg*rad/eagle::cowl_travel);
        for(int i=0;i<2;++i){
            auto& inlet=state_.intake[i];
            const double draw=unit((f.engines[i].n2-20.)/42.);
            const double goal=std::lerp(draw,incidence,flight);
            const double drive=unit((state_.hydraulic[i]-.08)/.73)*unit(damage.engine_health[i]);
            inlet.ramp=approach(inlet.ramp,goal,drive*1.24);
        }
    }
    surfaces(f,in,damage);
    state_.stall = !f.wow && f.tas_mps>18 && f.alpha_deg>spec_.critical_aoa_deg-2.5;
    state_.over_g = f.nz>spec_.limit_g || f.nz < -3.3;
    state_.low_fuel = f.fuel_kg < spec_.fuel_capacity_kg*.135;
    return state_.controls;
}
} // namespace aircombat
