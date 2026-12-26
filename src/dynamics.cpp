// SPDX-License-Identifier: GPL-3.0-or-later
#include <cfloat>
#include <aircombat/dynamics.hpp>
#include <aircombat/math.hpp>

#include <FGFDMExec.h>
#include <initialization/FGInitialCondition.h>
#include <models/FGAccelerations.h>
#include <models/FGAerodynamics.h>
#include <models/atmosphere/FGWinds.h>
#include <models/FGAuxiliary.h>
#include <models/FGFCS.h>
#include <models/FGGroundReactions.h>
#include <models/FGMassBalance.h>
#include <models/FGPropulsion.h>
#include <models/propulsion/FGTurbine.h>
#include <models/propulsion/FGTank.h>

#include <algorithm>
#include <cmath>
#include <numbers>
#include <stdexcept>

namespace aircombat {
namespace {
#include "aircraft/specs.inc"
constexpr double foot = .3048;
constexpr double pound = .45359237;
constexpr double force = 4.4482216152605;
constexpr double degrees = 180. / std::numbers::pi;

double unit(double x) { return std::clamp(x, 0., 1.); }
double norm(double x) { return std::clamp(x, -1., 1.); }
} // namespace

const Airframe& airframe(std::string_view id) {
    for (const auto& a : airframes) if (a.id == id) return a;
    throw std::invalid_argument("No flight model for " + std::string(id));
}

struct Dynamics::Impl {
    JSBSim::FGFDMExec exec;
    FlightState s{};
    std::array<JSBSim::FGTurbine*, max_engines> turbines{};
    int engine_count = 0;
    std::array<double, 2> stores{-1,-1};
    double dry_mass=0;
    Vec cg{};
    std::array<double,3> principal{}, baseline{};
    std::array<double,3> products{};

    void load(const std::string& root, const Start& setup) {
        const auto& spec = airframe(setup.aircraft);
        dry_mass = spec.dry_mass;
        baseline = principal = spec.inertia;
        exec.SetDebugLevel(0);
        exec.SetRootDir(SGPath(root));
        exec.SetAircraftPath(SGPath("aircraft"));
        exec.SetEnginePath(SGPath("engine"));
        exec.SetSystemsPath(SGPath("systems"));
        exec.Setdt(fixed_dt);
        if (!exec.LoadModel(setup.aircraft))
            throw std::runtime_error("Loading flight model failed: " + setup.aircraft);

        auto prop = exec.GetPropulsion();
        engine_count=spec.engine_count;
        if (engine_count<1 || engine_count>max_engines || int(prop->GetNumEngines())!=engine_count ||
            prop->GetNumTanks()!=3 ||
            exec.GetGroundReactions()->GetNumGearUnits()!=3)
            throw std::runtime_error("Unexpected powerplant or gear layout");
        for (int i=0; i<engine_count; ++i) {
            turbines[i] = dynamic_cast<JSBSim::FGTurbine*>(prop->GetEngine(i));
            if (!turbines[i]) throw std::runtime_error("Expected turbine engines");
        }
        for (int i=0; i<3; ++i) {
            auto tank = prop->GetTank(i);
            tank->SetContents(tank->GetCapacity() * unit(setup.fuel));
        }
        set_stores(setup.store_kg/2, setup.store_kg/2);
        auto ic = exec.GetIC();
        ic->SetLongitudeDegIC(setup.longitude_deg);
        ic->SetGeodLatitudeDegIC(setup.latitude_deg);
        ic->SetTerrainElevationFtIC(setup.ground_m / foot);
        if (setup.airborne) ic->SetAltitudeASLFtIC(setup.altitude_m / foot);
        else ic->SetAltitudeAGLFtIC((spec.gear_height_m-.105) / foot);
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
            ic->SetVgroundFpsIC(0);
        }
        ic->SetWindNEDFpsIC(setup.wind_north_mps / foot, setup.wind_east_mps / foot, 0);
        auto fcs = exec.GetFCS();
        fcs->SetDeCmd(-setup.elevator_bias);
        fcs->SetGearPos(setup.airborne ? 0 : 1);
        fcs->SetGearCmd(setup.airborne ? 0 : 1);
        fcs->SetLBrake(setup.airborne ? 0 : 1);
        fcs->SetRBrake(setup.airborne ? 0 : 1);
        if (!exec.RunIC()) throw std::runtime_error("Invalid flight initial conditions");

        // FGTurbine uses its zero-step trim phase to seed both spool speeds.
        // A cold start must go through tpSpinUp and tpStart in real time.
        if (setup.hot && setup.fuel > 0) {
            for (int i=0; i<engine_count; ++i) {
                turbines[i]->SetRunning(true);
                fcs->SetThrottleCmd(i, setup.airborne ? unit(setup.starting_power) : 0);
            }
        }
        // Resolve the zero-time trim phase before accepting the pilot's
        // first input. Otherwise that input can seed an instant full spool.
        if (!exec.Run()) throw std::runtime_error("Engine initialization failed");
        exec.Setsim_time(0.);
        read();
    }

