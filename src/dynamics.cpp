// SPDX-License-Identifier: GPL-3.0-or-later
#include <cfloat>
#include <aircombat/dynamics.hpp>
#include <aircombat/gear.hpp>
#include <aircombat/oleo.hpp>
#include <aircombat/rotor.hpp>
#include <aircombat/engine_services.hpp>
#include <aircombat/systems.hpp>
#include <aircombat/math.hpp>
#include "aircraft/av90.inc"

#include <FGFDMExec.h>
#include <initialization/FGInitialCondition.h>
#include <input_output/FGPropertyManager.h>
#include <math/FGFunction.h>
#include <models/FGAccelerations.h>
#include <models/FGAerodynamics.h>
#include <models/FGAtmosphere.h>
#include <models/atmosphere/FGWinds.h>
#include <models/FGAuxiliary.h>
#include <models/FGFCS.h>
#include <models/FGGroundReactions.h>
#include <models/FGMassBalance.h>
#include <models/FGPropulsion.h>
#include <models/propulsion/FGTurbine.h>
#include <models/propulsion/FGPiston.h>
#include <models/propulsion/FGTurboProp.h>
#include <models/propulsion/FGPropeller.h>
#include <models/propulsion/FGTank.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <numbers>
#include <stdexcept>

namespace aircombat {
thread_local int physics_hz = default_physics_hz;
thread_local double fixed_dt = 1.0 / double(default_physics_hz);
void set_physics_hz(int hz) {
    physics_hz = std::clamp(hz, min_physics_hz, max_physics_hz);
    // A study that asks for more would print figures of another rate.
    if(hz!=physics_hz)std::fprintf(stderr,"step rate %d Hz is out of range, %d Hz is used\n",hz,physics_hz);
    fixed_dt = 1.0 / double(physics_hz);
}
namespace {
#include "aircraft/specs.inc"
struct ControlGain { std::string_view id; double g; };
constexpr ControlGain control_gains[]={
#include "aircraft/control_gains.inc"
};
constexpr double foot = .3048;
constexpr double pound = .45359237;
constexpr double force = 4.4482216152605;
constexpr double degrees = 180. / std::numbers::pi;

double unit(double x) { return std::clamp(x, 0., 1.); }
double norm(double x) { return std::clamp(x, -1., 1.); }
EngineState turbine_state(JSBSim::FGTurbine& turbine,const EngineFit& fit){
    EngineState state{turbine.GetN1(),turbine.GetN2(),turbine.GetEGT(),turbine.getOilPressure_psi(),
                      turbine.GetThrust()*force,turbine.getFuelFlow_pph()*pound,turbine.GetNozzle(),
                      turbine.GetRunning(),turbine.GetAugmentation()};
    state.share_single_spool(fit.id);
    return state;
}
} // namespace

const Airframe& airframe(std::string_view id) {
    for (const auto& a : airframes) if (a.id == id) return a;
    throw std::invalid_argument("No flight model for " + std::string(id));
}
double control_gain(std::string_view id) {
    for (const auto& row : control_gains) if (row.id == id) return row.g;
    throw std::invalid_argument("No control gain for " + std::string(id));
}
std::vector<std::string_view> airframe_ids() {
    std::vector<std::string_view> ids;
    for (const auto& a : airframes) ids.push_back(a.id);
    return ids;
}
double Airframe::static_compression(double mass_kg)const{
    return strut(*this,1).settled(mass_kg/(dry_mass+.75*fuel_capacity_kg));
}

struct Dynamics::Impl {
    // FGFunction invokes this getter in ComputeVerticalStrutForce, after
    // computing contact compression and before resolving normal friction.
    // Reading it twice returns the same force. The piston moves in commit().
    struct OleoPatch {
        Oleo spring;
        JSBSim::FGLGear* contact=nullptr;
        double pushed=0.,piston=0.,step=0.; // wheel and piston at the end of the last step in m, length of this one in s
        bool parked=false;        // start at rest under the first load
        mutable double reached=0.,moved=0.;
        mutable bool pressed=false;
        mutable StrutResponse last{};
        double reaction()const{
            if(!contact)return 0.;
            const double x=contact->GetCompLen()*foot;
            const auto now=parked?Oleo::Stroke{spring.follow(x,piston,INFINITY),0.}:spring.advance(pushed,x,piston,step);
            reached=x;moved=now.position_m;
            last=spring.at(x,moved,now.speed_mps);
            pressed=true;
            return -last.load_n/force;
        }
        // Once per step. A wheel in the air lets the gas push the piston out.
        void commit(){
            if(!spring)return;
            if(!pressed){last={};reached=0.;moved=spring.advance(pushed,0.,piston,step).position_m;}
            else parked=false;
            pushed=reached;piston=moved;pressed=false;
        }
    };
    // One step of the flight model together with the pistons it moved.
    bool run(){
        for(auto& patch:suspension)patch.step=exec.GetDeltaT();
        const bool going=exec.Run();
        for(auto& patch:suspension)patch.commit();
        return going;
    }
    // The property manager unties the getters before their storage expires.
    std::array<OleoPatch,max_legs*max_tyres_per_leg> suspension{};
    JSBSim::FGFDMExec exec;
    FlightState s{};
    std::array<JSBSim::FGTurbine*, max_engines> turbines{};
    std::array<double, max_engines> inlet_factor{}; // read by the thrust maps
    struct Shafts {
        const rotor::Design* design=nullptr;
        const cycle::Map* cycle=nullptr;
        SGPropertyNode* n1=nullptr;
        SGPropertyNode* n2=nullptr;
        double gas_k=0.; // turbine exit, zero until the first step
        rotor::Augmentor header{};
        JSBSim::FGFunction* augmented=nullptr;
        double fan{},core{};
        bool inertial=false;
    };
    std::array<Shafts,max_engines> shafts{};
    std::array<rotor::Lubrication,max_engines> gallery{};
    std::array<bool,max_engines> released{};
    std::array<std::optional<Vec>,3> released_tank{};
    std::array<JSBSim::FGPiston*,max_engines> radial{};
    std::array<JSBSim::FGTurboProp*,max_engines> shaft{};
    std::array<JSBSim::FGPropeller*,max_engines> rotors{};
    std::array<bool,max_engines> feather_valve{};
    const Airframe* type=nullptr;
    struct Strut {
        const GearLegData* geometry=nullptr;
        int first=0,count=1;
    };
    std::array<Strut,max_legs> supports{};
    int engine_count = 0;
    std::array<double,max_stations> stores{-1,-1,-1,-1,-1,-1};
    double stores_cd=-1.;
    std::array<Vec,max_stations> mount_shift{};
    double dry_mass=0;
    bool balance_pending=false;
    Vec erosion_dv{};
    Vec cg{},gear_shift{};
    std::array<double,3> principal{}, baseline{};
    std::array<double,3> products{};

    void set_fuel_inertia(){
        // JSBSim translates each liquid tank's point mass from its own
        // centroid to the aircraft CG. These tanks do not set a spherical
        // radius. Add only their *central* moments, once, to the current
        // dry tensor. Half lengths are sqrt(3 times the measured variance).
        const auto& layout=fuel_tanks(*type);
        auto j=principal;
        const auto& p=products;
        const auto supply=exec.GetPropulsion();
        // Legacy parameter studies have no measured wet vertices. Their
        // calibrated tensor already includes the reference loading, and
        // the proxy collision box is not a measurement of its variance.
        const bool measured=layout.measured();
        for(int i=0;i<3 && measured;++i){
            const double mass=supply->GetTank(i)->GetContents()*pound;
            const auto h=layout.spread(i,layout.tank[i].share*type->fuel_capacity_kg,mass);
            j[0]+=mass*(h.x*h.x+h.y*h.y)/3.;
            j[1]+=mass*(h.z*h.z+h.y*h.y)/3.;
            j[2]+=mass*(h.z*h.z+h.x*h.x)/3.;
        }
        exec.GetMassBalance()->SetAircraftBaseInertias(
            JSBSim::FGMatrix33(j[0],p[0],p[1],p[0],j[1],p[2],p[1],p[2],j[2])*(1./(force*foot)));
    }

