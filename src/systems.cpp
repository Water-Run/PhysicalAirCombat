// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/gear.hpp>
#include <aircombat/high_lift.hpp>
#include <aircombat/spoilers.hpp>
#include "aircraft/eagle.inc"
#include <aircombat/atmosphere.hpp>
#include <aircombat/systems.hpp>
#include <aircombat/jack.hpp>

#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>
#include <optional>
#include <span>

namespace aircombat {
namespace {
constexpr double rad = std::numbers::pi / 180.;

double unit(double x) { return std::clamp(x, 0., 1.); }
double norm(double x) { return std::clamp(x, -1., 1.); }
double approach(double x, double target, double rate) {
    return x + std::clamp(target-x, -rate*fixed_dt, rate*fixed_dt);
}
// Compression ramps of every type share one jack size: 1.4 times the air
// load at the 800 kt limit of the F-15C (104 kPa), a fit. Duct pressure
// opposes lowering the ramp and helps to raise it. Free speeds are fits.
double ramp_load(double qbar_pa){return std::max(0.,qbar_pa)/(1.4*103700.);}
double ramp_supply(double pressure){return unit((pressure-.08)/.73);}
double ramp_jack(double x,double target,double free_rate,double pressure,double qbar_pa){
    return jack(x,target,free_rate,ramp_supply(pressure),ramp_load(qbar_pa));
}
void enter(Powerplant& plant, EngineStage next) {
    if (plant.stage==next) return;
    plant.stage = next;
    plant.time = 0;
}

// Integral of the fitted open-circuit voltage over charge. A disconnected
// battery retains its own energy and cannot contribute through a dead relay.
constexpr double empty_v=19.2;
double voltage_span(const BatteryState& b){
    return (b.service==BatteryService::silver_zinc?27.6:24.8)-empty_v;
}
double stored_charge_j(const BatteryState& b){
    return 3600.*b.capacity_ah*b.charge*(empty_v+.5*voltage_span(b)*b.charge);
}

// Gas accumulator and compliant line share a pressure. Below the gas
// precharge only the line expands. Integrate p dV exactly across both
// regions so that crossing the precharge within one step loses no energy.
struct Accumulator {
    static constexpr double exponent=1.3;
    static constexpr double full_j_per_l=21.e3; // 21 MPa × 1 litre
    double scale,precharge,shell,line,capacity;
    explicit Accumulator(const Airframe& spec):
        scale(hydraulic_scale(spec)),
        precharge(spec.id=="MiG-29A"?8./21.:.36),
        // Combined, equivalent accumulator volume for the fitted
        // control circuits. This is a gameplay estimate.
        // Usable fluid still comes from the same finite reservoir.
        shell((spec.id=="J-10A" || spec.id=="F-CK-1A"?2.20:1.45)*scale),line(.046*scale),
        capacity(line+shell*(1.-std::pow(precharge,1./exponent))){}