    void set_stores(double left, double right) {
        if (stores[0]==left && stores[1]==right) return;
        stores = {left,right};
        exec.SetPropertyValue("inertia/pointmass-weight-lbs[0]", left/pound);
        exec.SetPropertyValue("inertia/pointmass-weight-lbs[1]", right/pound);
        exec.SetPropertyValue("ac/stores-drag", .000009 * (left+right));
    }

    void step(const Actuators& a, double ground) {
        exec.GetPropagate()->SetTerrainElevation(ground / foot);
        exec.GetWinds()->SetGustNED(a.gust_north/foot,a.gust_east/foot,-a.gust_up/foot);
        auto fcs = exec.GetFCS();
        fcs->SetDaCmd(norm(a.roll));
        fcs->SetDeCmd(-norm(a.pitch));
        fcs->SetDrCmd(-norm(a.yaw));
        fcs->SetDsCmd(norm(a.steer));
        fcs->SetLBrake(unit(a.brake));
        fcs->SetRBrake(unit(a.brake));
        fcs->SetGearCmd(unit(a.gear));
        fcs->SetGearPos(unit(a.gear));
        for(int i=0;i<3;++i)
            exec.GetGroundReactions()->GetGearUnit(i)->SetStrutConnected(a.strut_connected[i]);
        fcs->SetDfCmd(unit(a.flaps));
        fcs->SetDsbCmd(unit(a.speed_brake));
        for (int i=0; i<engine_count; ++i) {
            auto& command = a.engines[i];
            fcs->SetThrottleCmd(i, std::clamp(command.power, 0., 2.));
            turbines[i]->SetStarter(command.starter);
            turbines[i]->SetCutoff(command.cutoff);
        }
        set_stores(a.left_store_kg, a.right_store_kg);
        for (int i=0; i<3; ++i) {
            if (a.leak_kg_s[i]>0) {
                auto* tank = exec.GetPropulsion()->GetTank(i);
                tank->SetContents(std::max(0., tank->GetContents()-a.leak_kg_s[i]*fixed_dt/pound));
            }
        }
        exec.SetPropertyValue("ac/lift-scale", a.aero.lift);
        exec.SetPropertyValue("ac/tail-eff", a.aero.tail);
        exec.SetPropertyValue("ac/fin-eff", a.aero.fin);
        exec.SetPropertyValue("ac/roll-eff", a.aero.roll);
        exec.SetPropertyValue("ac/damage-drag", a.aero.drag);
        exec.SetPropertyValue("ac/roll-bias", a.aero.roll_bias);
        exec.SetPropertyValue("ac/yaw-bias", a.aero.yaw_bias);
        exec.SetPropertyValue("ac/pitch-bias", a.aero.pitch_bias);
        if (!exec.Run()) throw std::runtime_error("Flight integration ended");
        read();
    }