    void prepare_rotor(int i,double lever,bool cutoff,double speed) {
        auto fcs=exec.GetFCS();
        const auto mixture=std::clamp(1.192*exec.GetPropulsion()->in.PressureRatio,.2,1.);
        if(radial[i]) {
            radial[i]->SetMagnetos(cutoff?0:3);
            fcs->SetMixtureCmd(i,cutoff?0.:mixture);
            fcs->SetMixturePos(i,cutoff?0.:mixture);
        }
        if(shaft[i]) {
            shaft[i]->SetGeneratorPower(true);
            shaft[i]->SetCutoff(cutoff);
        }
        const auto& fit=type->units[i];
        auto& disk=*rotors[i];
        // The legacy feather switch closes a share of the pitch error
        // per call, so feeding it more pressure subdivisions changes
        // windmill RPM. Drive the servo through the manual-pitch input.
        const bool cranking=exec.GetPropulsion()->GetEngine(i)->GetStarter();
        bool& feather=feather_valve[i];
        if(!cutoff || cranking)feather=false;
        else if(disk.GetRPM()>200. || (speed>37. && disk.GetPitch()>8.))feather=true;
        const bool restart=(!cutoff || cranking) && disk.GetRPM()<200. && disk.GetPitch()>8.;
        disk.SetConstantSpeed(feather || restart?0:1);
        if(feather || restart){
            const double pitch=disk.GetPitch();
            const double target=feather?84.:8.;
            const double error=(target-pitch)/degrees;
            // Approximate the hub by a rack, piston and metering port.
            // A return spring provides the feather stroke even after
            // oil pressure is lost. A starter has an auxiliary supply.
            const double radius=.5*fit.diameter;
            const double piston=std::numbers::pi*std::pow(.036*radius,2.);
            const double arm=.026*radius;
            // Use the same geometric scale for metering bore and piston.
            // An undersized port on a large hub starves the entire stroke.
            const double bore=.001*radius;
            const double port=std::numbers::pi*bore*bore;
            const double supply=feather?1.68e6:std::max(1.1e6,gallery[i].pressure_pa*4.);
            const double rate=.67*port*std::sqrt(2.*supply/855.)/(piston*arm);
            const double travel=std::min(std::abs(error),rate*std::tanh(std::abs(error)/.23)*fixed_dt);
            disk.SetPitch(pitch+std::copysign(travel*degrees,error));
        }
        fcs->SetPropAdvanceCmd(i,fit.paired?1.:.73+.27*unit(lever));
        fcs->SetPropFeather(i,false);
    }

    void settle_rotors(double lever) {
        // Only for a new, already-running airborne condition. Solve shaft
        // balance at governed RPM without advancing aircraft position, fuel
        // or simulated time. Live engines always use the torque integrator.
        if(!type->shafts())return;
        auto& input=exec.GetPropulsion()->in;
        const double dt=input.TotalDeltaT;
        for(int i=0;i<engine_count;++i)if(auto* rotor=rotors[i]){
            const auto& fit=type->units[i];
            auto* engine=exec.GetPropulsion()->GetEngine(i);
            prepare_rotor(i,lever,false,s.tas_mps);
            input.ThrottlePos[i]=unit(lever);
            input.PropAdvance[i]=fit.paired?1.:.73+.27*unit(lever);
            input.PropFeather[i]=false;
            if(radial[i]){
                input.MixturePos[i]=std::clamp(1.192*input.PressureRatio,.2,1.);
                radial[i]->SetMagnetos(3);
            }
            const double rpm=fit.rpm*(.526+.474*input.PropAdvance[i]);
            engine->SetRunning(true);
            input.TotalDeltaT=.025;
            rotor->SetPitch(32.);
            // Hold only the reference RPM and let mixture, manifold
            // pressure, N1 and temperatures approach a steady state.
            for(int n=0;n<(radial[i]?128:860);++n) {
                rotor->SetRPM(rpm);
                engine->Calculate();
            }
            const auto mechanical=radial[i]?radial[i]->GetPowerAvailable():shaft[i]->GetPowerAvailable();
            rotor->SetRPM(rpm);
            input.TotalDeltaT=0.;
            double lo=8.,hi=62.;
            for(int k=0;k<26;++k){
                const double pitch=(lo+hi)*.5;
                rotor->SetPitch(pitch);
                engine->Calculate();
                rotor->SetRPM(rpm);
                if(rotor->GetPowerRequired()<mechanical)lo=pitch;else hi=pitch;
            }
            rotor->SetPitch(.5*(lo+hi));
        }
        input.TotalDeltaT=dt;
        if(!exec.RunIC())throw std::runtime_error("Propeller trim failed");
        for(int i=0;i<engine_count;++i)if(shaft[i]){
            shaft[i]->SetRunning(true);
            shaft[i]->SetCutoff(false);
            shaft[i]->SetPhase(JSBSim::FGTurboProp::tpRun);
        }
    }

