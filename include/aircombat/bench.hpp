// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <aircombat/dynamics.hpp>
#include <memory>
#include <string>
#include <string_view>

namespace aircombat {

// Conditions an operator can set on the test cell. Everything the engine
// shows in return is integrated by the installed engine model.
struct BenchSetting {
    double speed=0.;      // core speed demand between idle (0) and full dry (1)
    double reheat=0.;     // afterburner lever, 0..1
    double altitude_m=0.; // pressure altitude of the cell
    double warm_c=0.;     // departure from the standard temperature
    double mach=0.;       // speed of the air ahead of the intake
    double recovery=1.;   // intake total pressure, relative to the installed intake
};

// One installed engine on a stand. The rig supplies fuel and conditioned air
// and holds the casing still. Rotor inertia, fuel schedule, reheat light-up
// and pitch governing are those of the aircraft in flight.
class EngineBench {
public:
    EngineBench(const std::string& model_root,std::string_view aircraft);
    void run(const BenchSetting&,double seconds);
    const EngineState& engine()const{return state_.engines[0];}
    const FlightState& air()const{return cell_;}
    const Airframe& type()const{return spec_;}
    double idle()const{return idle_;}
    double limit()const{return limit_;}
    double reheat()const{return engine().augment_fraction;}
    double casing_m()const{return casing_;}
    // The propeller maps are fitted to flight. A standing disc cannot absorb
    // full shaft power, and thin hot air stalls it. Inside these bounds the
    // governor of every installed type holds its speed.
    double least_mach()const{return spec_.shafts()?.3:0.;}
    double most_mach()const{return spec_.shafts()?.6:spec_.units[0].augmented?1.6:.9;}
    double ceiling_m()const{
        const auto& unit=spec_.units[0];
        return unit.type==PropulsionType::jet?12000.:unit.paired?8000.:unit.type==PropulsionType::turboprop?3000.:0.;
    }
    int ticks()const{return ticks_;}
private:
    void step(const BenchSetting&);
    void settle(double speed);
    const Airframe& spec_;
    std::unique_ptr<Dynamics> rig_;
    FlightState state_{},cell_{}; // engine face and undisturbed cell air
    Actuators controls_{};
    double idle_=0.,limit_=100.,casing_=0.,pending_=0.;
    int ticks_=0;
};

} // namespace aircombat
