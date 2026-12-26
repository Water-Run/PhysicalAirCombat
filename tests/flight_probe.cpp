// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/dynamics.hpp>
#include <iostream>
#include <iomanip>
#include <cmath>
#include <cstdlib>

using namespace aircombat;

int main(int argc, char** argv) {
    try {
        Start start;
        if (argc>1) start.aircraft = argv[1];
        const std::string mode = argc>2 ? argv[2] : "fly";
        start.airborne = mode != "takeoff" && mode != "cold";
        start.hot = mode != "cold";
        start.pitch_deg = argc>3 ? std::atof(argv[3]) : 1.9;
        Dynamics fdm("data/fdm", start);
        Actuators cmd;
        cmd.gear = start.airborne ? 0 : 1;
        std::cout << "   t   agl     tas     AoA   pitch    roll  yaw    nz   rpm1   rpm2   thrust   kg    WOW\n";
        for (int i = 0; i <= 120*60; ++i) {
            const auto &s = fdm.state();
            if (i%120==0) {
                std::cout << std::fixed << std::setprecision(2);
                for (double q : {s.time,s.agl_m,s.tas_mps,s.alpha_deg,s.pitch_deg,
                                s.roll_deg,s.heading_deg,s.nz,s.engines[0].n2,s.engines[1].n2,
                                s.engines[0].thrust_n,s.fuel_kg})
                    std::cout << std::setw(9) << q;
                std::cout << ' ' << s.wow << '\n';
            }
            if (s.agl_m < 0 || s.agl_m>25000) break;
            for (int j=0;j<2;++j) {
                const auto& e = s.engines[j];
                const bool run = start.hot || s.time>j*16+1;
                double power = argc>4 ? std::atof(argv[4]) : .485;
                if (!start.airborne) power = mode=="takeoff" ? 2. : 0.;
                cmd.engines[j] = {run && !start.hot && !e.running,
                                  !(start.hot || (run && e.n2>18.)),power};
            }
            cmd.brake = mode=="cold" ? 1 : 0;
            cmd.pitch = argc>5 ? std::atof(argv[5]) : .01;
            if(mode=="takeoff"){
                cmd.flaps=.52;
                cmd.pitch = s.tas_mps>74 ? .54-.022*s.pitch_deg : 0;
                if(s.agl_m>5) cmd.gear=0;
            }
            fdm.step(cmd,0);
        }
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