    void load(const std::string& root, const Start& setup) {
        const auto& spec = airframe(setup.aircraft);
        type=&spec;
        dry_mass = spec.dry_mass;
        cg = {0.,spec.mass_y_m,spec.mass_x_m};
        baseline = principal = spec.inertia;
        exec.SetDebugLevel(0);
        exec.SetRootDir(SGPath(root));
        exec.SetAircraftPath(SGPath("aircraft"));
        exec.SetEnginePath(SGPath("engine"));
        exec.SetSystemsPath(SGPath("systems"));
        exec.Setdt(fixed_dt);
        if(spec.leg_count<3 || spec.leg_count>max_legs)throw std::runtime_error("Invalid landing gear count");
        int contacts=0;
        for(int i=0;i<spec.leg_count;++i){
            const auto* leg=gear_leg(spec.id,i);
            const bool detailed=leg && leg->support.active();
            const int count=tyre_count(spec,i);
            if((i>=3 && !detailed) || count<1 || count>max_tyres_per_leg)
                throw std::runtime_error("Incomplete landing gear layout");
            supports[i]={detailed?leg:nullptr,contacts,count};
            for(int k=0;k<count;++k){
                auto& patch=suspension[contacts+k];
                patch.spring=strut(spec,i);
                patch.parked=!setup.airborne;
                exec.GetPropertyManager()->Tie("gear/oleo-"+std::to_string(contacts+k)+"/reaction-lbf",
                                               &patch,&OleoPatch::reaction);
            }
            contacts+=count;
        }
        for(int i=0;i<spec.engine_count;++i){
            inlet_factor[i]=1.;
            exec.GetPropertyManager()->Tie("propulsion/engine["+std::to_string(i)+"]/inlet-factor",&inlet_factor[i]);
        }
        if (!exec.LoadModel(setup.aircraft))
            throw std::runtime_error("Loading flight model failed: " + setup.aircraft);
        // JSBSim turns the attitude to first order. The local linearization (8)
        // also takes the angular acceleration of the step, is of second order
        // and needs no earlier step. The rates stay with Euler: extrapolating
        // them moved a parked An-22 and a 737 whose steps inputs had cut.
        exec.SetPropertyValue("simulation/integrator/position/rotational",8);
        auto prop = exec.GetPropulsion();
        engine_count=spec.engine_count;
        if (engine_count<1 || engine_count>max_engines || int(prop->GetNumEngines())!=engine_count ||
            prop->GetNumTanks()!=3 ||
            int(exec.GetGroundReactions()->GetNumGearUnits())!=contacts)
            throw std::runtime_error("Unexpected powerplant or gear layout");
        for(int j=0;j<contacts;++j)
            if(suspension[j].spring)
                suspension[j].contact=exec.GetGroundReactions()->GetGearUnit(j);
        for (int i=0; i<engine_count; ++i) {
            auto* e=prop->GetEngine(i);
            turbines[i]=dynamic_cast<JSBSim::FGTurbine*>(e);
            radial[i]=dynamic_cast<JSBSim::FGPiston*>(e);
            shaft[i]=dynamic_cast<JSBSim::FGTurboProp*>(e);
            rotors[i]=dynamic_cast<JSBSim::FGPropeller*>(e->GetThruster());
            // Both AV-90 rows see common gearbox RPM and opposite
            // rotation. The power table already absorbs both rows.
            // Null only the net roll reaction and gyroscopic momentum,
            // leaving FGPropeller's shaft inertia and thrust untouched.
            if(rotors[i] && spec.units[i].paired){
                rotors[i]->SetSense(0.);
                if(i>=int(std::size(av90::initial_clock_deg)))throw std::runtime_error("Missing rotor clock");
                s.engines[i].prop_angle=av90::initial_clock_deg[i]*radians;
            }
            if(turbines[i]){
                const auto name="propulsion/engine["+std::to_string(i)+"]/n";
                shafts[i]={rotor::design(spec.units[i].id),cycle::map(spec.units[i].id),exec.GetPropertyManager()->GetNode(name+"1"),
                           exec.GetPropertyManager()->GetNode(name+"2")};
                if(!shafts[i].design || !shafts[i].cycle || !shafts[i].n1 || !shafts[i].n2)
                    throw std::runtime_error("No shaft data for "+std::string(spec.units[i].id));
                if(shafts[i].design->fit.augmented){
                    shafts[i].augmented=e->GetPreFunction("propulsion/engine["+std::to_string(i)+"]/AugThrust");
                    if(!shafts[i].augmented)throw std::runtime_error("Missing installed augmented thrust");
                }
            }
            if(!turbines[i] && (!(radial[i] || shaft[i]) || !rotors[i]))
                throw std::runtime_error("Unsupported propulsion coupling");
        }
        const auto level=fuel_tanks(spec).fill(unit(setup.fuel));
        for (int i=0; i<3; ++i) {
            auto tank = prop->GetTank(i);
            tank->SetContents(tank->GetCapacity() * level[i]);
            if(level[i]>1.e-7){
                const auto& tanks=fuel_tanks(spec);
                if(i==2 || tanks.auxiliary.share>0.){
                    const auto cap=tank->GetCapacity()*pound,fuel=tank->GetContents()*pound;
                    const auto shift=i==2?tanks.initial_shift(cap,fuel):tanks.wing_shift(i,cap,fuel);
                    const auto at=(tanks.tank[i].center+shift/level[i])*(12./foot);
                    tank->SetLocationX(at.z);tank->SetLocationY(at.x);tank->SetLocationZ(at.y);
                }
            }
        }
        set_fuel_inertia();
        set_stores(setup.store_kg/2,setup.store_kg/2,setup.mounts_kg,setup.stores_cd);
        if(setup.observed_air){
            auto* env=exec.GetAtmosphere();
            env->SetPressureSL(JSBSim::FGAtmosphere::eMillibars,setup.pressure_hpa);
            env->SetTemperature(setup.temperature_c,setup.ground_m/foot,JSBSim::FGAtmosphere::eCelsius);
        }
        // The game places the model datum. JSBSim tracks the loaded CG.
        // Resolve the same moment before RunIC so a full belly tank cannot
        // lift all tyres clear of the ground at a cold start.
        double mass=spec.dry_mass;
        Vec first=cg*mass;
        for(int i=0;i<3;++i){
            const auto* tank=prop->GetTank(i);
            const double kg=tank->GetContents()*pound;
            const auto point=tank->GetXYZ();
            first+=Vec{point(2),point(3),point(1)}*(foot/12.*kg);
            mass+=kg;
        }
        for(int i=0;i<spec.carrier_count();++i){
            first+=spec.stations[i]*stores[i];
            mass+=stores[i];
        }
        // The longer nose strut on some tricycles raises the flight
        // datum on the ground. Derive the starting pitch from the actual
        // tyre contacts under the parked load, where each strut is short by
        // its own travel. Subsequent attitude is free under ground loads.
        double stance=0.;
        if(!setup.airborne && spec.leg_count==3){
            const auto* nose=supports[0].geometry;
            const auto* main=supports[1].geometry;
            const auto low=[&](const GearLegData* leg,int i){
                const auto* fit=gear_leg(spec.id,i);
                return (leg?leg->axle.y-leg->radius:(fit?fit->raised:0.)-spec.gear_height_m)+parked_travel(spec,i);
            };
            const double rise=low(main,1)-low(nose,0);
            const double length=(main?main->axle.z:spec.main_x_m)-(nose?nose->axle.z:spec.nose_x_m);
            if(length>0. && std::abs(rise)>1.e-6)stance=std::atan2(rise,length);
        }
        const Frame initial(setup.heading_deg,setup.airborne?setup.pitch_deg:stance*degrees,setup.airborne?setup.roll_deg:0.);
        const auto offset=initial.world(first/mass);
        const auto position=offset.added_to({setup.latitude_deg,setup.longitude_deg,setup.altitude_m});
        auto ic = exec.GetIC();
        ic->SetLongitudeDegIC(position.lon);
        ic->SetGeodLatitudeDegIC(position.lat);
        ic->SetTerrainElevationFtIC(setup.ground_m / foot);
        if (setup.airborne) ic->SetAltitudeASLFtIC(position.alt / foot);
        else {
            // Use the spring slope and unloaded axle datum used to build
            // this aircraft's gear model. JSBSim solves the transient.
            ic->SetAltitudeAGLFtIC(((spec.gear_height_m-spec.static_compression(mass))*std::cos(stance)+offset.y)/foot);
        }
        ic->SetPsiDegIC(setup.heading_deg);
        if (setup.airborne) {
            // Setting wind first at zero groundspeed makes SetVtrueFpsIC
            // normalize the wind vector instead of the aircraft's heading.
            ic->SetVtrueFpsIC(setup.tas_mps / foot);
            ic->SetClimbRateFpsIC(setup.climb_mps / foot);
            // JSBSim's climb rate setter preserves alpha, so set alpha last.
            const double gamma = std::asin(norm(setup.climb_mps / std::max(setup.tas_mps, 1.)));
            ic->SetAlphaDegIC(setup.pitch_deg - gamma * degrees);
            ic->SetPhiDegIC(setup.roll_deg);
            if(setup.wind_north_mps!=0 || setup.wind_east_mps!=0) {
                const double horizontal=std::sqrt(std::max(0.,setup.tas_mps*setup.tas_mps-
                                                           setup.climb_mps*setup.climb_mps));
                ic->SetVNorthFpsIC((horizontal*std::cos(setup.heading_deg/degrees)+setup.wind_north_mps)/foot);
                ic->SetVEastFpsIC((horizontal*std::sin(setup.heading_deg/degrees)+setup.wind_east_mps)/foot);
            }
        } else {
            if(stance!=0.)ic->SetThetaRadIC(stance);
            ic->SetVgroundFpsIC(0);
        }
        ic->SetWindNEDFpsIC(setup.wind_north_mps / foot, setup.wind_east_mps / foot, 0);
        auto fcs = exec.GetFCS();
        fcs->SetDeCmd(-setup.elevator_bias);
        fcs->SetGearPos(setup.airborne && !setup.gear_down ? 0 : 1);
        fcs->SetGearCmd(setup.airborne && !setup.gear_down ? 0 : 1);
        exec.SetPropertyValue("ac/gear-out",fcs->GetGearPos());
        fcs->SetLBrake(setup.airborne ? 0 : 1);
        fcs->SetRBrake(setup.airborne ? 0 : 1);
        set_aero(setup.steady_air);
        if (!exec.RunIC()) throw std::runtime_error("Invalid flight initial conditions");

        // FGTurbine uses its zero-step trim phase to seed both spool speeds.
        // A cold start must go through tpSpinUp and tpStart in real time.
        if (setup.hot && setup.fuel > 0) {
            for (int i=0; i<engine_count; ++i) {
                prop->GetEngine(i)->SetRunning(true);
                fcs->SetThrottleCmd(i, setup.airborne ? unit(setup.starting_power) : 0);
                if(rotors[i]) {
                    prop->GetEngine(i)->InitRunning();
                    prepare_rotor(i,setup.starting_power,false,setup.tas_mps);
                }
            }
            if(setup.airborne && spec.shafts())settle_rotors(setup.starting_power);
        }
        // The loaded tyres need a finite constraint solve to establish
        // their normal reactions and the first hydraulic reading.
        if(!setup.airborne){
            if(!run())throw std::runtime_error("Ground support initialization failed");
            exec.Setsim_time(0.);
            read();
            return;
        }
        derive();
    }

    // Accelerations at t=0, from which the first step moves the aircraft.
    void derive(){
        // FGTurbine leaves its trim phase only for a positive dt. Take
        // that limit with fuel frozen. A whole hidden step here would
        // move every aircraft before t=0 by a rate-dependent distance.
        auto prop=exec.GetPropulsion();
        prop->SetFuelFreeze(true);
        exec.Setdt(DBL_EPSILON);
        if (!exec.Run()) throw std::runtime_error("Engine initialization failed");
        exec.Setdt(fixed_dt);
        prop->SetFuelFreeze(false);
        auto* body=exec.GetPropagate();
        body->in.vPQRidot=exec.GetAccelerations()->GetPQRidot();
        body->in.vUVWidot=exec.GetAccelerations()->GetUVWidot();
        body->InitializeDerivatives();
        exec.Setsim_time(0.);
        read(0.);
    }

    void change_velocity(Vec dv){
        auto* body=exec.GetPropagate();
        const auto v=body->GetUVW();
        body->SetUVW(1,v(1)-dv.z/foot);
        body->SetUVW(2,v(2)+dv.x/foot);
        body->SetUVW(3,v(3)-dv.y/foot);
    }

    void set_stores(double left,double right,std::array<double,max_stations> weights,double drag){
        // A caller without station coordinates can still specify side totals.
        // A centreline store or one-sided load must never be mirrored here.
        if(std::none_of(weights.begin(),weights.end(),[](double kg){return kg>0.;})){
            weights[0]=left;weights[1]=right;
        }
        if(stores==weights && stores_cd==drag)return;
        double total=0.,released=0.;
        Vec first{};
        for(int i=0;i<type->carrier_count();++i){
            if(stores[i]>0. && weights[i]==0.){
                first+=(s.mass_center-type->stations[i]-mount_shift[i])*stores[i];
                released+=stores[i];
            }
            if(stores[i]!=weights[i])
                exec.SetPropertyValue("inertia/pointmass-weight-lbs["+std::to_string(i)+"]",weights[i]/pound);
            total+=weights[i];
        }
        if(released>0. && s.mass_kg>released && !s.wow && !balance_pending){
            // A dropped load departs at the velocity of its own station.
            // Keep the parent datum continuous. With WOW, FGMassBalance
            // already applies its own location correction for CG changes.
            const Vec shift=first/(s.mass_kg-released);
            const auto dv=Vec{s.q_rad_s,-s.r_rad_s,-s.p_rad_s}.cross(shift);
            auto body=exec.GetPropagate();
            body->NudgeBodyLocation(JSBSim::FGColumnVector3(shift.z,-shift.x,shift.y)/foot);
            change_velocity(dv);
        }
        stores=weights;
        stores_cd=drag;
        exec.SetPropertyValue("ac/stores-drag",drag>=0.?drag:.000009*total);
    }