    void read() {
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
        s.p_rad_s = p->GetPQR(1);
        s.q_rad_s = p->GetPQR(2);
        s.r_rad_s = p->GetPQR(3);
        s.cas_mps = aux->GetVcalibratedFPS() * foot;
        s.tas_mps = aux->GetVtrueFPS() * foot;
        s.mach = aux->GetMach();
        s.qbar_pa = aux->Getqbar() * force / (foot * foot);
        s.alpha_deg = s.tas_mps < 1 ? 0 : aux->Getalpha() * degrees;
        s.beta_deg = s.tas_mps < 1 ? 0 : aux->Getbeta() * degrees;
        s.nz = aux->GetNz();
        s.aero_normal_n = -exec.GetAerodynamics()->GetForces(3)*force;
        s.aero_roll_nm = exec.GetAerodynamics()->GetMoments(1)*force*foot;
        s.aero_pitch_nm = exec.GetAerodynamics()->GetMoments(2)*force*foot;
        s.mass_kg = exec.GetMassBalance()->GetWeight() * pound;
        const auto& inertia = exec.GetMassBalance()->GetJ();
        for (int i=0; i<3; ++i) s.inertia_kg_m2[i]=inertia(i+1,i+1)*force*foot;
        s.wow = gear->GetWOW();
        s.fuel_kg = 0;
        for (int i=0; i<3; ++i) {
            auto wheel = gear->GetGearUnit(i);
            // FGLGear computes StrutForce only for a load-bearing contact.
            // In free flight it may still contain the previous touchdown's
            // force, or have no value yet for an airborne initial condition.
            const bool loaded=wheel->GetWOW() && wheel->GetCompLen()>0.;
            s.wheels[i] = {loaded ? wheel->GetCompLen()*foot : 0., wheel->GetWheelRollVel()*foot,
                           loaded ? std::abs(wheel->GetCompForce())*force : 0., loaded};
            s.tanks_kg[i] = prop->GetTank(i)->GetContents()*pound;
            s.fuel_kg += s.tanks_kg[i];
        }
        for (int i=0; i<engine_count; ++i) {
            auto e = turbines[i];
            s.engines[i] = {e->GetN1(), e->GetN2(), e->GetEGT(), e->getOilPressure_psi(),
                            e->GetThrust()*force, e->getFuelFlow_pph()*pound, e->GetNozzle(),
                            e->GetRunning(), e->GetAugmentation()};
        }
        if (!std::isfinite(s.altitude_m + s.tas_mps + s.pitch_deg + s.roll_deg + s.nz))
            throw std::runtime_error("Non-finite flight state");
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
const FlightState& Dynamics::step(const Actuators& a, double ground) {
    impl_->step(a, ground);
    return state();
}

void Dynamics::impulse(Vec offset,Vec impulse) {
    if(!offset.finite() || !impulse.finite())throw std::invalid_argument("Invalid impulse");
    auto& f=impl_->exec;
    auto* body=f.GetPropagate();
    const Vec dv=impulse/std::max(1.,impl_->s.mass_kg);
    const Vec moment=(offset-impl_->cg).cross(impulse);
    const JSBSim::FGColumnVector3 arm(-moment.z/(force*foot),moment.x/(force*foot),-moment.y/(force*foot));
    const auto delta=f.GetMassBalance()->GetJinv()*arm;
    const auto v=body->GetUVW();
    const auto omega=body->GetPQR();
    body->SetUVW(1,v(1)-dv.z/foot);
    body->SetUVW(2,v(2)+dv.x/foot);
    body->SetUVW(3,v(3)-dv.y/foot);
    for(int i=1;i<=3;++i)body->SetPQR(i,omega(i)+delta(i));
}

void Dynamics::shed(double mass,Vec center,Vec half,int tank) {
    // Parallel axis theorem, in the current structural reference frame.
    // Fuel and pylons remain JSBSim point masses and are handled separately.
    auto& d=*impl_;
    if (!(mass>0) || !center.finite() || !half.finite() || mass>=d.dry_mass*.98)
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
    mb->SetBaseCG(JSBSim::FGColumnVector3(d.cg.z,d.cg.x,d.cg.y)*(12./foot));
    mb->SetAircraftBaseInertias(JSBSim::FGMatrix33(j[0],p[0],p[1],p[0],j[1],p[2],p[1],p[2],j[2])*(1./(force*foot)));
    if(tank>=0 && tank<3)d.exec.GetPropulsion()->GetTank(tank)->SetContents(0);
}

std::optional<Start> Dynamics::trim(const std::string& model_root, const Start& start) {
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
    auto residual = [&](const Vector& v) -> Vector {
        exec.GetIC()->SetAlphaDegIC(v[0]);
        exec.GetFCS()->SetThrottleCmd(-1,v[1]);
        exec.GetFCS()->SetDeCmd(-v[2]);
        if (!exec.RunIC()) throw std::runtime_error("Trim evaluation failed");
        auto accelerations = exec.GetAccelerations();
        return {accelerations->GetUVWdot(3)*foot, accelerations->GetUVWdot(1)*foot,
                accelerations->GetPQRdot(2)};
    };
    for (int iteration=0; iteration<9; ++iteration) {
        auto error = residual(x);
        if (std::abs(error[0])<.0005 && std::abs(error[1])<.0005 && std::abs(error[2])<.00005) {
            Start result = start;
            result.pitch_deg = x[0]+gamma;
            result.starting_power = x[1];
            result.elevator_bias = x[2];
            return result;
        }
        // Forward difference Jacobian and a pivoted 3x3 solve.
        double m[3][4]{};
        for(int col=0;col<3;++col) {
            Vector trial=x;
            const double h = col==0 ? .01 : .0001;
            trial[col] += h;
            auto diff = residual(trial);
            for(int row=0;row<3;++row) m[row][col]=(diff[row]-error[row])/h;
            m[col][3] = -error[col];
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
        for(int i=0;i<3;++i) x[i]+=m[i][3];
        if(!std::isfinite(x[0]+x[1]+x[2])) return std::nullopt;
        x[0] = std::clamp(x[0], -5., airframe(start.aircraft).critical_aoa_deg*.85);
        x[1] = std::clamp(x[1], .025, 1.);
        x[2] = std::clamp(x[2], -.175, .205);
    }
    return std::nullopt;
}

} // namespace aircombat
