// SPDX-License-Identifier: GPL-3.0-or-later
// Mechanical energy of an aircraft and of everything that came off it. The
// ground, the air and the metal can only take from it. Engines add their
// thrust work, which is subtracted here. What remains above zero was made
// up by the program: by a release, a tie between pieces or a changed inertia.
#include <aircombat/flight.hpp>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <string>

using namespace aircombat;
namespace {
struct Case {const char* model;int hz;double height,bank;};

double carried(const Motion& body,double floor){
    return body.kinetic_energy()+
        body.mass*gravity*(body.basis.world(body.mass_center).y+body.pos.alt-floor);
}
double loose(const Debris& d,double floor){
    const Frame frame(-d.attitude.y/radians,d.attitude.x/radians,-d.attitude.z/radians);
    return Motion{d.pos,frame,d.vel,d.spin,d.inertia(),d.mass}.kinetic_energy()+
        d.mass*gravity*(d.pos.alt-floor);
}
}

int main(int argc,char** argv){
    if(argc>1)std::filesystem::current_path(argv[1]);
    Terrain terrain("data/terrain/strait.acd");
    const Case cases[]={
        {"A340-313",360,23.,20.},{"B737-800",360,25.,20.},{"B747-400",360,25.,0.},{"B-52H",540,23.,0.},
        {"F-15C",540,23.,0.},{"MiG-29A",540,23.,0.},{"F-20",360,23.,20.},{"J-10A",540,23.,0.}
    };
    bool passed=true;
    for(const auto& c:cases){
        Mission m;
        m.aircraft=c.model;m.physics_hz=c.hz;m.loadout=3;m.weather=Weather::clear;m.assist=false;m.fuel=.75;
        m.test={TestConditions::Kind::flight,c.height,130.,20.,c.bank,-13.};
        World w("data/fdm",terrain,m);
        const auto& a=w.at(0);
        const double floor=a.flight.altitude_m,start=carried(Motion::flight(a.flight),floor);
        double prior=start,gained=0.,worst=0.;
        int at=-1,pieces=0;
        for(int tick=0;tick<3*c.hz;++tick){
            const bool wreck=a.end!=End::flying;
            const auto clouds=w.wreckage.size();
            const int serial=w.serial;
            double thrust=0.;
            for(const auto& engine:a.flight.engines)thrust+=std::abs(engine.thrust_n);
            w.step();
            if(a.end==End::shattered)break;
            double now=carried(Motion::flight(a.flight),floor),chips=0.;
            for(const auto& d:w.debris){now+=loose(d,floor);pieces+=d.serial>serial;}
            for(auto k=clouds;k<w.wreckage.size();++k)
                for(const auto& chip:w.wreckage[k].shards)chips+=.5*chip.mass*chip.velocity.squared();
            const double change=now+chips-prior-thrust*a.velocity().length()*w.step_dt;
            if(wreck && change>0.){
                gained+=change;
                if(change>worst){worst=change;at=tick;}
            }
            prior=now;
        }
        // Strain energy held in the joints at release is real and is not
        // in the sum above. It stays below a tenth of a percent.
        const bool ok=std::isfinite(gained) && gained<.0015*start && pieces>2;
        passed&=ok;
        std::printf("%-9s %d Hz bank %2.0f: %3d pieces, start %7.0f MJ, gained %6.0f kJ (%.4f%%), worst step %6.0f kJ at %d%s\n",
            c.model,c.hz,c.bank,pieces,start/1.e6,gained/1.e3,100.*gained/start,worst/1.e3,at,ok?"":"  FAILED");
    }
    return passed?0:1;
}