    void balance_release(){
        // JSB propagates the loaded CG. Our pose is the aircraft datum.
        // First collect all material, tank and hardpoint changes at this
        // instant, so that removing a wing and its store moves it once.
        // Running just the algebraic balance also provides the new origin
        // for JSB's next tank inertia calculation, without advancing time.
        auto* balance=exec.GetMassBalance();
        auto* supply=exec.GetPropulsion();
        balance->in.TanksWeight=supply->GetTanksWeight();
        balance->in.TanksMoment=supply->GetTanksMoment();
        balance->in.WOW=exec.GetGroundReactions()->GetWOW();
        balance->Run(false);
        const auto& point=balance->GetXYZcg();
        const Vec change=Vec{point(2),point(3),point(1)}*(foot/12.)-s.mass_center;
        auto body=exec.GetPropagate();
        if(!balance->in.WOW && !exec.GetHoldDown())
            body->NudgeBodyLocation(JSBSim::FGColumnVector3(change.z,-change.x,change.y)/foot);
        const Vec omega{body->GetPQR(2),-body->GetPQR(3),-body->GetPQR(1)};
        change_velocity(omega.cross(change)-erosion_dv);
        balance_pending=false;
    }

    void set_aero(const AeroCondition& aero){
        exec.SetPropertyValue("ac/lift-scale", aero.lift);
        // The trim evaluator needs a fitted pitch derivative before the
        // sectional solver runs. In flight the delta's actual elevon loads
        // and their moments replace the aggregate tail contribution.
        exec.SetPropertyValue("ac/tail-eff", type->elevons() && aero.sectional ? 0. : aero.tail);
        // A sectional pass has already removed the missing fin's load
        // and servo contribution, while retaining the fuselage response.
        exec.SetPropertyValue("ac/fin-eff", aero.sectional ? 1. : aero.fin);
        exec.SetPropertyValue("ac/roll-eff", aero.sectional ? 0. : aero.roll);
        exec.SetPropertyValue("ac/damage-drag", aero.drag);
        exec.SetPropertyValue("ac/roll-bias", aero.roll_bias);
        exec.SetPropertyValue("ac/yaw-bias", aero.yaw_bias);
        exec.SetPropertyValue("ac/pitch-bias", aero.pitch_bias);
        exec.SetPropertyValue("ac/lift-increment",aero.lift_delta);
        exec.SetPropertyValue("ac/roll-increment",aero.roll_delta);
        exec.SetPropertyValue("ac/side-increment",aero.side_delta);
        exec.SetPropertyValue("ac/roll-damp",aero.roll_damping);
        exec.SetPropertyValue("ac/pitch-damp",aero.pitch_damping);
        exec.SetPropertyValue("ac/induced-scale",aero.induced_scale);
    }

    void step(const Actuators& a, double ground) {
        if(exec.GetDeltaT()!=fixed_dt)exec.Setdt(fixed_dt);
        exec.GetPropagate()->SetTerrainElevation(ground / foot);
        exec.GetWinds()->SetGustNED(a.gust_north/foot,a.gust_east/foot,-a.gust_up/foot);
        if((a.moving_cg-gear_shift).squared()>1.e-13){
            gear_shift=a.moving_cg;
            auto shift=cg+gear_shift;
            exec.GetMassBalance()->SetBaseCG(JSBSim::FGColumnVector3(shift.z,shift.x,shift.y)*(12./foot));
        }
        auto fcs = exec.GetFCS();
        fcs->SetDaCmd(norm(a.roll));
        fcs->SetDeCmd(-norm(a.pitch));
        fcs->SetDrCmd(-norm(a.yaw));
        fcs->SetDsCmd(norm(a.steer));
        fcs->SetLBrake(unit(std::max(a.brake,a.pedal[0])));
        fcs->SetRBrake(unit(std::max(a.brake,a.pedal[1])));
        fcs->SetGearCmd(unit(a.gear));
        // Each wheel answers for its own leg below. JSBSim keeps one position for all.
        fcs->SetGearPos(1.);
        exec.SetPropertyValue("ac/gear-out",unit(a.gear));
        std::array<bool,max_legs> carrying{};
        for(int i=0;i<type->leg_count;++i){
            const double position=a.leg_position[i]<0.?a.gear:a.leg_position[i];
            carrying[i]=a.strut_connected[i] && a.leg_locked[i] && position>.99;
            const auto& support=supports[i];
            const auto* leg=support.geometry;
            for(int k=0;k<support.count;++k){
                auto wheel=exec.GetGroundReactions()->GetGearUnit(support.first+k);
                wheel->SetStrutConnected(carrying[i]);
                if(!leg)continue;
                const auto& fit=leg->support;
                double steering=norm(a.steer)*fit.steer+
                    std::clamp(a.strut_steer_rad[i],-fit.crosswind,fit.crosswind);
                if(fit.caster_trail>0.){
                    // A free caster follows the local ground track, including
                    // rotation of the airframe about the CG. Integrate the
                    // trailing contact in closed form to keep alignment
                    // independent of the physics tick at touchdown speed.
                    const auto& previous=s.wheels[i];
                    const double angle=previous.steer_rad;
                    const auto uvw=exec.GetPropagate()->GetUVW();
                    const auto motion=Vec{s.q_rad_s,-s.r_rad_s,-s.p_rad_s}.cross(leg->axle-s.mass_center);
                    const double forward=uvw(1)*foot-motion.z,lateral=uvw(2)*foot+motion.x;
                    const double speed=std::hypot(forward,lateral);
                    double target=0.;
                    if(previous.down && carrying[i]){
                        const double track=std::atan2(lateral,forward);
                        const double slip=std::remainder(track-angle,2.*std::numbers::pi);
                        const double remaining=2.*std::atan(std::tan(.5*slip)*std::exp(-speed*fixed_dt/fit.caster_trail));
                        target=angle+slip-remaining;
                    }
                    // Mechanical snubbing in deep turns and the unloaded
                    // centring cam are game fits, not service limits.
                    const double rate=(previous.down?4.2:2.4)*fixed_dt;
                    steering=std::clamp(angle+std::clamp(target-angle,-rate,rate),-fit.steer,fit.steer);
                }
                wheel->SetSteerAngleDeg(steering*degrees);
                const int row=k/leg->transverse_count;
                const double x=tyre_offset(*leg,k%leg->transverse_count);
                // Use the last measured compression to articulate a truck.
                // The solver applies this step's strut compression itself.
                const double stroke=a.strut_compression_m[i]<0.?s.wheels[i].compression_m:a.strut_compression_m[i];
                const auto pose=gear_pose(*type,i,1.,stroke);
                const auto at=pose.axle(*leg,row)+a.strut_shift_m[i]+Vec{x*std::cos(steering),
                    -leg->radius,x*std::sin(steering)};
                wheel->SetLocation(at.z*12./foot,at.x*12./foot,at.y*12./foot);
            }
        }
        fcs->SetDfCmd(unit(a.flaps));
        fcs->SetDsbCmd(unit(a.speed_brake));
        for (int i=0; i<engine_count; ++i) {
            auto& command = a.engines[i];
            if(released[i]){
                fcs->SetThrottleCmd(i,0.);
                continue;
            }
            exec.GetPropulsion()->GetEngine(i)->SetStarter(command.starter);
            if(turbines[i]){
                turbines[i]->SetCutoff(command.cutoff);
                inlet_factor[i]=std::max(0.,command.inlet_factor);
                const double inlet_speed=s.tas_mps*std::max(0.,std::cos(s.alpha_deg/degrees)*std::cos(s.beta_deg/degrees));
                fcs->SetThrottleCmd(i,turn(i,{s.static_pressure_pa,s.static_air_c+273.15,inlet_speed,
                                             s.mach,std::min(1.2,inlet_factor[i])},command));
                if(type->id=="Su-15TM")turbines[i]->SetBleedDemand(command.bleed_fraction);
            }else{
                fcs->SetThrottleCmd(i,std::clamp(command.power,0.,2.));
                prepare_rotor(i,command.power,command.cutoff,s.tas_mps);
            }
        }
        set_stores(a.left_store_kg,a.right_store_kg,a.mounts_kg,a.stores_cd);
        for(int i=0;i<type->carrier_count();++i){
            if(stores[i]<=0. || (a.mount_shift[i]-mount_shift[i]).squared()<1.e-12)continue;
            mount_shift[i]=a.mount_shift[i];
            const auto point=(type->stations[i]+mount_shift[i])*(12./foot);
            const auto suffix="-inches["+std::to_string(i)+"]";
            exec.SetPropertyValue("inertia/pointmass-location-X"+suffix,point.z);
            exec.SetPropertyValue("inertia/pointmass-location-Y"+suffix,point.x);
            exec.SetPropertyValue("inertia/pointmass-location-Z"+suffix,point.y);
        }
        for (int i=0; i<3; ++i) {
            auto* tank=exec.GetPropulsion()->GetTank(i);
            tank->SetPriority(a.tank_priority[i]);
            if (a.leak_kg_s[i]>0) {
                tank->SetContents(std::max(0., tank->GetContents()-a.leak_kg_s[i]*fixed_dt/pound));
            }
            const auto& tanks=fuel_tanks(*type);
            if(i==2 || tanks.tank[i].share>0.){
                // FGTank interpolates between the fixed drain location and
                // its full location by Contents/Capacity. The XML starts
                // both at the static centroid. Apply only the displacement
                // due to inter-cell transfer; no extra tank or point mass.
                const double fraction=tank->GetContents()/tank->GetCapacity();
                const Vec shift=i<2?tanks.wing_shift(i,tank->GetCapacity()*pound,tank->GetContents()*pound)+a.wing_fuel_shift[i]:
                    a.fuel_measured?a.fuel_shift:
                    tanks.initial_shift(tank->GetCapacity()*pound,tank->GetContents()*pound);
                const Vec offset=fraction>1.e-7?shift/fraction:Vec{};
                const Vec at=(tanks.tank[i].center+offset)*(12./foot);
                tank->SetLocationX(at.z);
                tank->SetLocationY(at.x);
                tank->SetLocationZ(at.y);
            }
        }
        set_fuel_inertia();
        if(balance_pending)balance_release();
        erosion_dv={};
        set_aero(a.aero);
        // JSBSim samples mass before the propulsion pass. The fuel
        // inventory we publish below already includes this step's burn.
        // Account for it exactly once at the same instant as a release.
        double inlet_mass=0.;
        for(int i=0;i<3;++i)inlet_mass+=exec.GetPropulsion()->GetTank(i)->GetContents()*pound;
        if (!run()) throw std::runtime_error("Flight integration ended");
        read();
        s.mass_kg-=inlet_mass-s.fuel_kg;
    }