    double pressure(double litres)const{
        if(litres>=capacity)return 1.;
        if(litres<line)return precharge*litres/line;
        return precharge*std::pow(shell/(shell+line-litres),exponent);
    }
    // Implicit discharge into atmosphere. At low pressure the gas has
    // already expanded and p is linear in volume. Solve that square root
    // exactly so an open pipe never alternates between empty and full.
    double vent(double supplied,double full_loss)const{
        if(supplied<=0.)return 0.;
        if(full_loss<=0.)return std::min(supplied,capacity);
        if(supplied>=capacity+full_loss)return capacity;
        if(supplied<=line+full_loss*std::sqrt(precharge)){
            const double k=full_loss*std::sqrt(precharge/line);
            const double root=2.*supplied/(std::sqrt(k*k+4.*supplied)+k);
            return root*root;
        }
        // Charged gas gives a smooth monotone convex residual. Start on
        // the high side and converge to V + k sqrt(p(V)) = supplied.
        double v=std::min(capacity,supplied);
        for(int i=0;i<8;++i){
            const double loss=full_loss*std::sqrt(pressure(v));
            const double step=(v+loss-supplied)/(1.+.5*exponent*loss/(shell+line-v));
            v-=step;
            if(std::abs(step)<1.e-13)break;
        }
        return v;
    }
    double energy(double litres,double p)const{
        if(litres<=line)return .5*full_j_per_l*p*litres;
        return full_j_per_l*(.5*line*precharge+(p*(shell+line-litres)-precharge*shell)/(exponent-1.));
    }
};
} // namespace

void Inlet::Hinges::step(const intake::Doors& d,double outside_pa,double duct,double freedom){
    suction+=-std::expm1(-fixed_dt*18.)*(1.-duct-suction);
    for(int i=0;i<d.count;++i){
        const double pull=suction*outside_pa*d.width_m*d.length_m*.5*d.length_m*std::cos(angle[i]);
        rate[i]+=fixed_dt*(pull-d.preload_nm-d.spring*angle[i]-d.damping*rate[i])/d.inertia;
        angle[i]+=fixed_dt*rate[i]*freedom;
        if(angle[i]<0. || angle[i]>d.travel){angle[i]=std::clamp(angle[i],0.,d.travel);rate[i]=0.;}
    }
}

void Inlet::side_ramp(const FlightState& f,int side,double pressure,double health,Powerplant& plant,EngineCommand& command){
    // The three panels stay pinned to the same rails. Rates and the
    // schedule are fits.
    constexpr double lift=.087/.268; // hinge travel over the first panel length
    const double draw=unit((unit(f.engines[side].n2*.01)-.17)/.83);
    const double ram=unit(std::max(0.,f.qbar_pa)/(std::max(0.,f.qbar_pa)+9200.));
    const double goal=unit((f.mach-.81)*.789+ram*(1.-draw)*.041);
    ramp=ramp_jack(ramp,goal,1.17*unit(health),pressure,f.qbar_pa);
    breathe(*intake::fit("Su-15TM"),f,side,{0.,std::asin(lift*ramp)/rad},{0.,std::asin(lift*goal)/rad},
            plant,command,intake::door_set("Su-15TM"));
}

void Inlet::shuttered(const FlightState& f,int side,double gear,double pressure,double health,Powerplant& plant,EngineCommand& command){
    // The mouth is shut on the ground from idle upwards and opens at 200 km/h.
    // Above it the ramps follow the F-15C schedule within their own travel.
    constexpr double shut=1.,travel_deg=.528/rad,rest_deg=10.5;
    const bool guard=gear>.86 && f.cas_mps<55.56 && f.engines[side].n2>35.;
    const double wedge=std::clamp((intake::lookup(intake::eagle_ramp_deg,f.mach)-rest_deg)/travel_deg,0.,.46);
    const double demand=guard?shut:wedge;
    ramp=ramp_jack(ramp,demand,.78*unit((health-.13)/.64),pressure,f.qbar_pa);
    breathe(*intake::fit("MiG-29A"),f,side,{0.,rest_deg+ramp*travel_deg},{0.,rest_deg+wedge*travel_deg},
            plant,command,intake::door_set("MiG-29A"),unit((health-.11)/.38));
}

void Inlet::powered_flap(const FlightState& f,const EngineFit::Core& core,int side,double pressure,double health,
                         double flaps,EngineCommand& command){
    // A pressure tap from this compressor alone supplies this flap.
    // Model the discharge to ambient as a compressible orifice, bounded
    // by both compressor throughput and the choked mass flow. The flap
    // actuator, hydraulic supply and dry-power interlock move the valve.
    const auto& engine=f.engines[side];
    const double n=unit(engine.n2*.01),draw=unit((n-.17)/.83);
    const double drive=unit((pressure-.075)/.79)*unit(health);
    const bool dry=engine.running && !engine.afterburner && !command.cutoff;
    const double demand=dry && command.power<=1.?unit((flaps-.12)/.36):0.;
    valve=approach(valve,demand,(demand>valve?2.46*drive:4.15));
    bleed_kg_s=jet_speed_mps=bleed_pa=command.bleed_fraction=0.;
    if(!dry || valve<=0. || health<=0. || n<=0.)return;
    constexpr double gas=287.05,gamma=1.4,slot_area=.00173;
    const double ambient=std::max(1.,f.static_pressure_pa);
    const double kelvin=std::max(170.,f.static_air_c+273.15);
    const double ratio=1.+(core.pressure_ratio-1.)*draw*draw*draw*unit(health)*recovery;
    if(ratio<=1.)return;
    const double temperature=kelvin*(1.+(std::pow(ratio,(gamma-1.)/gamma)-1.)/.814);
    const double effective=std::max(1./ratio,std::pow(2./(gamma+1.),gamma/(gamma-1.)));
    bleed_pa=ambient*(ratio-1.);
    const double speed2=2.*gas*temperature*gamma/(gamma-1.)*(1.-std::pow(effective,(gamma-1.)/gamma));
    jet_speed_mps=std::sqrt(std::max(0.,speed2));
    const double density=ambient*ratio*std::pow(effective,1./gamma)/(gas*temperature);
    const double air=core.air_kg_s*draw*recovery*(ambient/101325.)*std::sqrt(288.15/kelvin);
    bleed_kg_s=std::min(.046*air,slot_area*valve*density*jet_speed_mps);
    command.bleed_fraction=bleed_kg_s/std::max(.001,air);
}

void Inlet::breathe(const intake::Fit& fit,const FlightState& f,int side,const intake::Pose& pose,const intake::Pose& rated_pose,
                    Powerplant& plant,EngineCommand& command,const intake::Doors* doors,double door_freedom,Inlet* other){
    // The low spool draws the flow. In a stall most of it stops or reverses.
    const double kelvin=f.static_air_c+273.15+exhaust_rise,speed=std::clamp(f.engines[side].n1*.01,0.,1.1);
    const double calm=intake::lookup(intake::flow_line,intake::corrected_speed(speed,f.mach,kelvin));
    const double draw=calm*(1.-.62*surge);
    const auto opening=[&](const std::array<double,5>& leaves){
        double area=0.,most=0.;
        if(doors)for(int i=0;i<doors->count;++i){area+=doors->open(leaves[i]);most=std::max(most,leaves[i]);}
        const double along=std::cos(most); // only the jet along the duct keeps its head
        return std::pair{intake::door_flow*area,.85*along*along};
    };
    const auto [side_m2,head]=opening(angle);
    const auto [rated_m2,rated_head]=opening(rated.angle);
    const double lee=fit.side_ramp && side?-f.beta_deg:f.beta_deg;
    const auto condition=[&](double wind,double flow,double cone_m){
        return intake::Condition{f.mach,f.alpha_deg,wind,fit.design_kg_s*flow,pose.cowl_deg,pose.ramp_deg,side_m2,head,cone_m};
    };
    const auto now=condition(lee,draw,pose.cone_out_m);
    // The engine map stands for the same spool speed in the same air, in
    // straight flow into the scheduled intake. That loss is not taken twice.
    const intake::Condition straight{f.mach,0.,0.,fit.design_kg_s*calm,rated_pose.cowl_deg,rated_pose.ramp_deg,rated_m2,rated_head,rated_pose.cone_out_m};
    const double full=intake::corrected_speed(1.,f.mach,kelvin);
    // Air through the throat follows from its area, its Mach number and the
    // pressure behind the shocks, not from what the engine asked for.
    const double full_head=f.static_pressure_pa/intake::detail::static_ratio(f.mach);
    const double unit_flow=full_head/101325.*std::sqrt(288.15/(kelvin*intake::detail::thermal(f.mach)));
    const auto through=[&](const intake::Recovery& r,double part){
        return part*intake::choked_flux*intake::lookup(fit.throat_m2,pose.ramp_deg)*r.throat*r.shock*unit_flow;
    };
    // Two passages join ahead of the engine. Areas in the fit are their sum,
    // so a passage with half of the flow stands for the whole intake.
    const auto joined=[&]{
        const auto left=intake::recover(fit,condition(lee,2.*draw*share,pose.cone_out_m));
        const auto right=intake::recover(fit,condition(-lee,2.*draw*other->share,other->ramp*fit.cone_travel_m));
        other->recovery=right.total;other->distortion=right.distortion;
        auto out=left;
        out.total=share*left.total+other->share*right.total;
        const double uneven=share*left.loss+other->share*right.loss+2.*share*other->share*std::abs(left.total-right.total);
        out.loss=uneven;out.distortion=.47+uneven*(2.2+6.6*uneven);
        out.throat=std::max(left.throat,right.throat);
        // The column of air in the longer branch of pressure gains speed until
        // both ends agree on the static pressure at the junction.
        const double area=.5*intake::lookup(fit.throat_m2,pose.ramp_deg);
        const auto junction=[&](const intake::Recovery& r){
            return r.total*intake::detail::static_ratio(intake::detail::subsonic(std::min(.98,r.throat*r.shock/r.total)));
        };
        constexpr double column_m=4.5; // lip to junction, about the same in both built aircraft
        throat_kg_s=through(left,.5)+through(right,.5);
        const double mass=fit.design_kg_s*draw*out.total*unit_flow;
        if(mass>.02*fit.design_kg_s)
            share+=std::clamp(fixed_dt*area/(2.*column_m*mass)*full_head*(junction(left)-junction(right)),-.02,.02);
        else share+=(.5-share)*-std::expm1(-fixed_dt*4.);
        share=std::clamp(share,.05,.95);
        other->share=1.-share;
        return out;
    };
    const auto live=other?joined():intake::recover(fit,now);
    const auto standard=!other && now==straight?live:intake::recover(fit,straight);
    if(doors){
        Hinges live_doors{depression,angle,rate};
        live_doors.step(*doors,f.static_pressure_pa,live.duct,door_freedom);
        depression=live_doors.suction;angle=live_doors.angle;rate=live_doors.rate;
        rated.step(*doors,f.static_pressure_pa,standard.duct,1.);
    }
    recovery=live.total;nominal=standard.total;distortion=live.distortion+exhaust_distortion;
    delivery=recovery/nominal;
    filling=live.throat;
    if(!other)throat_kg_s=through(live,1.);
    door_kg_s=throat_kg_s*live.side/std::max(1.e-9,1.-live.side);
    margin=1.-distortion/intake::lookup(intake::surge_line,100.*draw);
    // Distortion beyond the surge line breaks the flow down within a few
    // hundredths of a second. The duct empties, the blades reattach and the
    // flow returns, to stall again while the cause remains. Times are fits.
    const bool burning=f.engines[side].running && !command.cutoff;
    if(!burning)stalled=false;
    else if(margin<0.)stalled=true;
    if(stalled){
        surge+=-std::expm1(-fixed_dt/.012)*(1.-surge);
        if(surge>.93)stalled=false;
    }else surge*=std::exp(-fixed_dt/.11);
    if(surge<1.e-6)surge=0.;
    if(surge>.5)plant.augmentation=0.; // the flame leaves the afterburner
    if(surge>0.)command.power=std::min(command.power,surge>.05?1.:command.power)*(1.-.55*surge);
    // Stream thrust follows face pressure. The ambient force on the nozzle
    // exit does not, so net thrust falls faster than the recovery.
    const double gain=1.+fit.nozzle_share*intake::detail::static_ratio(f.mach)/nominal;
    // The map was drawn for a standard day at this height.
    const auto day=air_column(f.altitude_m,1013.25,15.,0.);
    const double air=f.static_pressure_pa/day.pressure_pa*
        intake::speed_response(full,intake::corrected_speed(1.,f.mach,day.temperature_c+273.15),f.mach);
    command.inlet_factor=std::max(0.,1.+gain*(recovery/nominal-1.))*(1.-.8*surge)*air;
}

Systems::Systems(const Start& start) : spec_(airframe(start.aircraft)),tail_(tail_trim(spec_)) {
    for(int i=0;i<spec_.engine_count;++i)delivery_area_[i]=delivery_section(spec_.units[i]);
    for(int i=0;i<max_engines;++i){
        const auto* unit=installation(spec_.id,"generator"+std::to_string(i+1));
        if(!unit || !unit->drives)break;
        generators_[generator_count_++]=unit;
    }
    // Both cold and hot starts carry the same usable fluid. A hot
    // accumulator already contains part of this inventory.
    state_.hydraulics.inventory_l.fill(12.*hydraulic_scale(spec_));
    const auto in = initial(start);
    for(int i=0;i<int(state_.batteries.size());++i){
        const auto* fit=installation(spec_.id,i==0?"battery":i==1?"battery2":"battery3");
        if(!fit && i)break;
        auto& cell=state_.batteries[i];
        cell.capacity_ah=fit && fit->capacity_ah>0.?fit->capacity_ah:11.;
        if(fit)cell.service=fit->service;
        cell.charge=1.;
        cell.stored_j=stored_charge_j(cell);
        state_.electrical.stored_j+=cell.stored_j;
    }
    state_.controls.gear = in.gear_down ? 1 : 0;
    state_.gear_selected=state_.gear_least=state_.controls.gear;
    state_.controls.flaps = in.flaps;
    // The trim solver returns one aerodynamic demand. Split it between
    // the jack and the residual elevator only once, before the first tick.
    state_.manual_trim.y=in.elevator_trim;
    state_.trim_incidence=-in.elevator_trim*tail_.travel;
    pitch_integral_=start.elevator_bias-in.elevator_trim*SystemsState::stabilizer_gain;
    state_.controls.pitch=pitch_integral_;
    kit_=control_kit(spec_);
    gain_=control_gain(spec_.id);
    state_.trim=start.elevator_bias;
    for(int i=0;i<spec_.engine_count;i++)
        state_.engines[i].metering=state_.engines[i].lever=unit(in.stick.throttle);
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
        for(auto& tank:state_.tanks){
            tank.pressure=1.;tank.open=true;
            // A hot start already has pressure at each boost outlet.
            // Empty or disconnected branches still close on the first solve.
            for(auto& branch:tank.wing.pumps){branch.pressure=1.;branch.open=true;}
        }
        if(start.settled_gravity){
            const auto& tanks=fuel_tanks(spec_);
            const auto initial=tanks.fill(start.fuel);
            for(int i=0;i<2;++i)if(tanks.tank[i].share>0.){
                auto& tank=state_.tanks[i];
                const double cap=spec_.fuel_capacity_kg*tanks.tank[i].share;
                tank.wing.fill(tanks,cap,cap*initial[i]);
                tank.wing.equilibrate(tanks,i,*start.settled_gravity);
                tank.apparent=*start.settled_gravity;
                tank.collector=tank.wing.trapped_kg;
                state_.controls.wing_fuel_shift[i]=tank.wing.shift;
            }
        }
        state_.bus_volts = 28;
        state_.powered = state_.generator = true;
        state_.hydraulic = {1,1};
        const Accumulator accumulator(spec_);
        state_.reserve_l.fill(accumulator.capacity);
        state_.hydraulics.stored_j.fill(accumulator.energy(accumulator.capacity,1.));
    } else if (start.hot) {
        // Hot airborne spawn with empty fuel still starts on live battery bus.
        state_.bus_volts=empty_v+voltage_span(state_.batteries[0]);
        state_.powered = true;
    }
    state_.electrical.source_v=state_.bus_volts;
}

Commands Systems::initial(const Start& start) {
    Commands c;
    c.battery = start.hot;
    std::fill_n(c.run.begin(),airframe(start.aircraft).engine_count,start.hot);
    c.parking = !start.airborne;
    if(start.aircraft=="B737-800" && start.airborne)
        c.elevator_trim=norm(start.elevator_bias/SystemsState::stabilizer_gain);
    c.gear_down = c.parking || start.gear_down;
    c.flaps = start.hot && !start.airborne ? .5 : unit(start.initial_flaps);
    c.stick.throttle = start.airborne && start.hot ? start.starting_power * military_detent : 0;
    c.stores_kg.fill(start.store_kg/2);
    return c;
}

// Project a rectangular tank on its local apparent-gravity vector.
// The CDF is the exact submerged fraction at a test point for a planar
// free surface. Zero-length axes reduce to the 1D/2D cases.
double tank_level_at(Vec pull,Vec half,Vec point){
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
        if(tank_level_at(down,half,down*mid)>fill)low=mid;
        else high=mid;
    }
    return .5*(low+high);
}

