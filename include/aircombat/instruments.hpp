// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/structure.hpp>
#include <array>
#include <cstdint>

namespace aircombat {

// Ordered by priority. Switch positions and sensor failures are inputs;
// wording, annunciators and sound rendering are separate from this logic.
enum class Notice : unsigned {
    quiet,fire_left,fire_right,pull_up,stall,limit,hydraulic,engine_left,
    engine_right,gear,oil,generator,fuel,data,pressure,test,count
};
constexpr unsigned annunciation(Notice n){return 1u<<static_cast<unsigned>(n);}

struct StandbyGyro {
    double roll=0.,pitch=0.,speed=0.;
    bool mounted=false,valid=false;
    Vec socket{};
    bool installed=false;
};

struct Indications {
    double airspeed=0, altitude=0, radar_height=0, climb=0, mach=0;
    double roll=0, pitch=0, heading=0, alpha=0, beta=0, acceleration=0;
    double gyro_speed=0, warmup=0, dynamic_pressure=0, static_pressure=0;
    bool air_data=false, radar_valid=false, attitude_valid=false;
    StandbyGyro standby{};
};

struct AlertState {
    Notice active=Notice::quiet;
    unsigned visible=0, muted=0;
    double age=0;
    bool master_warning=false,master_caution=false;
};

class Equipment {
public:
    Equipment(const Airframe&,const FlightState&,bool hot);
    void align(const FlightState&,bool hot);
    void update(const FlightState&,const SystemsState&,const Structure&,bool gear_command);
    void acknowledge();
    void lamp_test(bool active){test_=active;}
    const Indications& instruments()const{return readings_;}
    const AlertState& alerts()const{return warnings_;}
private:
    const Airframe& spec_;
    Indications readings_;
    AlertState warnings_;
    double last_speed_=0,last_height_=0,closure_=0;
    bool test_=false;
    std::array<double,static_cast<int>(Notice::count)> timers_{};
    void watch(Notice,bool condition,double attack,double release);
};
} // namespace aircombat