    // Turn both shafts through one step. The turbine solver then reads thrust
    // and fuel at the speeds found here.
    double turn(int i,const rotor::Air& air,const EngineCommand& command){
        auto& engine=*turbines[i];
        auto& own=shafts[i];
        using Phase=JSBSim::FGTurbine;
        rotor::State now{engine.GetN1(),engine.GetN2(),own.gas_k>0.?own.gas_k:air.total_k()};
        const auto phase=engine.GetPhase();
        const bool fed=!command.cutoff && !engine.GetStarved();
        bool lit=fed && (phase==Phase::tpRun || phase==Phase::tpStart || phase==Phase::tpTrim);
        if(fed && !engine.GetRunning() && !rotor::lights(*own.design,air,now.n2*.01)){
            // Fuel sprayed into air too thin or too fast does not catch.
            engine.SetCutoff(true);
            lit=false;
        }
        now=rotor::advance(*own.design,now,air,{lit,command.starter && !engine.GetRunning(),std::min(1.,command.power)},fixed_dt);
        // The governor closes on idle from below. Its last 0.05 % ends the start.
        const double idle=own.design->fit.idle_n2;
        if(lit && phase==Phase::tpStart && now.n2>idle-.05)now.n2=std::max(now.n2,idle);
        own.n1->setDoubleValue(now.n1);
        own.n2->setDoubleValue(now.n2);
        own.gas_k=now.egt_k;
        own.inertial=!lit && phase!=Phase::tpTrim;
        own.fan=now.n1;own.core=now.n2;
        // The cycle meters fuel for the thrust in use, the flight speed and
        // the surplus that turns the shafts faster.
        double flow=-1.;
        const double full=engine.GetFullDryThrust()*force,dry=engine.GetDryThrust()*force;
        const double ask=lit && phase==Phase::tpRun && now.n2>96.?unit(command.power-1.):0.;
        if(own.design->fit.augmented){
            // Use the same installed map before light-up and during a
            // partial burn. Recovering the wet point by division by a
            // small flame fraction adds a spurious step in metered flow.
            const double rise=own.design->fit.wet_n*own.augmented->GetValue()-dry;
            own.header.step(*own.design,*own.cycle,air,ask,full,dry,rise,fixed_dt);
        }
        if(phase==Phase::tpRun && full>0.){
            flow=cycle::consumed(*own.cycle,air.mach,air.static_k,full,dry,dry,now.fuelling)
                 +own.header.metered_kg_s;
        }else if(lit && phase==Phase::tpStart){
            const double rated=own.design->fit.dry_n*air.total_pa()/rotor::standard_pa;
            flow=cycle::consumed(*own.cycle,air.mach,air.static_k,rated,0.,0.,now.fuelling)*std::min(1.,now.n2/idle);
        }
        engine.SetMeteredFuel(flow<0.?-1.:flow*3600./pound);
        return unit(command.power)+own.header.fraction;
    }