namespace {
// Integrate the wet part without voxelising the vessel. On a closed mesh,
// the flux of down * max(dot(p,down)-level,0) equals the volume below
// the free surface. The linear head clipped on one triangle has an exact
// cubic integral. This also works for saddle tanks with an internal duct.
struct WettedFace {
    double low,mid,high,area;
    double flux(double level)const{
        if(level>=high)return 0.;
        const double a=low-level,b=mid-level,c=high-level;
        if(level<=low)return area*(a+b+c);
        if(level>=mid)return area*c*c*c/((high-low)*(high-mid));
        return area*(a+b+c-a*a*a/((high-low)*(mid-low)));
    }
};

struct LiquidSection {
    double low=1.e9,high=-1.e9,total=0.;
    std::vector<WettedFace> faces;
    std::span<const FuelCell> boxes;
    Vec down;
    LiquidSection(std::span<const FuelCell> cells,Vec direction):down(direction.normalized()){
        std::size_t size=0;
        for(const auto& c:cells)size+=c.face_count;
        if(!size)boxes=cells;
        faces.reserve(size);
        for(const auto& c:cells){
            total+=c.volume();
            if(!c.face_count){
                const double at=down.x*c.center.x+down.y*c.center.y;
                const double reach=std::abs(down.x)*c.half.x+std::abs(down.y)*c.half.y+std::abs(down.z)*c.half.z;
                low=std::min(low,at-reach);high=std::max(high,at+reach);
                continue;
            }
            const auto points=c.vertices();
            for(const auto t:c.faces()){
                const auto a=points[t.a].xyz(),b=points[t.b].xyz(),d=points[t.c].xyz();
                const double base=down.z*c.center.z;
                double x=down.dot(a)-base,y=down.dot(b)-base,z=down.dot(d)-base;
                if(x>y)std::swap(x,y);
                if(x>z)std::swap(x,z);
                if(y>z)std::swap(y,z);
                low=std::min(low,x);
                high=std::max(high,z);
                // Oriented projected area divided by three for barycentric integration.
                faces.push_back({x,y,z,(b-a).cross(d-a).dot(down)/6.});
            }
        }
    }
    double fraction(double level)const{
        if(!total)return 0.;
        if(level>=high)return 0.;
        if(level<=low)return 1.;
        double held=0.;
        for(const auto& face:faces)held+=face.flux(level);
        for(const auto& c:boxes){
            const double rest=level-down.x*c.center.x-down.y*c.center.y;
            held+=c.volume()*tank_level_at(down,c.half,down*rest);
        }
        return saturate(held/total);
    }
};
}

double body_fuel_fraction(std::span<const FuelCell> cells,Vec down,double level){
    return LiquidSection(cells,down).fraction(level);
}

double body_fuel_level(std::span<const FuelCell> cells,Vec down,double fill){
    if(cells.empty() || down.squared()<1.e-12)return 0.;
    const LiquidSection section(cells,down);
    double low=section.low,high=section.high;
    if(fill>=1.)return low;
    if(fill<=0.)return high;
    for(int step=0;step<19;++step){
        const double mid=.5*(low+high);
        if(section.fraction(mid)>fill)low=mid;
        else high=mid;
    }
    return .5*(low+high);
}

double WetPanel::level(int side,Vec down,double fraction) const{
    if(!side)down.x=-down.x;
    return body_fuel_level({&wall,1},down,fraction);
}

namespace {
void discharge(TankFeed& tank,const DamageEffects& damage,int index,const FuelTanks& layout,Vec center,Vec half,
               double fuel,double capacity){
    tank.vent_m2=0.;
    tank.outflow_kg_s=0.;
    tank.exit_point=center;
    if(damage.apertures.empty())return;
    const auto cells=layout.cells();
    const double g=tank.apparent.length();
    const auto down=g>1.e-5?tank.apparent/g:Vec{};
    Vec centroid{};
    double level=0.;
    bool sampled=false;
    std::optional<double> joined;
    std::vector<std::optional<double>> levels;
    for(const auto& cut:damage.apertures){
        if(cut.tank!=index || cut.area_m2<=0.)continue;
        tank.vent_m2+=cut.area_m2;
        if(fuel<=0. || capacity<=0.)continue;
        const bool compartment=cut.bay_half.y>0.;
        CellCharge* local=nullptr;
        const int zone=tank.body.plan?tank.body.plan->zone(cut.chamber):cut.chamber;
        if(zone>=0 && std::size_t(zone)<tank.charges.size())
            local=&tank.charges[zone];
        else if(cut.wing_bay>=0 && index==2 && tank.body.plan &&
                tank.charges.size()>std::size_t(tank.body.plan->count))
            local=&tank.charges.back();
        if(local && local->mobile_kg()<=local->last_loss_kg)continue;
        WingCharge* pocket=nullptr;
        int pocket_id=-1;
        if(index<2 && (cut.panel>=0 || cut.wing_bay>=0)){
            pocket_id=tank.wing.locate(cut.panel,cut.wing_bay,cut.bay_center+cut.offset);
            if(pocket_id>=0)pocket=&tank.wing.cells[pocket_id];
            if(pocket && pocket->mobile_kg()<=pocket->leak_kg)continue;
        }
        if(!pocket && g<=1.e-5)continue;
        const double fill=local?local->mobile_fraction():saturate(fuel/capacity);
        if(!compartment && !sampled){
            level=surface_coordinate(down,half,saturate(fuel/capacity));
            sampled=true;
        }
        double head=0.;
        if(pocket){
            const auto point=cut.bay_center+cut.offset;
            double low=cut.bay_center.y-cut.bay_half.y,high=cut.bay_center.y+cut.bay_half.y;
            if(cut.panel>=0){
                const auto& panel=layout.panels()[cut.panel];
                if(!panel.vertical_cut(std::abs(point.x),point.z,low,high))continue;
            }
            if(high<=low)continue;
            head=tank.wing.breach_head(pocket_id,point,(point.y-low)/(high-low));
        }else if(cut.panel>=0 && std::size_t(cut.panel)<layout.panels().size() && cut.side>=0 && cut.side<2){
            const auto& panel=layout.panels()[cut.panel];
            const double fraction=local?fill:layout.panel_fraction(panel.auxiliary,capacity,fuel);
            if(fraction<=0.)continue;
            const double surface=panel.level(cut.side,down,fraction);
            const auto point=cut.bay_center+cut.offset;
            head=point.x*down.x+point.y*down.y+cut.offset.z*down.z-surface;
        }else if(cut.connected){
            auto* surface=&joined;
            auto vessel=cells;
            if(local && zone>=0 && tank.body.plan){
                const auto& bay=tank.body.plan->bays()[zone];
                if(levels.empty())levels.resize(tank.charges.size());
                surface=&levels[zone];
                vessel=cells.subspan(bay.first,bay.count);
            }
            if(!*surface)*surface=body_fuel_level(vessel,down,fill);
            const Vec at=cut.bay_center+cut.offset;
            head=down.x*at.x+down.y*at.y+down.z*cut.offset.z-**surface;
        }else head=down.dot(cut.offset)-(compartment?surface_coordinate(down,cut.bay_half,fill):level);
        if(head<=0.)continue;
        // Vented orifice. Effective contraction includes folded sheet.
        // The pump pressure is downstream, not the ullage pressure.
        constexpr double contraction=.54,density=fuel_density_kg_m3;
        double flow=contraction*density*cut.area_m2*std::sqrt(2.*gravity*(pocket?head:g*head));
        if(local){
            flow=std::min(flow,(local->mobile_kg()-local->last_loss_kg)/fixed_dt);
            local->last_loss_kg+=flow*fixed_dt;
        }else if(pocket){
            flow=std::min(flow,(pocket->mobile_kg()-pocket->leak_kg)/fixed_dt);
            pocket->leak_kg+=flow*fixed_dt;
        }
        tank.outflow_kg_s+=flow;
        centroid+=(cut.offset+(compartment?cut.bay_center-center:Vec{}))*flow;
    }
    if(tank.outflow_kg_s>0.)tank.exit_point+=centroid/tank.outflow_kg_s;
    tank.outflow_kg_s=std::min(tank.outflow_kg_s,fuel/fixed_dt);
}
} // namespace

void Systems::settle_fuel(FlightState& f,Dynamics* live){
    auto& centre=state_.tanks[2];
    const bool paired=centre.body.plan && centre.body.plan->proportioned();
    for(int side=0;side<2;++side){
        auto& tank=state_.tanks[side];
        auto& wing=tank.wing;
        if(!wing.plan)continue;
        for(auto& p:wing.pumps)p.rate_kg_s=0.;
        for(int e=0;e<spec_.engine_count && !paired;++e)if(spec_.shared_wing_feed(e) || side==e%2){
            const double burn=std::max(0.,f.engines[e].fuel_kg_h/3600.);
            wing.request(e,burn+state_.engines[e].line_loss_kg_s);
        }
        wing.settle(f.tanks_kg[side]);
        tank.collector=wing.trapped_kg;
        tank.last_kg=f.tanks_kg[side];
    }
    if(centre.body.plan){
        centre.settle(f.tanks_kg[2]);
        if(paired)replenish(f,live);
        else if(centre.body.transfer_drive>0.)empty_pack(f,live);
        centre.last_kg=f.tanks_kg[2];
        state_.controls.fuel_shift=centre.moment();
    }
}

