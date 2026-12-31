// SPDX-License-Identifier: GPL-3.0-or-later
// FAR/CS 25.301-25.337 load cases on the certified masses in
// data/design-weights.json. The bench holds attitude and mass; it states
// what the model does and is not a manufacturer stress report.
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <string>

using namespace aircombat;

namespace {
int faults=0;
void expect(bool value,const std::string& what){
    if(value)return;
    ++faults;
    std::cerr<<"FAIL "<<what<<'\n';
}
struct Case {const char* name;double mass,fuel;};
struct Outcome {double set=0.,failure=0.;};

Outcome ramp(const Airframe& spec,const Case& load,int sign,int hz){
    set_physics_hz(hz);
    Structure frame(spec);
    ElasticAirframe flex(spec);
    FlightState state{};
    state.mass_kg=load.mass;
    state.fuel_kg=load.fuel;
    // Same split as the flight model: 22.5% in each wing, rest in the body.
    state.tanks_kg={.225*load.fuel,.225*load.fuel,.55*load.fuel};
    SystemsState sys;
    Actuators controls;
    Outcome out;
    const int steps=hz*4;
    for(int i=0;i<=steps;++i){
        const double fraction=2.*i/steps;
        // Engines on the wing relieve the root, as they do in flight. Sum the
        // installed parts instead of trusting the sizing formula.
        controls.aero.pod_first_kg_m={};
        for(int e=0;e<spec.engine_count;++e){
            const auto& motor=frame.part(engine_part(e));
            if(spec.wing_pod(e) && motor.active && !motor.detached)
                controls.aero.pod_first_kg_m[motor.center.x>0.]+=
                    motor.mass*(std::abs(motor.center.x)-spec.plan.ribs[0].span);
        }
        state.nz=spec.limit_g*fraction*sign;
        state.aero_normal_n=state.mass_kg*gravity*state.nz;
        flex.step(state,controls);
        frame.update(state,sys,flex.state());
        for(int id:{RootL,RootR}){
            const auto& root=frame.part(id);
            if(!out.set && root.residual_strain>1.e-6)out.set=fraction;
            if(root.detached){out.failure=fraction;return out;}
        }
    }
    return out;
}
}
int main(){
    int checked=0;
    for(const auto* name:{"B737-800","B737-200","B747-400","A320-214","A340-313","Tu-154"}){
        const auto& spec=airframe(name);
        expect(spec.design_mass_kg>0.,std::string(name)+" has no certified mass");
        const double dry=spec.zero_fuel_kg>0.?spec.zero_fuel_kg:spec.dry_mass;
        const double fuel=std::min(spec.fuel_capacity_kg,spec.design_mass_kg-dry);
        double weakest=9.;
        for(const Case& load:{Case{"zero fuel",dry,0.},Case{"takeoff",spec.design_mass_kg,fuel}}){
            const auto up=ramp(spec,load,1,240);
            const auto down=ramp(spec,load,-1,240);
            std::cout<<name<<' '<<load.name<<' '<<load.mass<<" kg: +g set "<<up.set*spec.limit_g
                <<" break "<<up.failure*spec.limit_g<<" ("<<up.failure<<" x limit), -g set "
                <<-down.set*spec.limit_g<<" break "<<-down.failure*spec.limit_g<<'\n';
            const auto label=std::string(name)+' '+load.name;
            // 25.305(a) no detrimental permanent deformation at limit load.
            expect(!up.set || up.set>1.,label+" yielded at limit load");
            // 25.305(b) and 25.303 no failure at 1.5 times limit load.
            expect(!up.failure || up.failure>=1.5,label+" failed below ultimate load");
            // 25.337(c) negative limit manoeuvre load factor of -1.
            expect(!down.set || down.set*spec.limit_g>1.,label+" yielded at -1 g");
            expect(!down.failure || down.failure*spec.limit_g>=1.5,label+" failed below -1.5 g");
            if(up.failure)weakest=std::min(weakest,up.failure);
        }
        // The sizing case must not leave an unbreakable wing either.
        expect(weakest<1.7,std::string(name)+" sizing case far above ultimate load");
        ++checked;
    }
    std::cout<<checked<<" aircraft, "<<faults<<" faults\n";
    return faults?1:0;
}