    void read(double elapsed=fixed_dt) {
        auto p = exec.GetPropagate();
        auto aux = exec.GetAuxiliary();
        auto prop = exec.GetPropulsion();
        auto gear = exec.GetGroundReactions();
        s.time = exec.GetSimTime();
        s.latitude_deg = p->GetGeodLatitudeDeg();
        s.longitude_deg = p->GetLongitudeDeg();
        s.altitude_m = p->GetGeodeticAltitude() * foot;
        s.agl_m = p->GetDistanceAGL() * foot;
        s.ground_m = s.altitude_m - s.agl_m;
        s.north_mps = p->GetVel(1) * foot;
        s.east_mps = p->GetVel(2) * foot;
        s.climb_mps = -p->GetVel(3) * foot;
        s.roll_deg = p->GetEulerDeg(1);
        s.pitch_deg = p->GetEulerDeg(2);
        s.heading_deg = p->GetEulerDeg(3);
        // JSBSim sums the dry centre, translated gear, live tank contents
        // and every point load. Its structural coordinates are aft / right /
        // up in inches. Contact arms must use that same instantaneous CG.
        const auto& balance=exec.GetMassBalance()->GetXYZcg();
        s.mass_center=Vec{balance(2),balance(3),balance(1)}*(foot/12.);
        const Frame frame(s.heading_deg,s.pitch_deg,s.roll_deg);
        const auto datum=frame.world(-s.mass_center).added_to({s.latitude_deg,s.longitude_deg,s.altitude_m});
        s.latitude_deg=datum.lat;s.longitude_deg=datum.lon;s.altitude_m=datum.alt;
        s.agl_m=s.altitude_m-s.ground_m;
        s.p_rad_s = p->GetPQR(1);
        s.q_rad_s = p->GetPQR(2);
        s.r_rad_s = p->GetPQR(3);
        s.cas_mps = aux->GetVcalibratedFPS() * foot;
        s.tas_mps = aux->GetVtrueFPS() * foot;
        s.mach = aux->GetMach();
        const auto* air=exec.GetAtmosphere();
        s.static_air_c=air->GetTemperature()*5./9.-273.15;
        s.static_pressure_pa=air->GetPressure()*force/(foot*foot);
        s.sound_mps=air->GetSoundSpeed()*foot;
        s.qbar_pa = aux->Getqbar() * force / (foot * foot);
        s.alpha_deg = s.tas_mps < 1 ? 0 : aux->Getalpha() * degrees;
        s.beta_deg = s.tas_mps < 1 ? 0 : aux->Getbeta() * degrees;
        auto* accel=exec.GetAccelerations();
        s.acceleration={accel->GetBodyAccel(2)*foot,-accel->GetBodyAccel(3)*foot,-accel->GetBodyAccel(1)*foot};
        // JSBSim runs Auxiliary before Accelerations, so its own Nz belongs
        // to the step before. The load factor goes with the forces read here.
        s.nz = s.acceleration.y/gravity;
        s.angular_accel={accel->GetPQRdot(2),-accel->GetPQRdot(3),-accel->GetPQRdot(1)};
        const auto& aero=exec.GetAerodynamics()->GetForces();
        s.aero_force={aero(2)*force,-aero(3)*force,-aero(1)*force};
        s.aero_normal_n=s.aero_force.y;
        s.aero_roll_nm = exec.GetAerodynamics()->GetMoments(1)*force*foot;
        s.aero_pitch_nm = exec.GetAerodynamics()->GetMoments(2)*force*foot;
        s.aero_yaw_nm = exec.GetAerodynamics()->GetMoments(3)*force*foot;
        s.aero_drag_n = exec.GetAerodynamics()->GetvFw(1)*force;
        s.mass_kg = exec.GetMassBalance()->GetWeight() * pound;
        const auto& inertia = exec.GetMassBalance()->GetJ();
        for (int i=0; i<3; ++i) s.inertia_kg_m2[i]=inertia(i+1,i+1)*force*foot;
        s.wow = s.on_gear = gear->GetWOW();
        for(int i=0;i<type->leg_count;++i){
            const auto& support=supports[i];
            auto& leg=s.wheels[i];
            if(!support.geometry){
                auto wheel=gear->GetGearUnit(support.first);
                const bool loaded=wheel->GetWOW() && wheel->GetCompLen()>0.;
                leg={loaded?wheel->GetCompLen()*foot:0.,wheel->GetWheelRollVel()*foot,
                     loaded?std::abs(wheel->GetCompForce())*force:0.,loaded,wheel->GetSteerAngleDeg()*radians};
                if(loaded){
                    const auto& response=suspension[support.first].last;
                    leg.piston_m=response.piston_m;
                    leg.tyre_m=response.tyre_m;
                    leg.buffer_m=response.buffer_m;
                    leg.elastic_j=response.elastic_j;
                    leg.dissipation_w=response.dissipation_w;
                    leg.buffer_n=response.buffer_n;
                }
                if(loaded){
                    const auto& q=wheel->GetActingLocation();
                    leg.point=Vec{q(2),q(3),q(1)}*(foot/12.);
                    leg.force=Vec{wheel->GetBodyYForce(),-wheel->GetBodyZForce(),-wheel->GetBodyXForce()}*force;
                }
                continue;
            }
            // Resolve individual reaction arms. A tilted truck can have
            // only its rear axle in contact. Do not copy that load to the
            // other tyres or another strut sharing the brake circuit.
            leg={};
            leg.count=support.count;
            for(int k=0;k<support.count;++k){
                auto tyre=gear->GetGearUnit(support.first+k);
                auto& patch=leg.tyres[k];
                const bool loaded=tyre->GetWOW() && tyre->GetCompLen()>0.;
                patch.compression_m=loaded?tyre->GetCompLen()*foot:0.;
                patch.speed_mps=loaded?tyre->GetWheelRollVel()*foot:0.;
                patch.load_n=loaded?std::abs(tyre->GetCompForce())*force:0.;
                if(loaded){
                    const auto& response=suspension[support.first+k].last;
                    leg.piston_m+=response.piston_m/support.count;
                    leg.tyre_m+=response.tyre_m/support.count;
                    leg.buffer_m+=response.buffer_m/support.count;
                    leg.elastic_j+=response.elastic_j;
                    leg.dissipation_w+=response.dissipation_w;
                    leg.buffer_n+=response.buffer_n;
                }
                const auto& q=loaded?tyre->GetActingLocation():tyre->GetLocation();
                patch.point=Vec{q(2),q(3),q(1)}*(foot/12.);
                if(loaded)patch.force=Vec{tyre->GetBodyYForce(),-tyre->GetBodyZForce(),-tyre->GetBodyXForce()}*force;
                leg.down|=loaded;
                leg.compression_m+=patch.compression_m/support.count;
                leg.load_n+=patch.load_n;
                leg.speed_mps+=patch.speed_mps*patch.load_n;
                leg.steer_rad=tyre->GetSteerAngleDeg()*radians;
            }
            if(leg.load_n>0.)leg.speed_mps/=leg.load_n;
        }
        s.fuel_kg=0.;
        for(int i=0;i<3;++i){
            s.tanks_kg[i] = prop->GetTank(i)->GetContents()*pound;
            s.fuel_kg += s.tanks_kg[i];
        }
        const rotor::Air inlet_air{s.static_pressure_pa,s.static_air_c+273.15,s.tas_mps,s.mach};
        for(int i=0;i<engine_count;++i)read_engine(i,s.engines[i],inlet_air,elapsed);
        if (!std::isfinite(s.altitude_m + s.tas_mps + s.pitch_deg + s.roll_deg + s.nz))
            throw std::runtime_error("Non-finite flight state");
    }
    void read_engine(int i,EngineState& e,const rotor::Air& air,double elapsed=fixed_dt){
        if(released[i]){e={};return;}
        if(auto* turbine=turbines[i]){
            auto& own=shafts[i];
            // FGTurbine's off phase also seeks an empirical windmill
            // speed. Return the physically integrated speeds to the
            // property tree before any accessory samples the next step.
            if(own.inertial && !turbine->GetRunning()){
                own.n1->setDoubleValue(own.fan);
                own.n2->setDoubleValue(own.core);
            }
            e=turbine_state(*turbine,type->units[i]);
            const auto& d=*own.design;
            if(own.gas_k<=0.){
                // Initial trim can go directly into an unlit coast.
                // Seed the hot section from the same steady cycle so
                // the first cut-off frame cannot start at ambient.
                const double lever=unit((e.n2-d.fit.idle_n2)/(100.-d.fit.idle_n2));
                own.gas_k=e.running?rotor::advance(d,{e.n1,e.n2,air.total_k()},air,
                                                {true,false,lever},0.).egt_k:air.total_k();
            }
            e.egt_c=own.gas_k-273.15;
            auto& pump=gallery[i];
            pump.step(d.fit.dry_kg,d.core*(d.work+d.lp_work),e.n2*.01,e.egt_c+273.15,air,e.running,elapsed);
            e.oil_k=pump.temperature_k;
            e.oil_psi=pump.gauge_psi();
            e.augment_fraction=e.afterburner?own.header.fraction:0.;
            e.augment_in_kg_s=own.header.metered_kg_s;
            e.augment_burn_kg_s=own.header.burned_kg_s;
            e.augment_purge_kg_s=own.header.purged_kg_s;
            e.header_kg=own.header.stored_kg;
            return;
        }
        const auto& fit=type->units[i];
        const auto* engine=exec.GetPropulsion()->GetEngine(i);
        const auto* rotor=rotors[i];
        if(fit.paired && rotor->GetCtFactor()==0.){e={};return;}
        const double previous_k=e.egt_c+273.15;
        e.shaft_rpm=rotor->GetRPM();
        e.prop_angle=std::remainder(e.prop_angle+e.shaft_rpm*elapsed*std::numbers::pi/30.*fit.sense,
                                    2.*std::numbers::pi);
        e.blade_deg=rotor->GetPitch();
        e.torque_nm=rotor->GetTorque()*force*foot;
        e.thrust_n=engine->GetThrust()*force;
        e.fuel_kg_h=engine->getFuelFlow_pph()*pound;
        e.running=engine->GetRunning();
        e.n1=100.*e.shaft_rpm/fit.rpm;
        if(auto* p=radial[i]){
            e.n2=e.n1;
            e.shaft_kw=p->GetPowerAvailable()*force*foot*.001;
            e.egt_c=(p->getExhaustGasTemp_degF()-32.)/1.8;
            e.manifold_inhg=p->getManifoldPressure_inHg();
            e.head_temp_c=(p->getCylinderHeadTemp_degF()-32.)/1.8;
        } else {
            e.n2=shaft[i]->GetN1();
            e.shaft_kw=shaft[i]->GetPowerAvailable()*force*foot*.001;
            e.egt_c=shaft[i]->GetITT();
        }
        // The geared unit uses JSBSim's disc inertia, pitch, blade torque
        // and shaft friction, including during free rotation. Shaft mass
        // and core airflow are estimates from installed power and drive.
        const double mass=fit.rated_kw*(radial[i]?.62:.28);
        const double air_flow=fit.rated_kw*(radial[i]?.0012:.005);
        if(!e.running && !engine->GetStarter()){
            e.n2=e.n1;
            const double ventilated=air_flow*air.density()/1.225*std::max(e.n1*.01,air.tas_mps/rotor::design_axial);
            if(shafts[i].gas_k>0.)e.egt_c=rotor::exchange(mass,air_flow,ventilated,previous_k,air)
                .step(previous_k,air.total_k(),elapsed)-273.15;
        }
        shafts[i].gas_k=e.egt_c+273.15;
        gallery[i].step(mass,fit.rated_kw*1000.,e.n2*.01,shafts[i].gas_k,air,e.running,elapsed);
        e.oil_k=gallery[i].temperature_k;
        e.oil_psi=gallery[i].gauge_psi();
    }
};

Dynamics::Dynamics(const std::string& root, const Start& setup)
    : impl_(std::make_unique<Impl>()) {
    try {
        impl_->load(root, setup);
    } catch (const std::string& e) {
        throw std::runtime_error(e);
    } catch (const char* e) {
        throw std::runtime_error(e);
    }
}
Dynamics::~Dynamics() = default;
const FlightState& Dynamics::state() const noexcept { return impl_->s; }
Vec Dynamics::tank_position(int index)const{
    if(index<0 || index>=3)throw std::invalid_argument("Missing tank");
    if(const auto& released=impl_->released_tank[index])return *released;
    const auto& point=impl_->exec.GetPropulsion()->GetTank(index)->GetXYZ();
    return Vec{point(2),point(3),point(1)}*(foot/12.);
}

const FlightState& Dynamics::open(const AeroCondition& aero){
    impl_->set_aero(aero);
    impl_->derive();
    return impl_->s;
}
void Dynamics::release_tank(int index,std::optional<Vec> carried_at){
    if(index<0 || index>=3)throw std::invalid_argument("Missing tank");
    if(impl_->released_tank[index])return;
    // FGTank::GetXYZ interpolates back to the fixed drain when emptied.
    // Clearing the JSB mass must not move a departed tank to that point.
    impl_->released_tank[index]=carried_at?*carried_at:tank_position(index);
    auto* tank=impl_->exec.GetPropulsion()->GetTank(index);
    tank->SetPriority(0);
    tank->SetContents(0.);
    impl_->set_fuel_inertia();
    impl_->balance_pending=true;
}

void Dynamics::residual_engine(int index,FlightState& f,const Actuators& controls,Vec air,double density){
    auto& d=*impl_;
    if(index<0 || index>=d.engine_count || d.released[index])
        throw std::invalid_argument("No engine at this station");
    auto* engine=d.exec.GetPropulsion()->GetEngine(index);
    // The engine maps read altitude and Mach from the property tree.
    // Update the auxiliary air data at this inlet only. Keep the last
    // whole-aircraft solution in d.s as the unmodified reference polar.
    auto* aux=d.exec.GetAuxiliary();
    d.exec.GetPropagate()->SetAltitudeASLmeters(f.altitude_m);
    auto& flow=aux->in;
    flow.vUVW=JSBSim::FGColumnVector3(-air.z,air.x,-air.y)*(1./foot);
    flow.TotalWindNED.InitMatrix();
    flow.Pressure=f.static_pressure_pa*(foot*foot/force);
    flow.Density=density*(foot*foot*foot*foot/force);
    flow.SoundSpeed=f.sound_mps/foot;
    flow.Temperature=(273.15+f.static_air_c)*1.8;
    flow.DistanceAGL=f.agl_m/foot;
    aux->Run(false);
    auto& inlet=d.exec.GetPropulsion()->in;
    inlet.TotalDeltaT=fixed_dt;
    inlet.Pressure=flow.Pressure;
    inlet.PressureRatio=f.static_pressure_pa/101325.;
    inlet.Temperature=flow.Temperature;
    inlet.Density=flow.Density;
    inlet.DensityRatio=density/1.225;
    inlet.Soundspeed=flow.SoundSpeed;
    inlet.TotalPressure=aux->GetTotalPressure();
    inlet.Vc=aux->GetVcalibratedKTS();
    inlet.Vt=aux->GetVt();
    inlet.qbar=aux->Getqbar();
    inlet.TAT_c=aux->GetTAT_C();
    inlet.AeroUVW=flow.vUVW;
    inlet.AeroPQR=JSBSim::FGColumnVector3(f.p_rad_s,f.q_rad_s,f.r_rad_s);
    inlet.PQRi=inlet.AeroPQR;
    inlet.alpha=aux->Getalpha();
    inlet.beta=aux->Getbeta();
    inlet.H_agl=flow.DistanceAGL;
    const auto& cmd=controls.engines[index];
    inlet.ThrottlePos[index]=inlet.ThrottleCmd[index]=std::clamp(cmd.power,0.,2.);
    engine->SetStarter(cmd.starter);
    if(auto* turbine=d.turbines[index]){
        turbine->SetCutoff(cmd.cutoff);
        d.inlet_factor[index]=std::max(0.,cmd.inlet_factor);
        // The air that reaches this engine, not the last speed of the airframe.
        const double speed=air.length();
        inlet.ThrottlePos[index]=inlet.ThrottleCmd[index]=d.turn(index,
            {f.static_pressure_pa,f.static_air_c+273.15,std::max(0.,-air.z),speed/std::max(1.,f.sound_mps),
             std::min(1.2,d.inlet_factor[index])},cmd);
        turbine->SetBleedDemand(cmd.bleed_fraction);
    }else{
        // The full flight-control model has stopped. Copy the actual
        // pitch, mixture and feather commands to the same shaft solver.
        d.prepare_rotor(index,cmd.power,cmd.cutoff,air.length());
        const auto* fcs=d.exec.GetFCS();
        inlet.PropAdvance[index]=fcs->GetPropAdvanceCmd(index);
        inlet.PropFeather[index]=fcs->GetPropFeather(index);
        if(d.radial[index])inlet.MixturePos[index]=fcs->GetMixturePos(index);
    }
    // Only the residual body's inventory is live after handover. Keep the
    // same source list and priority order as FGPropulsion::ConsumeFuel.
    std::array<int,3> priorities{};
    for(unsigned j=0;j<engine->GetNumSourceTanks();++j){
        const auto tank=engine->GetSourceTank(j);
        if(tank<priorities.size())priorities[tank]=controls.tank_priority[tank];
    }
    auto first_priority=[&]{
        int first=4;
        for(int j=0;j<3;++j)if(priorities[j]>0 && f.tanks_kg[j]>0.)
            first=std::min(first,priorities[j]);
        return first;
    };
    const bool dry=first_priority()>3;
    engine->SetStarved(dry);
    engine->Calculate();
    auto& state=f.engines[index];
    d.read_engine(index,state,{f.static_pressure_pa,f.static_air_c+273.15,air.length(),
                               air.length()/std::max(1.,f.sound_mps)});
    const double request=dry || cmd.cutoff?0.:std::max(0.,engine->CalcFuelNeed()*pound);
    double pending=request;
    for(int pass=0;pass<3 && pending>1.e-12;++pass){
        const auto first=first_priority();
        if(first>3)break;
        int n=0;
        for(int i=0;i<3;++i)if(priorities[i]==first && f.tanks_kg[i]>0.)++n;
        const double share=pending/n;
        for(int i=0;i<3;++i)if(priorities[i]==first){
            const double paid=std::min(share,f.tanks_kg[i]);
            f.tanks_kg[i]-=paid;
            pending-=paid;
        }
    }
    state.fuel_kg_h=(request-pending)*3600./fixed_dt;
    if(request>0.){
        const double share=unit(1.-pending/request);
        state.thrust_n*=share;
        state.torque_nm*=share;
    }
}
void Dynamics::release_engine(int index){
    auto& d=*impl_;
    if(d.released.at(index))return;
    d.released[index]=true;
    d.s.engines[index]={};
    if(auto* turbine=d.turbines[index]){
        // Rotor speed and stored energy have already transferred to the
        // detached body. Do not windmill or burn fuel on the parent too.
        turbine->ResetToIC();
        turbine->SetStarter(false);
        turbine->SetRunning(false);
        turbine->SetCutoff(true);
        return;
    }
    auto* rotor=d.rotors.at(index);
    if(!rotor)return;
    // A stopped engine can still windmill. A gearbox carried away with a
    // released wing can no longer exchange momentum or fuel with the
    // parent FDM. Clear that engine's residual flow without touching the
    // other tanks or discarding the whole aircraft state.
    if(auto* drive=d.shaft[index]){
        drive->ResetToIC();
        drive->SetPhase(JSBSim::FGTurboProp::tpOff);
        drive->SetCutoff(true);
    }else if(auto* piston=d.radial[index]){
        piston->ResetToIC();
        piston->SetMagnetos(0);
        piston->SetRunning(false);
    }
    rotor->SetRPM(0.);
    rotor->SetCtFactor(0.);
    rotor->SetCpFactor(0.);
}
void Dynamics::propeller_contact(int index,double rpm,std::array<double,2> rows){
    auto& d=*impl_;
    auto* rotor=d.rotors.at(index);
    if(!rotor || !d.type->units.at(index).paired || rotor->GetCtFactor()==0.)return;
    const double load=.5*(rows[0]+rows[1]);
    // Area-weighted lifting material and the differential reaction
    // change together. A destroyed gearbox has a separate zero factor.
    rotor->SetRPM(rpm);
    rotor->SetCtFactor(std::max(.000001,load));
    rotor->SetCpFactor(load);
    rotor->SetSense((rows[0]-rows[1])/std::max(.01,rows[0]+rows[1]));
    d.s.engines[index].shaft_rpm=rpm;
}
double Dynamics::refill(int index,double requested_kg){
    if(index<0 || index>=3 || !std::isfinite(requested_kg) || requested_kg<=0.)return 0.;
    if(impl_->released_tank[index])return 0.;
    auto* tank=impl_->exec.GetPropulsion()->GetTank(index);
    const double before=tank->GetContents();
    if(before>=tank->GetCapacity())return 0.;
    tank->SetContents(std::min(tank->GetCapacity(),before+requested_kg/pound));
    return std::clamp((tank->GetContents()-before)*pound,0.,requested_kg);
}
double Dynamics::transfer_fuel(int from,int to,double requested_kg){
    if(from<0 || from>2 || to==from || !(requested_kg>0.))return 0.;
    auto& d=*impl_;
    auto* donor=d.exec.GetPropulsion()->GetTank(from);
    const double before=donor->GetContents()*pound;
    const double kg=refill(to,std::min(before,requested_kg));
    if(kg<=0.)return 0.;
    donor->SetContents((before-kg)/pound);
    d.s.tanks_kg[from]-=kg;
    d.s.tanks_kg[to]+=kg;
    return kg;
}
const FlightState& Dynamics::step(const Actuators& a, double ground) {
    impl_->step(a, ground);
    return state();
}

void Dynamics::weather_pressure(double hpa){
    impl_->exec.GetAtmosphere()->SetPressureSL(JSBSim::FGAtmosphere::eMillibars,hpa);
}
void Dynamics::weather_temperature(double temperature_c,double surface_m){
    impl_->exec.GetAtmosphere()->SetTemperature(temperature_c,surface_m/foot,JSBSim::FGAtmosphere::eCelsius);
}
void Dynamics::impulse(Vec offset,Vec impulse) {
    if(!offset.finite() || !impulse.finite())throw std::invalid_argument("Invalid impulse");
    auto& f=impl_->exec;
    auto* body=f.GetPropagate();
    const Vec dv=impulse/std::max(1.,impl_->s.mass_kg);
    const Vec moment=(offset-impl_->s.mass_center).cross(impulse);
    const JSBSim::FGColumnVector3 arm(-moment.z/(force*foot),moment.x/(force*foot),-moment.y/(force*foot));
    const auto delta=f.GetMassBalance()->GetJinv()*arm;
    const auto v=body->GetUVW();
    const auto omega=body->GetPQR();
    body->SetUVW(1,v(1)-dv.z/foot);
    body->SetUVW(2,v(2)+dv.x/foot);
    body->SetUVW(3,v(3)-dv.y/foot);
    for(int i=1;i<=3;++i)body->SetPQR(i,omega(i)+delta(i));
}

void Dynamics::attach(double mass,Vec center,Vec half){
    if(!(mass>0.) || !std::isfinite(mass))throw std::invalid_argument("Invalid attached mass");
    transfer_mass(-mass,center,half,-1);
}
void Dynamics::shed(double mass,Vec center,Vec half,int tank){
    if(!(mass>0.))throw std::invalid_argument("Invalid separated mass");
    transfer_mass(mass,center,half,tank);
    impl_->balance_pending=true;
}
void Dynamics::erode(double mass,Vec center,Vec half){
    if(!(mass>0.))throw std::invalid_argument("Invalid eroded mass");
    auto& d=*impl_;
    const auto old=d.cg;
    transfer_mass(mass,center,half,-1);
    if(d.balance_pending)return;
    // Keep the continuous erosion model between contacts. If a connected
    // section tears off in this same pass, its balance covers the whole
    // transfer, including this increment already applied at the dry CG.
    auto* body=d.exec.GetPropagate();
    const Vec omega{body->GetPQR(2),-body->GetPQR(3),-body->GetPQR(1)};
    const auto dv=omega.cross(d.cg-old);
    d.change_velocity(dv);
    d.erosion_dv+=dv;
}
void Dynamics::transfer_mass(double mass,Vec center,Vec half,int tank) {
    // Parallel axis theorem, in the current structural reference frame.
    // Fuel and pylons remain JSBSim point masses and are handled separately.
    auto& d=*impl_;
    if (!std::isfinite(mass) || !center.finite() || !half.finite() || mass>=d.dry_mass*.98)
        throw std::invalid_argument("Invalid separated mass");
    const double remaining=d.dry_mass-mass;
    const double reduced=d.dry_mass*mass/remaining;
    const Vec r=center-d.cg;
    const double x=-r.z,y=r.x,z=-r.y;
    auto& j=d.principal;
    auto& p=d.products;
    j[0]-=reduced*(y*y+z*z)+mass*(half.x*half.x+half.y*half.y)/3.;
    j[1]-=reduced*(x*x+z*z)+mass*(half.z*half.z+half.y*half.y)/3.;
    j[2]-=reduced*(x*x+y*y)+mass*(half.z*half.z+half.x*half.x)/3.;
    p[0]+=reduced*x*y;p[1]+=reduced*x*z;p[2]+=reduced*y*z;
    d.cg=(d.cg*d.dry_mass-center*mass)/remaining;
    d.dry_mass=remaining;
    // A low-order box can overestimate the inertia near a tapered tip.
    // Keep the calibrated residual tensor strictly positive definite.
    for(int k=0;k<3;++k) j[k]=std::max(.15*d.baseline[k],j[k]);
    const auto bound=[](double a,double b,double cross){
        const double limit=std::sqrt(a*b)*.31;
        return std::clamp(cross,-limit,limit);
    };
    p[0]=bound(j[0],j[1],p[0]);p[1]=bound(j[0],j[2],p[1]);p[2]=bound(j[1],j[2],p[2]);
    auto* mb=d.exec.GetMassBalance();
    mb->SetEmptyWeight(remaining/pound);
    const auto shifted=d.cg+d.gear_shift;
    mb->SetBaseCG(JSBSim::FGColumnVector3(shifted.z,shifted.x,shifted.y)*(12./foot));
    if(tank>=0 && tank<3)release_tank(tank);
    else d.set_fuel_inertia();
}

std::optional<Start> Dynamics::trim(const std::string& model_root,const Start& start,TrimProfile profile) {
    if (!start.hot || !start.airborne || start.tas_mps<40 || start.fuel<=0 ||
        std::abs(start.climb_mps)>=start.tas_mps || std::abs(start.roll_deg)>.01)
        return std::nullopt;
    Dynamics probe(model_root, start);
    auto& exec = probe.impl_->exec;
    const double gamma = std::asin(start.climb_mps/start.tas_mps)*degrees;
    // Unknowns are alpha (degrees), throttle, and elevator bias. Re-evaluate
    // zero-step forces using FlightGear itself, including CG and propulsion.
    using Vector = std::array<double,3>;
    Vector x = {start.pitch_deg-gamma, start.starting_power, start.elevator_bias};
    Start result=start;
    bool corrected=false,short_of_thrust=false,held=false;
    // Flap and slat lift changes with the incidence that it alters itself.
    // Evaluate the loaded wing again until the two agree.
    int passes=start.initial_flaps>0.?4:1;
    // On a tailless wing the pitch control is part of the loaded wing. Its
    // effect on the balance exists only in the wing solution itself, so that
    // solution has to follow every trial.
    const bool elevons=airframe(start.aircraft).elevons();
    auto residual = [&](const Vector& v) -> Vector {
        exec.GetIC()->SetAlphaDegIC(v[0]);
        exec.GetFCS()->SetThrottleCmd(-1,v[1]);
        exec.GetFCS()->SetDeCmd(-v[2]);
        if(corrected && elevons){
            if (!exec.RunIC()) throw std::runtime_error("Trim evaluation failed");
            probe.impl_->read(0.);
            Start trial=start;
            trial.pitch_deg=v[0]+gamma;trial.starting_power=v[1];trial.elevator_bias=v[2];
            result.steady_air=profile(trial,probe.impl_->s);
            probe.impl_->set_aero(result.steady_air);
        }
        if (!exec.RunIC()) throw std::runtime_error("Trim evaluation failed");
        probe.impl_->settle_rotors(v[1]);
        auto accelerations = exec.GetAccelerations();
        return {accelerations->GetUVWdot(3)*foot, accelerations->GetUVWdot(1)*foot,
                accelerations->GetPQRdot(2)};
    };
    if(profile && start.initial_flaps>0.){
        residual(x);
        probe.impl_->read(0.);
        result.steady_air=profile(result,probe.impl_->s);
        probe.impl_->set_aero(result.steady_air);
        corrected=true;
    }
    for (int iteration=0; iteration<(start.initial_flaps>0.?60:corrected?20:12); ++iteration) {
        auto error = residual(x);
        if(short_of_thrust && error[1]>0.)short_of_thrust=false;
        const bool solved=std::abs(error[0])<.0005 && (short_of_thrust || std::abs(error[1])<.0005) && std::abs(error[2])<.00005;
        // The wing loads of the first guess may ask for more elevator than
        // there is. The solution then rests on that limit, with loads that
        // belong to another incidence. Evaluate them where it stands.
        if (solved || (held && passes>0)) {
            held=false;
            result.unbalanced_mps2=short_of_thrust?error[1]:0.;
            result.pitch_deg = x[0]+gamma;
            result.starting_power = x[1];
            result.elevator_bias = x[2];
            // The registered mass curve already represents a settled
            // load. Initialise the communicating cells at the same support
            // acceleration, then pass *changes* of their moment to the FDM.
            result.settled_gravity=Frame(result.heading_deg,result.pitch_deg,result.roll_deg).body({0.,-1.,0.});
            if(profile && passes>0 && (!corrected || start.initial_flaps>0.)){
                --passes;
                // Evaluate loaded equilibrium once after the rigid-body solve.
                // Hold the resulting increments fixed while differentiating
                // the same three equations again. No sortie time elapses.
                probe.impl_->read(0.);
                result.steady_air=profile(result,probe.impl_->s);
                probe.impl_->set_aero(result.steady_air);
                corrected=true;
                continue;
            }
            return result;
        }
        // One-sided difference Jacobian and a pivoted 3x3 solve.
        double m[3][4]{};
        for(int col=0;col<3;++col) {
            Vector trial=x;
            // JSBSim interprets any command above 1 as an augmentation
            // request with its own 0..1 scale. Probing 1.0001 therefore
            // sampled almost idle thrust on a dry engine. Stay on the
            // same continuous branch when trim reaches the upper bound.
            const double stride=col==0 ? .01 : .0001;
            const double h=col==1 && x[1]+stride>1.?-stride:stride;
            trial[col] += h;
            auto diff = residual(trial);
            for(int row=0;row<3;++row) m[row][col]=(diff[row]-error[row])/h;
            m[col][3] = -error[col];
        }
        // Full dry thrust and still slowing down. Lift and pitch have a
        // balance of their own. Hold the lever and solve those two, because
        // a start without them would throw the aircraft into a pull.
        if(short_of_thrust){
            for(int col=0;col<4;++col)m[1][col]=0.;
            m[1][1]=1.;
        }
        for(int col=0;col<3;++col) {
            for(int row=col+1;row<3;++row)
                if (std::abs(m[row][col])>std::abs(m[col][col])) std::swap(m[row],m[col]);
            const double pivot=m[col][col];
            if (std::abs(pivot)<1.e-9) return std::nullopt;
            for(int j=col;j<=3;++j) m[col][j] /= pivot;
            for(int row=0;row<3;++row) {
                if (row==col) continue;
                const double factor=m[row][col];
                for(int j=col;j<=3;++j) m[row][j] -= factor*m[col][j];
            }
        }
        if(x[1]>=1. && m[1][3]>0.)short_of_thrust=true;
        const Vector before=x;
        for(int i=0;i<3;++i) x[i]+=m[i][3];
        if(!std::isfinite(x[0]+x[1]+x[2])) return std::nullopt;
        x[0] = std::clamp(x[0], -5., airframe(start.aircraft).critical_aoa_deg*.85);
        x[1] = std::clamp(x[1], .025, 1.);
        // Trim carries the steady part of the pitch control, the elevator the
        // rest. Its remaining travel stays free for control.
        x[2] = std::clamp(x[2], -.6, .6);
        held=profile && start.initial_flaps>0. && std::abs(x[0]-before[0])+std::abs(x[1]-before[1])+std::abs(x[2]-before[2])<1.e-5;
    }
    return std::nullopt;
}

} // namespace aircombat