void Systems::fuel_network(const FlightState& f,const Commands& in,const DamageEffects& damage){
    const Vec omega{f.q_rad_s,-f.r_rad_s,-f.p_rad_s};
    const Vec load{f.acceleration.x,gravity*(f.wow?std::max(.65,f.nz):f.nz),f.acceleration.z};
    const auto& tanks=f.tanks_kg;
    const bool aggregate_only=f.fuel_kg>0. && tanks[0]+tanks[1]+tanks[2]<1.e-6;
    auto& supply=state_.feed;
    const auto& layout=fuel_tanks(spec_);
    const auto* mains=wing_plan(spec_.id);
    const bool pack=mains && mains->pack_inlet>=0;
    const auto spread=fuel_load(spec_,f.fuel_kg);
    for(int i=0;i<3;++i){
        auto& tank=state_.tanks[i];
        const auto& store=layout.tank[i];
        const double capacity=spec_.fuel_capacity_kg*store.share;
        const double fuel=aggregate_only?spread[i]:tanks[i];
        // The installed box is the bay around the pump. The acceleration
        // that moves the fuel belongs to the mass centre of the tank.
        const Vec center=store.pump,half=store.bay;
        const auto mass=store.center+(i==2?state_.controls.fuel_shift:layout.wing_shift(i,capacity,fuel));
        const Vec local=-(load+f.angular_accel.cross(mass)+omega.cross(omega.cross(mass)))/gravity;
        // Baffles delay migration. No change of Euler angle alone can
        // uncover a port during a coordinated positive-g roll.
        if(i==2){
            // Lag the surface direction but never retain hydrostatic
            // head when the measured specific force vanishes.
            auto& axis=tank.body.relaxed;
            axis+=(local-axis)*(-std::expm1(-fixed_dt*3.3));
            tank.apparent=axis.normalized()*local.length();
        }else tank.apparent+=(local-tank.apparent)*(-std::expm1(-fixed_dt*4.6));
        double driven=0.;
        for(int e=0;e<spec_.engine_count;++e)
            if(i==2 || e%2==i || spec_.shared_wing_feed(e))
                driven=std::max(driven,saturate((f.engines[e].n2-9.)/33.)*unit(damage.engine_health[e]));
        const double electric=state_.powered?1.:0.;
        const double pump=std::max(electric,driven*.91)*damage.fuel_path[i];
        if(i==2 && capacity>0.){
            tank.inventory(layout,capacity,fuel);
            const bool paired=tank.body.plan->proportioned();
            double boost=paired?electric*unit(state_.bus_volts/28.)*damage.fuel_path[i]:pump;
            if(pack){
                // Ventral pack: an AC pump assisted by the regulated
                // ullage pressure. Bleed alone permits a reduced flow.
                const double pressure=(state_.generator?240000.:0.)+mains->pack_pa*driven*driven;
                boost=std::sqrt(pressure/240000.)*damage.fuel_path[i];
            }
            tank.body.hydraulic=paired?unit(state_.hydraulic[0]):0.;
            tank.body.transfer_drive=paired || pack?boost:0.;
            const double g=local.length();
            double inlet=0.;
            const auto bays=tank.body.plan->bays();
            for(const auto& bay:bays)if(!bay.outlets)
                inlet+=std::numbers::pi*bay.radius_m*bay.radius_m;
            const double rate=.66*inlet*std::sqrt(2.*fuel_density_kg_m3*240000.)*boost;
            tank.transfer(layout,g>1.e-5?rate:0.,damage.transfer_health);
            if(pack && g>1.e-5){
                // The pack float is in the centre compartment. Fuel
                // trapped in either end, or already in the riser, cannot
                // lift it. Approximate its height by the inlet centre.
                tank.body.pack_low=std::none_of(tank.charges.begin(),tank.charges.end(),
                    [](const CellCharge& c){return !c.outlets && c.immersion>=.5;});
            }
            double demand=0.;
            for(int e=0;e<spec_.engine_count && !pack;++e)
                demand+=std::max(0.,f.engines[e].fuel_kg_h/3600.)+state_.engines[e].line_loss_kg_s;
            tank.boost(boost,driven,demand,f.static_pressure_pa,damage.fuel_path[i]);
            state_.controls.fuel_shift=tank.moment();
            state_.controls.fuel_measured=true;
        }else if(i<2 && capacity>0.){
            tank.wing.fill(layout,capacity,fuel);
            const double bus=state_.powered?unit(state_.bus_volts/28.)*damage.fuel_path[i]:0.;
            if(pack){
                const double rest=aggregate_only?spread[2]:tanks[2];
                const auto& pack_line=state_.tanks[2].body;
                const bool low=pack_line.primed?pack_line.pack_low:rest<=0.;
                tank.wing.pack_access=unit(damage.fuel_path[i]);
                tank.wing.flap_drive=low?driven*tank.wing.pack_access:0.;
            }
            tank.wing.shaft_drive=driven*damage.fuel_path[i];
            tank.wing.step(layout,i,-load/gravity,pump,fixed_dt,omega,f.angular_accel,bus);
            state_.controls.wing_fuel_shift[i]=tank.wing.shift;
        }
        discharge(tank,damage,i,layout,center,half,fuel,capacity);
        state_.controls.leak_kg_s[i]=std::clamp(tank.outflow_kg_s+damage.leak_kg_s[i],0.,std::max(0.,fuel/fixed_dt));
        // The previous sample may have used a different integration
        // interval. Retain its true mass debit, not a rate at the new dt.
        tank.last_loss_kg=state_.controls.leak_kg_s[i]*fixed_dt;
        if(i<2){
            tank.last_kg=fuel;
            tank.collector=tank.wing.trapped_kg;
            tank.pressure=tank.wet=0.;
            tank.ports={};
            tank.open=false;
            if(tank.wing.plan)for(int j=0;j<tank.wing.plan->ports;++j){
                const auto& branch=tank.wing.pumps[j];
                if(j<2)tank.ports[j]=branch.wet;
                tank.wet=std::max(tank.wet,branch.wet);
                tank.pressure=std::max(tank.pressure,branch.pressure);
                tank.open|=branch.open;
            }
            state_.controls.tank_priority[i]=tank.open?store.order:0;
            continue;
        }
        tank.last_kg=fuel;
        if(capacity<=0.){tank.open=false;tank.pressure=tank.wet=tank.collector=0.;}
        state_.controls.tank_priority[i]=tank.open?store.order:0;
    }
    const auto* plan=state_.tanks[2].body.plan;
    const bool paired=plan && plan->proportioned();
    if(paired){
        // Separate wing transfer lines end at the fuselage storage tanks.
        // Only the two reservoirs have connections to the engine header.
        state_.controls.tank_priority[0]=state_.controls.tank_priority[1]=0;
    }else if(pack){
        state_.controls.tank_priority[2]=0;
    }else if(layout.tank[2].hold>0.){
        // The body feeds first above the changeover, then holds the
        // equivalent of one feed bay while the wings are available.
        const double retained=spec_.fuel_capacity_kg*layout.tank[2].share*layout.tank[2].hold;
        // Filling and the FDM's pound round-trip can straddle the same
        // float level by a few ulps. Equality belongs to wing draw.
        const double high_side=(aggregate_only?spread[2]:tanks[2])-retained;
        const bool high=high_side>32.*std::numeric_limits<double>::epsilon()*spec_.fuel_capacity_kg;
        for(int i=0;i<3;++i)if(state_.tanks[i].open)
            state_.controls.tank_priority[i]=((i==2)==high)?1:2;
    }
    state_.service_loss_kg_s.fill(0.);
    std::array<double,3> remaining{};
    for(int i=0;i<3;++i){
        const double mass=aggregate_only?spread[i]:tanks[i];
        remaining[i]=std::max(0.,mass/fixed_dt-state_.controls.leak_kg_s[i]);
        if(i==2)remaining[i]=std::min(remaining[i],state_.tanks[i].body.available_kg/fixed_dt);
    }
    for(int i=0;i<spec_.engine_count;i++){
        const auto& left=state_.tanks[i%2];
        const auto& common=state_.tanks[2];
        double pressure=common.open && !pack?common.pressure:0.;
        const bool shared=spec_.shared_wing_feed(i);
        if(!paired){
            pressure=std::max(pressure,left.wing.pressure(i));
            if(shared)pressure=std::max(pressure,state_.tanks[1].wing.pressure(i));
        }
        const double flow=std::max(0.,f.engines[i].fuel_kg_h/3600.);
        constexpr double line_pa=240000.;
        const double section=delivery_area_[i];
        const auto& path=damage.engine_connection[i];
        auto& lost=state_.engines[i].line_loss_kg_s;
        lost=0.;
        if(path.opening_m2>0. && pressure>0.){
            // Orifice upstream of the engine stopcock. The old branch
            // cannot draw after the supply has been isolated or emptied.
            constexpr double coefficient=.66;
            double demand=coefficient*std::min(section,path.opening_m2)*std::sqrt(2.*fuel_density_kg_m3*pressure*line_pa);
            for(int order=1;order<=3 && demand>0.;++order){
                for(int j:{2,i%2,1-i%2}){
                    if(j<2 && !shared && j!=i%2)continue;
                    if(state_.controls.tank_priority[j]!=order)continue;
                    const double out=std::min(remaining[j],demand);
                    state_.service_loss_kg_s[j]+=out;
                    remaining[j]-=out;
                    demand-=out;
                    lost+=out;
                }
            }
        }
        if(!paired){
            state_.tanks[i%2].wing.request(i,flow+lost);
            if(shared)state_.tanks[1].wing.request(i,flow+lost);
        }
        // Use the velocity head in the same bore that can rupture.
        const double speed=section>0.?(flow+lost)/(fuel_density_kg_m3*section):0.;
        supply[i]=saturate(pressure-.5*fuel_density_kg_m3*speed*speed/line_pa)*unit(path.delivery);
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
    // The handle can remain at full travel on a detached flight deck.
    // Local fuel metering loses that demand with its linkage. The fitted
    // spring/damper relaxes towards idle. A mechanically driven regulator
    // can still maintain idle if the supply remains pressurised.
    const auto& path=damage.engine_connection[i];
    const double control=unit(path.control);
    plant.metering=control>=1.?lever:std::lerp(plant.metering,control*lever,-std::expm1(-5.8*fixed_dt));
    const bool fuel=state_.feed[i]>.083 || (plant.stage==off && !state_.powered &&
                                            path.delivery>.083 && flight.fuel_kg>.001);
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
        const double wet = can_augment ? unit((plant.metering-military_detent)/(1.-military_detent)) : 0;
        plant.augmentation=turbine.augment_fraction;
        const double dry = unit(plant.metering/military_detent);
        cmd.power = (dry + (dry>=.999 ? wet : 0)) * std::sqrt(health)*unit(state_.feed[i]/.68);
        return;
    } else if (turbine.running && plant.stage==ignition) {
        enter(plant, running);
        cmd.cutoff = false;
    } else if (!state_.powered || !in.battery || control<.12) {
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
        if (plant.time>60) { // the slowest type, a J47, needs about 50 s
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
    const double x = norm(in.stick.roll), rudder = norm(in.stick.yaw);
    double y = norm(in.stick.pitch);
    // The weight switches sit in the landing gear and tell the laws that they
    // fly. A belly on the ground leaves them open. No speed enters, a light
    // wing still flies at 40 m/s. A hull on the water is carried as well, and
    // a trim that seeks a load there would wind up.
    const bool airborne = !f.on_gear && !in.afloat;
    // Direct control and the two lightest helpers fly the aircraft through
    // its own linkage, feel unit and computers. The stronger helpers and the
    // computer pilots are a law of their own on top of the actuators.
    auto& path=state_.control_path;
    path={};
    const bool own=!in.bare && (!in.assist || in.augmentation_law==3 || in.augmentation_law==4);
    const bool wired=kit_.path==ControlPath::wire;
    const bool computer=own && airborne && kit_.path!=ControlPath::mechanical && state_.powered && (wired || in.augmentation);
    const bool harder=in.overrule && kit_.overrule!=Overrule::none;
    path.computing=computer;
    path.dead=own && airborne && wired && !state_.powered;
    path.overruled=harder;
    a.overrule=harder;
    if(own && !wired){
        // The same hand and feel unit on the ground and in the air.
        grip_=follow(grip_,wish_,y,fixed_dt,hand_lag_s);
        wish_=y;
        y=grip_;
        path.column=move_column(kit_,gain_,y,f.cas_mps,f.qbar_pa,f.alpha_deg,f.q_rad_s,harder);
        y=path.column.output;
    }else wish_=grip_=path.column.position=path.column.output=y;
    const double grip=path.column.position;
    // Pilot and augmentation commands act on surfaces, never on attitude.
    double pitch = y, roll = x, yaw = rudder;
    bool limit_g=in.limit_g;
    double max_g=in.max_g,min_g=in.min_g,dt=fixed_dt;
    bool due=true;
    if(computer){
        // The stick asks for a load factor. Its travel ends at the limit of
        // the computer, or for a CAS without one at the limit load.
        const bool flaps=kit_.flap_g>0. && a.flaps>.05;
        limit_g=true;
        max_g=wired?(harder?kit_.overruled_g:flaps?kit_.flap_g:kit_.most_g):spec_.limit_g;
        min_g=wired?(flaps?0.:kit_.least_g):-spec_.push_limit();
        path.most_g=wired?max_g:0.;
        if(kit_.frame_hz>0.){
            // A digital computer reads its sensors and moves its outputs
            // once per cycle, whatever the step of the simulation.
            frame_clock_-=fixed_dt;
            due=frame_clock_<=1.e-9;
            if(due){
                dt=std::max(1./kit_.frame_hz,fixed_dt);
                frame_clock_+=dt;
            }
        }
        // A digital computer holds the sample it took. Others follow the grip.
        if(due)demand_=follow(demand_,kit_.frame_hz>0.?grip:held_grip_,grip,dt,kit_.prefilter_s);
        y=demand_;
    }else{frame_clock_=0.;demand_=grip;}
    held_grip_=grip;
    // Pitch inertia against the moment the air can supply. A large value
    // means a slow answer in pitch.
    const double pitch_scale=f.pitch_response_s2(spec_);
    // The computers of an airliner. They fly for the crew of the simulator
    // too, which holds the same side stick.
    const auto& law=kit_.lateral;
    const bool governed=law.rate>0. && !in.bare && state_.powered;
    LateralControl::Air air;
    if(governed && (!computer || due)){
        if(!lateral_started_){lateral_.reset(airborne);lateral_started_=true;}
        const double tilt=std::clamp(f.pitch_deg,-65.,65.)*rad,bank=f.roll_deg*rad,speed=std::max(45.,f.tas_mps);
        air={f.roll_deg,f.pitch_deg,f.alpha_deg,f.cas_mps,f.tas_mps,f.mach,
             f.p_rad_s+std::tan(tilt)*(f.q_rad_s*std::sin(bank)+f.r_rad_s*std::cos(bank)),f.p_rad_s,f.r_rad_s,
             f.qbar_pa*spec_.area_m2*spec_.span_m*spec_.roll_power/std::max(1.,f.inertia_kg_m2[0]),
             .37*spec_.span_m/(2.*speed*spec_.roll_power),
             airborne,spec_.critical_aoa_deg-f.alpha_deg<3.,state_.generator,a.flaps};
        lateral_.watch(law,air,dt);
    }
    path.degraded=governed && lateral_.direct();
    path.roll_rate=governed && !path.degraded?law.rate*lateral_.flight():0.;
    // Everything that still moves is used to come out of an upset.
    a.roll_direct=path.degraded && !lateral_.upset();
    const bool plain_elevator=computer && path.degraded && law.gear_direct && in.gear_down;
    if (path.dead) {
        // The servo valves centre without a signal. The stabilizer keeps its
        // setting. Some airliners keep cables to the rudder.
        pitch=pitch_integral_;roll=0.;
        if(!kit_.cables)yaw=0.;
        roll_hold_=rudder_compensation_=0.;
        pedal_coupling_=false;
    } else if (computer && !due) {
        pitch=held_[0];roll=held_[1];yaw=held_[2];
    } else if (!computer && in.assist && state_.powered && airborne && (in.augmentation_law==3 || in.augmentation_law==4)) {
        // Trim only when the pitch control has been released, never treat
        // a banked turn as a demand to level the wings.
        const double neutral=unit(1.-std::abs(y)/.12);
        if(neutral>0. && actuation>.4 && std::abs(f.roll_deg)<30. && std::abs(f.q_rad_s)<.09)
            // Trim has to stay slower than the pitching motion it follows,
            // otherwise it feeds the swing of a heavy aircraft. The load
            // from one unit of elevator grows with the dynamic pressure.
            pitch_integral_=std::clamp(pitch_integral_+neutral*fixed_dt*unit(.5/pitch_scale)*
                unit(12200./std::max(12000.,f.qbar_pa))*
                std::clamp(.036*(1.-f.nz-in.nz_gain)-.13*f.q_rad_s,-.019,.019),-.175,.205);
        pitch+=pitch_integral_;
        if(in.augmentation_law==4){
            pitch-=std::clamp(std::max(.29,.29*std::min(pitch_scale/.5,8.))*f.q_rad_s,-.16,.16);
            yaw-=std::clamp(.22*f.r_rad_s,-.12,.12);
            roll-=std::clamp(.058*f.p_rad_s,-.12,.12);
        }
        roll_hold_=rudder_compensation_=0.;
        pedal_coupling_=false;
    } else if (computer || (in.assist && state_.powered && airborne)) {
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
        double g_base = normal/9.80665*std::cos(f.pitch_deg*rad);
        // An airliner's computer carries the turn by itself up to the bank
        // that it also keeps with a released stick.
        if(computer && kit_.lateral.rate>0.)
            g_base/=std::cos(std::min(std::abs(f.roll_deg),kit_.lateral.hold)*rad);
        const double g_span_pos = std::max(1., spec_.limit_g - 1.);
        const double g_hi = limit_g ? std::max(g_base, max_g) : spec_.limit_g;
        const double g_lo = limit_g ? std::min(g_base, min_g) : -spec_.push_limit();
        const double target_g = y >= 0.
            ? g_base + y * std::max(0., g_hi - g_base)
            : g_base + y * std::max(0., g_base - g_lo);
        const double y_eff = limit_g
            ? (y >= 0. ? (target_g - g_base) / g_span_pos : (target_g - g_base) / 3.5)
            : y;
        // An airframe built for small load factors. The level hold and the
        // computer pilots fly the same law as the keyboard, and a bomber
        // needs it as much as an airliner does.
        const bool assisted_transport=spec_.limit_g<4.;
        const double horizon=assisted_transport?.40:limit_g?.135:0.;
        const double predicted=f.nz+in.nz_gain+horizon*in.nz_rate;
        const double error=std::clamp(target_g-predicted,-5.,6.);
        // Dynamic-pressure-scaled rate damping keeps the inner loop well damped
        // across low-speed approach and high-qbar dash without exciting servo lag.
        const double damp_q = std::clamp(std::sqrt(16500./std::max(12000.,f.qbar_pa)), .35, 1.0);
        // Smooth C1 AoA limiter (no hard piecewise corner driving short-period ringing).
        const double aoa_t = unit((3.0 - margin) / 6.5);
        const double aoa_push = aoa_t * aoa_t * (3. - 2. * aoa_t) * .48 * arm;
        // Map a full keyboard pull to the requested incremental normal
        // force. The same displacement at high dynamic pressure requires
        // more column force. A transport's much smaller manoeuvre range
        // cannot use fighter feed-forward. Coefficients are simulator fits.
        const double feel=assisted_transport?
            std::clamp(f.mass_kg*gravity/(std::max(1.,f.qbar_pa)*spec_.area_m2),.04,1.):1.;
        const double drive=assisted_transport?
            (.205*feel*(target_g-g_base)+.14*error)*arm:
            (y_eff*.53+.068*error)*arm;
        // The reaction time of a heavy aircraft at low dynamic head is
        // longer than that of the fighter reference. Request an opposing
        // *surface* deflection from pitch rate. The real servo limits,
        // load response and pilot-operated stabilizer remain in the loop.
        const double damping=assisted_transport?
            std::clamp(pitch_scale/1.32,1.05*damp_q,5.0):std::max(.54*damp_q,std::min(pitch_scale/1.32,5.));
        const double raw_pitch=drive+pitch_integral_-f.q_rad_s*damping-aoa_push;
        // Conditional anti-windup: freeze the integrator when saturated or rate-limited
        // in the same direction as the tracking error, or when approaching the AoA stop.
        const bool windup = (raw_pitch > .96 && error > 0.) || (raw_pitch < -.96 && error < 0.)
                         || (std::abs(a.pitch - raw_pitch) > .20 && (raw_pitch - a.pitch) * error > 0.)
                         || (limit_g && y >= 0. && error > 0. && f.nz > max_g - .05);
        if (actuation>.4 && margin>2. && !windup && !plain_elevator) {
            // A low thrust line can require more sustained elevator
            // than the old fighter integrator range. Do not consume the
            // remaining column authority, or trim against a manual setting.
            const double integral=assisted_transport?.425:.175;
            const double trim_rate=assisted_transport?.245:.15;
            pitch_integral_ = std::clamp(pitch_integral_+error*trim_rate*dt,
                                        -integral,assisted_transport?integral:.205);
        }
        pitch=plain_elevator?y+pitch_integral_:drive+pitch_integral_-f.q_rad_s*damping-aoa_push;
        // Schedule rudder authority with dynamic pressure. The pedals keep
        // their full low-speed travel, including steering on the runway.
        const double authority=.186+.814/(1.+std::max(0.,f.qbar_pa)/4580.);
        const double swing=.56*damp_q;
        yaw = rudder*arm*authority - swing*(f.r_rad_s - 9.81*std::sin(f.roll_deg*rad)/std::max(1.,f.tas_mps))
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
        rudder_compensation_=approach(rudder_compensation_,commanded*ff,.83*dt/fixed_dt);
        // The same rate gyro senses an uncommanded bank in a cross-gust.
        // Capture the current bank at neutral stick, not a wings-level
        // attitude. Pilot roll and manual trim both release this loop.
        const double manual=std::abs(x)+std::abs(in.aileron_trim);
        const double neutral=unit(1.-manual/.055);
        const double hold=std::max(commanded,in.steering?0.:.25*neutral);
        if(hold>.1 && actuation>.52 && dmg.aero.roll>.76) {
            const double tilt=std::clamp(f.pitch_deg,-65.,65.)*rad;
            const double bank_rate=f.p_rad_s+std::tan(tilt)*
                (f.q_rad_s*std::sin(f.roll_deg*rad)+f.r_rad_s*std::cos(f.roll_deg*rad));
            roll_hold_=std::clamp(roll_hold_-hold*bank_rate*1.06*dt,-.214,.214);
        } else roll_hold_=approach(roll_hold_,0.,.088*dt/fixed_dt);
        // The damper opposes roll that nobody asked for. Against a held
        // stick it would take back part of the commanded aileron.
        roll = x*arm - (.115*damp_q)*(1.-std::abs(x))*f.p_rad_s+rudder_compensation_+roll_hold_;
        if(computer && !wired){
            // The CAS adds to the linkage through a series servo of limited
            // stroke. The slow trim of the linkage itself has full travel.
            const double base=path.column.output+pitch_integral_;
            pitch=base+std::clamp(pitch-base,-kit_.authority,kit_.authority);
            roll=x+std::clamp(roll-x,-kit_.authority,kit_.authority);
            yaw=rudder+std::clamp(yaw-rudder,-kit_.authority,kit_.authority);
        }
        if(governed){
            roll=lateral_.roll(law,air,x,dt);
            yaw=rudder*arm*authority+lateral_.yaw(law,air,swing,
                swing*9.81*std::sin(f.roll_deg*rad)/std::max(1.,f.tas_mps)+.026*f.beta_deg,dt);
            roll_hold_=rudder_compensation_=0.;
        }
        if(computer)held_={pitch,roll,yaw};
    } else {
        // Keep the trim that was established at handover. Switching to
        // stick/gyro must not introduce a spurious nose-down transient.
        if(airborne)pitch+=pitch_integral_;
        else pitch_integral_ = approach(pitch_integral_,0,.28);
        rudder_compensation_=roll_hold_=0.;pedal_coupling_=false;
        // After the touch the law hands the surfaces back to the stick.
        if(governed)roll=lateral_.roll(law,air,x,dt);
        if (in.assist && f.on_gear) {
            // Dampen rapid rotation while the main gear still carries weight.
            pitch -= .78*f.q_rad_s;
        }
    }
    if(own && kit_.damped && in.augmentation && state_.powered && in.augmentation_law!=4){
        // Rate gyros of the pitch and yaw dampers, with their small servos.
        pitch-=std::clamp(.29*f.q_rad_s,-.1,.1);
        yaw-=std::clamp(.22*f.r_rad_s,-.1,.1);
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
    const bool adjustable=spec_.id=="B737-800";
    state_.column={norm(x+trim.x),norm(grip+(adjustable?0.:trim.y)),norm(rudder+trim.z)};
    if(adjustable){
        const double target=-setting.y*tail_.travel;
        const double drive=state_.powered?unit((state_.bus_volts-16.)/12.):0.;
        // Screw jack. A stick movement cannot back-drive the trim gearbox.
        // The common trim bearing moves both halves. Travel is metered
        // by available voltage and reduced at high aerodynamic load.
        const double rate=(a.flaps>.02?.0078:.0041)*drive*arm;
        state_.trim_incidence=approach(state_.trim_incidence,target,rate);
        state_.trim=pitch_integral_-SystemsState::stabilizer_gain*state_.trim_incidence/tail_.travel;
    }else{
        state_.trim=trim.y+pitch_integral_;
        pitch+=trim.y;
    }
    // Metered control reversion with both hydraulic systems down.
    a.roll = approach(a.roll,norm(roll + trim.x + dmg.roll_jam), 4.25*actuation+.033);
    a.pitch = approach(a.pitch,norm(pitch + dmg.pitch_jam), 3.4*actuation+.028);
    // Steering follows rolling speed, not airspeed. A stationary aircraft
    // in a headwind retains full travel. The centring cam aligns the fork
    // when the nose strut is unloaded or begins retraction.
    const auto& nose=f.wheels[0];
    const double road_speed=std::hypot(f.north_mps,f.east_mps);
    const bool grounded=nose.down && nose.load_n>0. && in.gear_down && a.gear>.99;
    double travel=unit(1.1-road_speed/62.);
    if(grounded && f.mass_kg>0. && road_speed>0. && spec_.leg_count==3){
        // A rolling wheel cannot follow a curve tighter than the loaded
        // tyres can sustain. Reserve the force already used for braking
        // at each main contact. Unassisted rudder input stays independent.
        const auto* nose_leg=gear_leg(spec_.id,0);
        const double lock=nose_leg && nose_leg->support.active()?nose_leg->support.steer:31.*rad;
        const double wheelbase=spec_.main_x_m-spec_.nose_x_m;
        if(lock>0. && wheelbase>0.){
            double lateral=0.;
            for(int i=0;i<spec_.leg_count;++i){
                const int brake=brake_channel(spec_,i);
                const double effort=brake<0?0.:unit(std::max(a.brake,a.pedal[brake]));
                lateral+=.83*f.wheels[i].load_n*std::sqrt(1.-effort*effort);
            }
            const double angle=std::atan2(wheelbase*lateral,f.mass_kg*road_speed*road_speed);
            travel=std::min(travel,angle/lock);
            if(in.assist && state_.powered){
                // On the runway the pedals request a turn. Use the
                // measured yaw rate to damp lateral overshoot through
                // the existing rudder servo while the nose is loaded.
                const double turn=rudder*lateral/f.mass_kg;
                yaw=norm((turn-road_speed*f.r_rad_s)/gravity);
            }
        }
    }
    const double demand=grounded?rudder*travel:0.;
    a.yaw=approach(a.yaw,norm(yaw+trim.z),2.9*actuation+.03);
    a.steer=approach(a.steer,demand,grounded?2.8*actuation:3.6);
    const double gear_drive=unit((gear_pressure()-uplock_pressure)/.66);
    const double effectiveness=.2+.8*gear_drive;
    const double pressure_demand=in.runup && f.wow ? 1. : unit(in.brake);
    a.brake = approach(a.brake,in.parking?1.:pressure_demand*effectiveness,6.);
    for(int side=0;side<2;++side)
        a.pedal[side]=approach(a.pedal[side],unit(in.pedal[side])*effectiveness,7.6);
    // Some types retract the flaps by themselves above a certain speed.
    a.flaps = approach(a.flaps,unit(in.flaps)*permitted_flaps(spec_,f.cas_mps),actuation/4.2);
    const double utility=gear_pressure();
    brake_flow_=0.;
    if(spoilers(spec_.id).brakes()){
        // Wing panels. The lever only sets the demand, the hinge solver in
        // the wing section moves each panel against its own air load.
        a.speed_brake=unit(in.speed_brake);
    }else{
        double demand=unit(in.speed_brake);
        // MiG-29: the brake relay drops out with the gear selected down or
        // with the booster circuit below 10 MPa (GAF T.O. 1F-MIG29-1).
        if(spec_.id=="MiG-29A" && (in.gear_down || state_.hydraulic[1]<10./21.))demand=0.;
        const auto panel=airbrake_jack(spec_);
        const double pump=rated_pump_l_s*hydraulic_scale(spec_)*(spec_.id=="MiG-29A"?1.:2.);
        const double before=a.speed_brake;
        a.speed_brake=open_jack(before,demand,panel.free_rate(pump),utility,panel.load(before,f.qbar_pa));
        brake_flow_=panel.litres()*std::abs(a.speed_brake-before)/fixed_dt;
    }

    // The selector valve and its two real interlocks: the weight switch
    // keeps the lever down on the ground, and the uplocks open only with
    // pressure. How far and how fast each leg moves is left to its jack.
    state_.gear_lock = GearLock::none;
    const double requested = in.gear_down ? 1. : 0.;
    if (requested<state_.gear_selected && a.gear>=1. && (f.wow || f.agl_m<spec_.gear_height_m+.75)) {
        state_.gear_lock = GearLock::wheels;
    } else {
        state_.gear_selected = requested;
        if (a.gear!=requested && utility<uplock_pressure)state_.gear_lock = GearLock::pressure;
    }
    // Without an airframe that reports its legs, an unloaded jack stands in.
    if (leg_flow_<0. && (a.gear>0. || utility>=uplock_pressure)) {
        const double friction=state_.gear_selected>a.gear?seal_friction:-seal_friction;
        a.gear=state_.gear_least=jack(a.gear,state_.gear_selected,wheel_speed/2.1,utility,friction);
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

double Systems::gear_pressure() const noexcept{
    // The MiG's gear cylinders are charged to the main circuit below.
    return spec_.id=="MiG-29A"?state_.hydraulic[0]:std::max(state_.hydraulic[0],state_.hydraulic[1]);
}

void Systems::hydraulics(const DamageEffects& damage,std::array<double,2> rpm){
    const bool common=spec_.id=="MiG-29A";
    const double lower=std::min(rpm[0],rpm[1]);
    if(common)rpm.fill(std::max(rpm[0],rpm[1]));
    if(spec_.engine_count==1)rpm[1]=rpm[0];
    const bool backup=!service_cart_ && common && lower>=85. && state_.hydraulic[0]<10./21. &&
        state_.hydraulic[1]<10./21. && state_.feed[0]>.5 && state_.feed[1]>.5;
    auto& ctrl=state_.controls;
    const Accumulator accumulator(spec_);
    const double scale=accumulator.scale;
    const double utility=(leg_flow_>=0.?leg_flow_:1.9*scale*std::abs(ctrl.gear-last_gear_)/fixed_dt)+brake_flow_;
    const double brakes=std::max(0.,ctrl.brake-last_brake_)/fixed_dt;
    last_gear_=ctrl.gear;last_brake_=ctrl.brake;
    std::array<double,3> axes{ctrl.roll,ctrl.pitch,ctrl.yaw};
    double stroke=0.;
    for(int i=0;i<3;++i)stroke+=std::abs(axes[i]-last_axes_[i])/fixed_dt;
    last_axes_=axes;
    const double flight_flow=actuator_flow_>=0.?actuator_flow_:.089*stroke;
    actuator_flow_=leg_flow_=-1.;
    // The shuttle shares control-cylinder displacement between active
    // supplies. A depressurised line cannot do half the work for free.
    const double p0=state_.hydraulic[0],p1=state_.hydraulic[1];
    const double left=p0+p1>1.e-9?p0/(p0+p1):.5;
    auto& balance=state_.hydraulics;
    for(int i=0;i<2;++i){
        const double health=unit(damage.hydro_health[i]);
        double& pressure=state_.hydraulic[i];
        const double before=state_.reserve_l[i];
        const double share=i==0?left:1.-left;
        const double cycle=common?(i==0?1.:0.):share;
        const double work=scale*(share*std::max(0.,flight_flow)+cycle*.065*brakes)+cycle*utility;
        // A stalled accessory drive supplies nothing. A windmilling rotor
        // can still turn the pump, with poor low-speed volumetric efficiency.
        const double speed=std::clamp(rpm[i]/60.,0.,1.32);
        // The stand disconnects the accessory drive and connects a
        // regulated external pump to each circuit. Model the cart at
        // nominal pump flow. It still draws from the finite reservoir
        // and supplies only what the regulator and actuators admit.
        const double volume=service_cart_?rated_pump_l_s*scale*health:
            rated_pump_l_s*scale*speed*unit((rpm[i]-6.)/19.)*health;
        const double emergency=(backup && i==1)?.12*scale*health:0.;
        const double leak=scale*(.0048*pressure+1.65*(1.-health)*std::sqrt(pressure));
        // Internal bypass returns to the reservoir. Only an actual
        // opening expels liquid. The pump can draw the reservoir, never
        // the volume currently compressed in the accumulator.
        constexpr double density=850.,cd=.62;
        constexpr double regulator_pa=Accumulator::full_j_per_l*1000.;
        balance.opening_m2[i]=std::max(0.,damage.hydraulic_opening_m2[i]);
        const double full_loss=1000.*cd*balance.opening_m2[i]*std::sqrt(2.*regulator_pa/density);
        const auto suction=std::max(0.,balance.inventory_l[i]-before)/fixed_dt;
        const double pump=std::min({volume+emergency,suction,
            work+leak+full_loss+(accumulator.capacity-before)/fixed_dt});
        const double after=accumulator.vent(before+fixed_dt*(pump-(work+leak)),fixed_dt*full_loss);
        const double next=accumulator.pressure(after);
        const double discharge=full_loss*std::sqrt(next);
        const double outlet=work+leak+discharge;
        const double stored=accumulator.energy(after,next);
        const double joules_per_litre=std::abs(after-before)>1.e-9?
            (stored-balance.stored_j[i])/(after-before):.5*(pressure+next)*Accumulator::full_j_per_l;
        const double delivered=std::clamp(pump+(before-after)/fixed_dt,0.,outlet);
        balance.leak_l_s[i]=std::min(discharge,delivered);
        balance.leak_w[i]=balance.leak_l_s[i]*joules_per_litre;
        balance.inventory_l[i]=std::max(after,balance.inventory_l[i]-fixed_dt*balance.leak_l_s[i]);
        balance.return_l_s[i]=std::min(leak+discharge,delivered);
        balance.actuator_l_s[i]=delivered-balance.return_l_s[i];
        balance.unmet_l_s[i]=std::max(0.,work-balance.actuator_l_s[i]);
        balance.stored_j[i]=stored;
        balance.pump_w[i]=pump*joules_per_litre;
        balance.return_w[i]=balance.return_l_s[i]*joules_per_litre;
        balance.actuator_w[i]=balance.actuator_l_s[i]*joules_per_litre;
        pressure=next;
        state_.reserve_l[i]=after;
        state_.pump_l_s[i]=pump;
        state_.outlet_l_s[i]=delivered;
    }
}

void Systems::electrical(const Commands& in,const DamageEffects& damage,double amps,bool starting){
    // Equivalent DC network. The generators regulate a common terminal
    // up to their available current. The switched battery can contribute
    // or absorb current on that terminal. A damaged feeder lies downstream.
    constexpr double regulated=28.;
    state_.trim_motor_a=spec_.id=="B737-800" &&
        std::abs(norm(in.elevator_trim)*tail_.travel+state_.trim_incidence)>1.e-7?5.5:0.;
    const double load=7.5+state_.trim_motor_a+(starting?68.:0.)+(in.light_load?6.5:0.)+(in.ventilation?2.4:0.)
        +(in.radar_load?17.5:0.)+(in.infrared_load?4.6:0.)+2.4*spec_.engine_count+in.glazing_amps+state_.lamp_amps;
    const double device_r=regulated/load;
    const double health=unit(damage.distribution);
    const double feeder_r=.25*(1.-health)/std::max(health,1.e-9)
        +device_r*state_.surge_heat_j/(95.+18.*spec_.engine_count);
    constexpr double fault_r=.025;
    const double conductance=health>0.?1./(feeder_r+(damage.bus_short?fault_r:device_r)):0.;
    state_.surge_heat_j*=std::exp(-fixed_dt/.091);

    // Integrate the linear battery voltage at the midpoint of this step.
    // The current limit also respects the exact remaining charge/headroom.
    struct Branch {
        double charge_limit{},draw_limit{},r=1.,open_v{};
        double at(double volts) const{
            return std::clamp((open_v-volts)/r,-charge_limit,draw_limit);
        }
    };
    std::array<Branch,3> branches{};
    int count=0;
    double unloaded=0.;
    for(const auto& cell:state_.batteries){
        if(cell.capacity_ah<=0.)break;
        const double pack=in.battery?unit(damage.battery_health*damage.battery_path[count]):0.;
        auto& feed=branches[count++];
        const double capacity=3600.*cell.capacity_ah;
        const bool zinc=cell.service==BatteryService::silver_zinc;
        // A 737 standby battery joins the DC supply after loss of the normal
        // source. The dedicated APU battery has a charger but no link to
        // flight loads. Silver-zinc cells cannot be recharged in flight.
        const bool isolated=cell.service==BatteryService::apu ||
            (cell.service==BatteryService::standby && amps>=regulated*conductance);
        if(!zinc && amps>0.)feed.charge_limit=std::min(21.5*pack,(1.-cell.charge)*capacity/fixed_dt);
        if(!isolated)feed.draw_limit=std::min(155.*pack,cell.charge*capacity/fixed_dt);
        const double span=voltage_span(cell);
        feed.r=(zinc?.056:.025)/std::max(pack*pack,1.e-9)+.5*span*fixed_dt/capacity;
        feed.open_v=empty_v+span*cell.charge;
        if(feed.draw_limit>0.)unloaded=std::max(unloaded,feed.open_v);
    }
    const auto battery_at=[&](double volts){
        double sum=0.;
        for(int i=0;i<count;++i)sum+=branches[i].at(volts);
        return sum;
    };
    double terminal=regulated;
    if(amps==0. && (conductance==0. || unloaded==0.))terminal=unloaded;
    else if(terminal*conductance-battery_at(terminal)>amps){
        if(count==1 && conductance>0.){
            const auto& feed=branches[0];
            terminal=(feed.open_v+feed.r*amps)/(1.+feed.r*conductance);
            terminal=(amps+feed.at(terminal))/conductance;
        }else{
            // Monotone Kirchhoff residual also covers differently charged
            // batteries hitting their current or charge limits separately.
            double low=0.,high=regulated;
            for(int n=0;n<48;++n){
                const double v=.5*(low+high);
                if(v*conductance>amps+battery_at(v))high=v;
                else low=v;
            }
            terminal=.5*(low+high);
        }
    }
    auto& balance=state_.electrical;
    balance.stored_j=balance.cell_heat_w=0.;
    double total=0.,held=0.,battery=0.;
    for(int i=0;i<count;++i){
        auto& cell=state_.batteries[i];
        const double before=cell.charge;
        cell.current_a=branches[i].at(terminal);
        cell.charge=unit(before-cell.current_a*fixed_dt/(cell.capacity_ah*3600.));
        const double midpoint=empty_v+.5*voltage_span(cell)*(before+cell.charge);
        cell.heat_w=std::max(0.,(midpoint-terminal)*cell.current_a);
        cell.stored_j=stored_charge_j(cell);
        battery+=cell.current_a;
        balance.stored_j+=cell.stored_j;
        balance.cell_heat_w+=cell.heat_w;
        if(cell.service!=BatteryService::apu){
            held+=cell.charge*cell.capacity_ah;
            total+=cell.capacity_ah;
        }
    }
    const double delivered=terminal*conductance;
    const double generated=std::clamp(delivered-battery,0.,amps);
    for(auto& branch:state_.generator_load)branch*=amps>0.?generated/amps:0.;
    for(auto& source:state_.generator_current)source*=amps>0.?generated/amps:0.;
    state_.charge=total>0.?held/total:0.;
    state_.bus_volts=damage.bus_short?0.:delivered*device_r;
    state_.bus_current=damage.bus_short?0.:delivered;
    state_.generator=amps>1.;
    state_.powered=state_.bus_volts>=20;
    balance.source_v=terminal;
    balance.battery_a=battery;
    balance.fault_a=damage.bus_short?delivered:0.;
    balance.generator_w=generated*terminal;
    balance.load_w=state_.bus_volts*state_.bus_current;
    balance.feeder_heat_w=feeder_r*delivered*delivered;
    balance.fault_heat_w=fault_r*balance.fault_a*balance.fault_a;
}

void Systems::StepMeter::collect(const SystemsState& s,double dt){
    for(int i=0;i<3;++i)service_kg[i]+=s.service_loss_kg_s[i]*dt;
    for(int i=0;i<max_engines;++i)spray_kg[i]+=s.engines[i].line_loss_kg_s*dt;
    const auto& e=s.electrical;
    generator_j+=e.generator_w*dt;
    load_j+=e.load_w*dt;
    cell_heat_j+=e.cell_heat_w*dt;
    feeder_heat_j+=e.feeder_heat_w*dt;
    fault_heat_j+=e.fault_heat_w*dt;
    const auto& h=s.hydraulics;
    for(int i=0;i<2;++i){
        auto& line=circuits[i];
        line.pump_j+=h.pump_w[i]*dt;
        line.actuator_j+=h.actuator_w[i]*dt;
        line.return_j+=h.return_w[i]*dt;
        line.pumped_l+=s.pump_l_s[i]*dt;
        line.actuator_l+=h.actuator_l_s[i]*dt;
        line.return_l+=h.return_l_s[i]*dt;
        line.unmet_l+=h.unmet_l_s[i]*dt;
        line.leaked_l+=h.leak_l_s[i]*dt;
        line.leaked_j+=h.leak_w[i]*dt;
    }
    seconds+=dt;
    // An input interval can already summarize several contact solves.
    samples+=s.supply_samples;
}

void Systems::StepMeter::publish(Systems& systems)const{
    if(seconds<=0. || !samples)return;
    auto& s=systems.state_;
    s.supply_samples=samples;
    for(int i=0;i<3;++i)s.service_loss_kg_s[i]=service_kg[i]/seconds;
    for(int i=0;i<max_engines;++i)s.engines[i].line_loss_kg_s=spray_kg[i]/seconds;
    auto& e=s.electrical;
    e.generator_w=generator_j/seconds;
    e.load_w=load_j/seconds;
    e.cell_heat_w=cell_heat_j/seconds;
    e.feeder_heat_w=feeder_heat_j/seconds;
    e.fault_heat_w=fault_heat_j/seconds;
    auto& h=s.hydraulics;
    for(int i=0;i<2;++i){
        const auto& line=circuits[i];
        h.pump_w[i]=line.pump_j/seconds;
        h.actuator_w[i]=line.actuator_j/seconds;
        h.return_w[i]=line.return_j/seconds;
        s.pump_l_s[i]=line.pumped_l/seconds;
        h.actuator_l_s[i]=line.actuator_l/seconds;
        h.return_l_s[i]=line.return_l/seconds;
        h.unmet_l_s[i]=line.unmet_l/seconds;
        h.leak_l_s[i]=line.leaked_l/seconds;
        h.leak_w[i]=line.leaked_j/seconds;
        s.outlet_l_s[i]=h.actuator_l_s[i]+h.return_l_s[i];
    }
}

const Actuators& Systems::update(const FlightState& f, const Commands& in, const DamageEffects& damage) {
    state_.supply_samples=1;
    double amps=0.;
    state_.generator_load.fill(0.);
    state_.generator_drive.fill(0.);
    state_.generator_current.fill(0.);
    std::array<double,2> pumps{};
    int starter=-1;
    for (int i=0;i<spec_.engine_count;++i) {
        const auto& e=f.engines[i];
        const double drive=unit(damage.engine_health[i]);
        if(!generator_count_ && e.running){
            const double available=148.*unit((e.n2-40.)/16.)*unit(damage.generator_health[i])*drive;
            state_.generator_drive[i]=available/148.;
            state_.generator_current[i]=available;
            amps+=available;state_.generator_load[i%2]+=available;
        }
        pumps[i%2]=std::max(pumps[i%2],e.n2*drive);
        if (state_.controls.engines[i].starter && in.run[i]) starter=i;
    }
    // A common air turbine can be supplied from either side. A pod with
    // two engines may have only one generator. Each source contributes
    // to the represented low-voltage loads only once.
    for(int j=0;j<generator_count_;++j){
        const auto& source=*generators_[j];
        double speed=0.;
        for(int i=0;i<spec_.engine_count;++i)if((source.drives & (1u<<i)) && f.engines[i].running){
            const double drive=unit(damage.engine_health[i]);
            speed=std::max(speed,unit((f.engines[i].n2-40.)/16.)*drive);
        }
        state_.generator_drive[j]=speed*unit(damage.generator_health[j]);
        const double available=source.dc_ampere*state_.generator_drive[j];
        state_.generator_current[j]=available;
        amps+=available;
        state_.generator_load[source.bus]+=available;
    }
    hydraulics(damage,pumps);
    electrical(in,damage,amps,starter>=0);
    fuel_network(f,in,damage);
    // The active starter keeps ownership if the second switch is changed.
    for(int i=0; i<spec_.engine_count; ++i) {
        engine(i,f,in,damage,starter>=0 && starter!=i);
        if (state_.controls.engines[i].starter) starter=i;
        auto& gas=state_.exhaust[i];
        const auto* fit=intake::fit(spec_.id);
        const double flow=fit?state_.intake[i].throat_kg_s+state_.intake[i].door_kg_s:
            spec_.units[i].core.air_kg_s*std::max(0.,.01*f.engines[i].n1);
        const double ambient=std::max(150.,273.15+f.static_air_c);
        gas.advance(flow,ambient,fixed_dt);
        if(fit){
            state_.intake[i].exhaust_rise=gas.rise_k;
            state_.intake[i].exhaust_distortion=gas.uneven;
        }else{
            state_.controls.engines[i].inlet_factor=std::sqrt(ambient/(ambient+gas.rise_k));
        }
    }
    if(spec_.id=="MiG-29A"){
        for(int i=0;i<2;++i){
            state_.intake[i].shuttered(f,i,state_.controls.gear,state_.hydraulic[0],damage.engine_health[i],
                                       state_.engines[i],state_.controls.engines[i]);
        }
    }else if(spec_.id=="Su-15TM"){
        for(int i=0;i<2;++i){
            state_.intake[i].side_ramp(f,i,state_.hydraulic[i],damage.engine_health[i],state_.engines[i],state_.controls.engines[i]);
        }
    }else if(spec_.id=="J-8I"){
        // A fixed cone and one passive shoulder flap on each duct. The duct
        // pressure pulls the flap open.
        const auto* flap=intake::door_set(spec_.id);
        for(int i=0;i<2;++i){
            auto& inlet=state_.intake[i];
            if(state_.engines[i].blocked==Inhibit::damaged){
                // A wrecked compressor may coast but draws nothing.
                Inlet::Hinges leaf{inlet.depression,inlet.angle,inlet.rate};
                leaf.step(*flap,f.static_pressure_pa,1.,1.);
                inlet.depression=leaf.suction;inlet.angle=leaf.angle;inlet.rate=leaf.rate;
            }else inlet.breathe(*intake::fit(spec_.id),f,i,{},{},state_.engines[i],state_.controls.engines[i],flap);
            inlet.ramp=inlet.angle[0]/flap->travel;
        }
    }else if(spec_.elevons()){
        // Half cones on both cheeks, each with its own jack, ahead of one engine.
        // The schedule is a fit.
        const double target=unit((f.mach-.96)*.87);
        auto &left=state_.intake[0],&right=state_.intake[1];
        for(int side=0;side<2;++side){
            auto& inlet=state_.intake[side];
            inlet.ramp=ramp_jack(inlet.ramp,target,1.21,state_.hydraulic[side],f.qbar_pa);
        }
        const auto& duct=*intake::fit(spec_.id);
        left.breathe(duct,f,0,{0.,0.,left.ramp*duct.cone_travel_m},{0.,0.,target*duct.cone_travel_m},
                     state_.engines[0],state_.controls.engines[0],nullptr,1.,&right);
    }else if(spec_.canard && spec_.engine_count==1){
        // Upper ramp behind the splitter. The schedule is a fit: fully open at
        // rest, where the engine needs the widest throat.
        auto& inlet=state_.intake[0];
        const double ram=unit(f.qbar_pa/(f.qbar_pa+16400.));
        const auto schedule=[&](double alpha){return unit(ram*(.83+.17*std::sin(alpha*rad)));};
        const double goal=schedule(f.alpha_deg),level=schedule(0.);
        inlet.ramp=ramp_jack(inlet.ramp,goal,1.31*unit(damage.engine_health[0]),state_.hydraulic[0],f.qbar_pa);
        if(const auto* duct=intake::fit(spec_.id)){
            const double travel=duct->throat_m2.back().at;
            inlet.breathe(*duct,f,0,{0.,inlet.ramp*travel},{0.,level*travel},state_.engines[0],state_.controls.engines[0]);
        }
    }else if(spec_.id=="J-7G"){
        // The cone moves forward from Mach 1, 0.16 m for each unit of Mach. A fit.
        auto& inlet=state_.intake[0];
        const auto& duct=*intake::fit(spec_.id);
        const double target=unit((f.mach-1.)*.16/duct.cone_travel_m);
        inlet.ramp=ramp_jack(inlet.ramp,target,1.2*unit(damage.engine_health[0]),state_.hydraulic[0],f.qbar_pa);
        inlet.breathe(duct,f,0,{0.,0.,inlet.ramp*duct.cone_travel_m},{0.,0.,target*duct.cone_travel_m},
                      state_.engines[0],state_.controls.engines[0],intake::door_set(spec_.id));
    }else if(spec_.id=="F-15C"){
        // Cowl and third ramp follow the positions recorded in NASA flights.
        // The cowl drops for a running engine at rest. Free jack speeds are
        // fits. Duct pressure lifts the third ramp and resists the cowl
        // both ways.
        constexpr double top=-4.;
        const double load=ramp_load(f.qbar_pa);
        const double flight=unit(f.qbar_pa/(f.qbar_pa+2100.));
        const auto cowl=[&](double alpha){return std::lerp(7.,intake::eagle_cowl_deg(f.mach,alpha),flight);};
        const double level=cowl(f.alpha_deg),straight=cowl(0.);
        const double wedge=intake::lookup(intake::eagle_ramp_deg,f.mach)*rad;
        for(int i=0;i<2;++i){
            auto& inlet=state_.intake[i];
            const double draw=std::lerp(unit((f.engines[i].n2-20.)/42.),1.,flight);
            const double goal=unit(draw*(level-top)*rad/eagle::cowl_travel);
            const double supply=ramp_supply(state_.hydraulic[i]),sound=unit(damage.engine_health[i]);
            inlet.ramp=jack(inlet.ramp,goal,1.24*sound,supply,goal>inlet.ramp?load:-load);
            auto& third=inlet.angle[0];
            if(third<=0.)third=wedge;
            third=jack(third,wedge,.26*sound,supply,load);
            inlet.breathe(*intake::fit(spec_.id),f,i,{top+inlet.ramp*eagle::cowl_travel/rad,third/rad},{straight,wedge/rad},
                          state_.engines[i],state_.controls.engines[i]);
        }
    }else if(const auto* duct=intake::fit(spec_.id)){
        // A fixed intake: no part to move, the same solution.
        for(int i=0;i<spec_.engine_count;++i)
            state_.intake[i].breathe(*duct,f,i,{},{},state_.engines[i],state_.controls.engines[i],nullptr,1.,
                                     duct->passages==2?&state_.intake[1]:nullptr);
    }
    surfaces(f,in,damage);
    if(spec_.id=="Su-15TM"){
        for(int i=0;i<2;++i)state_.intake[i].powered_flap(f,spec_.units[i].core,i,state_.hydraulic[i],damage.engine_health[i],
                                      state_.controls.flaps,state_.controls.engines[i]);
        // An electrical screw drive moves the pair of recessed lamps.
        // The self-locking transmission holds at a power interruption.
        const double stop=(in.landing_selection?84.:in.taxi_selection?69.:0.)*rad;
        const double target=stop*unit((state_.controls.gear-.71)/.246);
        const double wind=std::max(0.,f.qbar_pa)*.0113*.065*std::sin(state_.lamp_angle);
        const double volts=unit((state_.bus_volts-7.)/21.);
        const double torque=(target>state_.lamp_angle?7.9*volts-wind:7.9*volts+wind);
        const double rate=state_.powered?1.241*unit(torque/7.9)*volts:0.;
        const double previous=state_.lamp_angle;
        state_.lamp_angle=approach(previous,target,rate);
        const double active=rate>0.?unit(std::abs(state_.lamp_angle-previous)/(rate*fixed_dt)):0.;
        state_.lamp_amps=active*(2.42+wind*.316)*volts;
    }
    state_.stall = !f.wow && f.tas_mps>18 && f.alpha_deg>spec_.critical_aoa_deg-2.5;
    state_.over_g = f.nz>spec_.limit_g || f.nz < -1.1*spec_.push_limit();
    state_.low_fuel = f.fuel_kg < spec_.fuel_capacity_kg*.135;
    return state_.controls;
}
} // namespace aircombat
