// SPDX-License-Identifier: GPL-3.0-or-later
// The actual AI, terrain, shafts and fuel lines on the initial approach.
// The fixture only chooses the starting state and observes the flight.
#include <aircombat/flight.hpp>
#include <aircombat/airfields.hpp>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <mutex>
#include <numbers>
#include <sstream>
#include <stdexcept>
#include <thread>
using namespace aircombat;
namespace {
void require(bool ok,const std::string& why){if(!ok)throw std::runtime_error(why);}


// Calibrated stand input: a steady metered load per engine, not a request
// to stall it. Debit the same FDM accounts and priorities used in flight.
struct Case {const char* name; double x,y,z;};
constexpr Case loads[]={{"level",0,1,0},{"decel",0,.85,.14},{"brake",0,1,.34},
    {"accel",0,1,-.34},{"right",.32,1,0},{"left",-.32,1,0},{"push",0,-.45,0},{"unloaded",0,0,0}};

struct Result {
    struct Port {
        double dry{},longest{},first=-1.,lowest=1.;
    };
    Port ports[2][max_engines/2]{};
    double dry[2]{},both{},off=-1.,used{},max_error{},retained[2]{},max_transfer{},unassigned{};
    double body_initial{},body_last{},body_dry{},body_pressure=1.,body_bypass{},peak_body_flow{};
    double accumulator{},delivered{},recharged{};
    double pack_kg[2]{},first_deficit=-1.,flap_kg[2]{},upper_only{};
    int stopped=0;
    double left=-1.; // on board when the first engine lost its supply
    std::array<double,3> tanks{};      // the same, by tank
    std::array<double,2> bank[2]{};    // and by main tank of each wing
    std::string bays;                  // where it stands in the starboard wing
};

Result exercise(const Airframe& spec,double charge,const Case& c,int hz,int seconds,double demand=.5,bool first_only=false){
    if(physics_hz!=hz)set_physics_hz(hz);
    Start start;
    start.aircraft=spec.id;start.fuel=charge;
    Systems system(start);
    auto cmd=Systems::initial(start);
    cmd.assist=false;
    const double initial=charge*spec.fuel_capacity_kg;
    FlightState f;
    f.fuel_kg=initial;
    f.tanks_kg=fuel_load(spec,initial);
    f.mass_kg=spec.dry_mass+initial;
    f.tas_mps=f.cas_mps=120.;
    f.agl_m=f.altitude_m=500.;
    f.qbar_pa=8200.;
    for(int i=0;i<spec.engine_count;++i){
        f.engines[i].n2=91.;
        f.engines[i].running=initial>0.;
        f.engines[i].fuel_kg_h=initial>0.?demand*3600.:0.;
    }
    Result r;
    r.body_initial=f.tanks_kg[2];
    for(int tick=0;tick<seconds*hz;++tick){
        const auto& load=tick<hz/2?loads[0]:c;
        f.nz=load.y;
        f.acceleration={gravity*load.x,0.,gravity*load.z};
        const auto& out=system.update(f,cmd);
        auto pay=[&](int i,double amount){
            const double taken=std::min(f.tanks_kg[i],amount);
            f.tanks_kg[i]-=taken;
            r.used+=taken;
            return taken;
        };
        for(int e=0;e<spec.engine_count;++e){
            const auto& plant=system.state().engines[e];
            if(out.engines[e].cutoff && plant.blocked==Inhibit::fuel){
                if(r.off<0.)r.off=(tick+1.)/hz;
                r.stopped|=1<<e;
            }
            auto& engine=f.engines[e];
            engine.running=engine.running && !out.engines[e].cutoff;
            engine.fuel_kg_h=0.;
            if(!engine.running)continue;
            int first=4,count=0;
            const auto eligible=[&](int i){
                return (i==2 || spec.shared_wing_feed(e) || i==e%2) && out.tank_priority[i]>0 && f.tanks_kg[i]>0.;
            };
            for(int j=0;j<3;++j)if(eligible(j))first=std::min(first,out.tank_priority[j]);
            for(int j=0;j<3;++j)if(eligible(j) && out.tank_priority[j]==first)++count;
            for(int j=0;j<3;++j)if(eligible(j) && out.tank_priority[j]==first)
                engine.fuel_kg_h+=pay(j,demand/(hz*count))*hz*3600.;
        }
        f.fuel_kg=f.tanks_kg[0]+f.tanks_kg[1]+f.tanks_kg[2];
        system.settle_fuel(f);
        const auto& centre=system.state().tanks[2];
        if(centre.body.plan){
            const auto& line=centre.body;
            double total=0.,net=0.,held=0.;
            for(const auto& cell:centre.charges){
                if(!std::isfinite(cell.kg) || cell.kg< -1.e-7 || cell.kg>cell.capacity_kg+1.e-5 ||
                   cell.column_kg<0. || cell.stored_kg<0. || cell.column_kg+cell.stored_kg>cell.kg+1.e-7)
                    throw std::runtime_error(start.aircraft+" "+c.name+" invalid fuselage charge");
                total+=cell.kg;
                net+=cell.transfer_kg_s;
                held+=cell.column_kg+cell.stored_kg;
                r.peak_body_flow=std::max(r.peak_body_flow,std::abs(cell.transfer_kg_s));
            }
            r.max_error=std::max({r.max_error,std::abs(total-f.tanks_kg[2]),std::abs(net*fixed_dt),
                                  std::abs(centre.collector-held)});
            if(centre.wet==0.)r.body_dry+=fixed_dt;
            r.body_pressure=std::min(r.body_pressure,centre.pressure);
            r.body_bypass=std::max(r.body_bypass,line.unassigned_kg);
            r.body_last=total;
            r.accumulator=std::max(r.accumulator,line.accumulator_kg);
            r.delivered+=std::max(0.,-line.flow_kg_s)*fixed_dt;
            r.recharged+=std::max(0.,line.flow_kg_s)*fixed_dt;
        }
        r.max_error=std::max(r.max_error,std::abs(initial-r.used-f.fuel_kg));
        int dry=0;
        for(int side=0;side<2;++side){
            const auto& t=system.state().tanks[side];
            const auto& w=t.wing;
            if(!w.plan)continue;
            if(w.plan->pack_inlet>=0){
                const double received=-centre.body.received_kg[side];
                r.pack_kg[side]+=received;
                if(r.first_deficit<0. && (w.receiving || received>0.))r.first_deficit=w.main_deficit()+received;
                r.flap_kg[side]=w.flap_kg;
                if(!side && w.pumps[0].lower==0. && w.pumps[0].upper>0.)r.upper_only+=fixed_dt;
            }
            if(t.wet==0.){r.dry[side]+=fixed_dt;++dry;}
            for(int j=0;j<w.plan->ports;++j){
                auto& record=r.ports[side][j];
                const auto& pickup=w.pumps[j];
                record.lowest=std::min(record.lowest,pickup.pressure);
                if(pickup.wet>0.)continue;
                if(record.first<0.)record.first=(tick+1.)/hz;
                record.dry+=fixed_dt;
                record.longest=std::max(record.longest,pickup.exposed_s);
            }
            double total=0.,net=0.;
            for(const auto& cell:w.cells){
                if(!std::isfinite(cell.kg) || cell.kg< -1.e-7 || cell.kg>cell.limit_kg+1.e-5)
                    throw std::runtime_error(start.aircraft+" "+c.name+" invalid cell charge");
                net+=cell.transfer_kg_s;
                total+=cell.kg;
            }
            r.max_error=std::max({r.max_error,std::abs(f.tanks_kg[side]-total),std::abs(net*fixed_dt)});
            r.retained[side]=t.collector;
            r.unassigned=std::max(r.unassigned,w.unassigned_kg);
            r.max_transfer=std::max(r.max_transfer,w.through_kg/fixed_dt);
            if(t.collector>total+1.e-7 || t.collector>w.capacity_kg+1.e-7 || t.collector< -1.e-7)
                throw std::runtime_error(start.aircraft+" collector not a subset of wing");
        }
        if(dry==2)r.both+=fixed_dt;
        if(r.stopped && r.left<0.){
            r.left=f.fuel_kg;
            r.tanks={f.tanks_kg[0],f.tanks_kg[1],f.tanks_kg[2]};
            for(int side=0;side<2;++side)for(int k=0;k<2;++k)r.bank[side][k]=system.state().tanks[side].wing.banks[k].mass_kg;
        }
        if(first_only && r.stopped){
            const auto& wing=system.state().tanks[1].wing;
            std::ostringstream out;
            for(std::size_t i=0;i<wing.cells.size();++i)if(wing.cells[i].kg>.01*r.left/wing.cells.size())
                out<<i<<':'<<std::round(wing.cells[i].kg*10.)*.1<<(wing.cells[i].transfer_kg_s>0.?'+':'-')<<' ';
            if(wing.plan)for(int j=0;j<wing.plan->ports;++j)
                out<<"pump "<<wing.plan->pickups()[j].cell<<" p "<<wing.pumps[j].pressure<<" wet "<<wing.pumps[j].wet<<' ';
            r.bays=out.str();
            break;
        }
    }
    require(r.max_error<1.e-5,start.aircraft+" wing mass balance");
    return r;
}

// Burn what is on board in a steady attitude until the first engine runs dry.
// What is left then cannot be used. 14 CFR 25.959 sets the unusable fuel by the
// first sign of malfunction in the worst attitude of normal operation.
struct Leftover {std::string key;double left[5]{},initial{};std::string note;};
std::vector<Leftover> leftovers(double charge,double power,int attitudes,const std::vector<std::string>& only={}){
    std::vector<Leftover> rows;
    for(const auto key:airframe_ids())if(only.empty() || std::find(only.begin(),only.end(),key)!=only.end())
        rows.push_back({std::string(key)});
    constexpr int hz=30;
    std::atomic<size_t> next{0};
    std::vector<std::thread> team;
    std::mutex gate;
    std::string fault;
    for(unsigned n=std::clamp(std::thread::hardware_concurrency(),1u,6u);n--;)team.emplace_back([&]{
        for(size_t i;(i=next++)<rows.size();){
            auto& row=rows[i];
            const auto& spec=airframe(row.key);
            row.initial=charge*spec.fuel_capacity_kg;
            double rating=0.;
            for(int e=0;e<spec.engine_count;++e)rating+=design_fuel_flow(spec.units[e]);
            const double demand=power*rating/spec.engine_count;
            const int seconds=int(1.1*row.initial/(power*rating))+20;
            // Nose up and down by 5 degrees, and a wing held 5 degrees low
            // in a slip. A coordinated turn does not move the surface.
            constexpr double pitch[]={0.,5.,-5.,0.,0.},bank[]={0.,0.,0.,5.,-5.};
            for(int k=0;k<attitudes;++k)try{
                const double up=pitch[k]*std::numbers::pi/180.,low=bank[k]*std::numbers::pi/180.;
                const Case steady{"steady",-std::sin(low),std::cos(up)*std::cos(low),-std::sin(up)};
                const auto r=exercise(spec,charge,steady,hz,seconds,demand,true);
                row.left[k]=std::max(0.,r.left);
                std::ostringstream out;
                out<<" ["<<r.tanks[0]<<' '<<r.tanks[1]<<' '<<r.tanks[2]<<" | "<<r.bank[1][0]<<' '<<r.bank[1][1]<<" stopped "<<r.stopped<<" at "<<r.off<<(k?"":" bays "+r.bays)<<']';
                row.note+=out.str();
            }catch(const std::exception& e){const std::scoped_lock hold(gate);fault=e.what();}
        }
    });
    for(auto& t:team)t.join();
    require(fault.empty(),fault);
    return rows;
}
void usable(const std::vector<std::string>& only){
    std::cout<<"model,initial_kg,left_level_kg,nose_up_kg,nose_down_kg,right_low_kg,left_low_kg,worst_share_of_capacity\n";
    for(const auto& r:leftovers(.35,.3,5,only)){
        const double worst=*std::max_element(std::begin(r.left),std::end(r.left));
        std::cout<<r.key<<','<<r.initial;
        for(double kg:r.left)std::cout<<','<<kg;
        std::cout<<','<<worst*.35/r.initial<<(only.empty()?"":r.note)<<'\n';
    }
}
// Certified transports leave 0.1 to 0.5 per cent of their capacity. Long rows of
// thin bays still hold more here, up to 4.6 per cent in the MiG-23.
void drain(){
    for(const auto& r:leftovers(.10,.5,1)){
        const double share=.10*r.left[0]/r.initial;
        std::cout<<r.key<<" leaves "<<r.left[0]<<" kg, "<<100.*share<<" per cent of its capacity\n";
        require(share<.05,r.key+" stops an engine with fuel out of reach");
    }
}
// Two mains on a wing. The one with fuel for longer feeds the engines of both
// until they are level. Without power nothing is scavenged or fed across.
void crossfeed(){
    for(const auto* key:{"B747-400","B-52H","C-130H","B-36J"}){
        const auto& spec=airframe(key);
        const auto& layout=fuel_tanks(spec);
        WingFeed wing;
        const double capacity=layout.tank[1].share*spec.fuel_capacity_kg;
        wing.fill(layout,capacity,.15*capacity);
        const auto geometry=wing.plan->cells();
        const auto taps=wing.plan->pickups();
        const auto pumping=[&](double power){for(int i=0;i<240;++i)wing.step(layout,1,{0.,-1.,0.},power,1./120.);};
        pumping(1.);
        require(wing.crossfeed<0,std::string(key)+" crossfeeds from level mains");
        const auto own=[&]{for(int j=0;j<wing.plan->ports;++j)for(int e=0;e<spec.engine_count;e+=2)
            if(wing.feeds(j,e)!=bool(taps[j].pairs&(1u<<(e/2))))return false;return true;};
        require(own(),std::string(key)+" main feeds another engine");
        // Empty half of what one main holds.
        double spilled=0.;
        for(std::size_t i=0;i<wing.cells.size();++i)if(geometry[i].bank==0){
            const double kg=.5*(wing.cells[i].kg-wing.cells[i].riser_kg);
            wing.cells[i].kg-=kg;spilled+=kg;
        }
        wing.accounted_kg-=spilled;
        pumping(1.);
        require(wing.crossfeed>0,std::string(key)+" leaves the fuller main to its own engines");
        for(int j=0;j<wing.plan->ports;++j)for(int e=0;e<spec.engine_count;e+=2)
            require(wing.feeds(j,e)==(geometry[taps[j].cell].bank==wing.crossfeed),std::string(key)+" crossfeed routing");
        pumping(0.);
        for(const auto& pipe:wing.plan->connections())if(pipe.mode==WingValve::scavenge){
            const auto index=&pipe-wing.plan->connections().data();
            require(wing.exchanged_kg[index]==0.,std::string(key)+" scavenges without a pump");
        }
        require(wing.pressure(0)==0.,std::string(key)+" feeds without a pump");
    }
}

void endurance(){
    // At 0.5 kg/s the A-7 consumes more than the initial sump charge.
    // A filled sump with a closed transfer path cannot pass this test.
    constexpr double flow=.5;
    constexpr int seconds=240;
    std::cout<<"model,charge,load,hz,seconds,initial_body_kg,final_body_kg,burn_kg,transfer_kg_s,start_cut_s,bypass_kg,max_err_kg\n";
    for(const auto* key:{"A-7E","B-47E"}){
        const auto& spec=airframe(key);
        const double required=seconds*flow*spec.engine_count;
        for(int hz:{30,120,540})for(const auto& c:loads)if(c.y>0.){
            const auto r=exercise(spec,.1,c,hz,seconds,flow);
            std::cout<<key<<",0.1,"<<c.name<<','<<hz<<','<<seconds<<','<<r.body_initial<<','<<r.body_last
                     <<','<<r.used<<','<<r.peak_body_flow<<','<<r.off<<','<<r.body_bypass<<','<<r.max_error<<'\n';
            const auto label=std::string(key)+" "+c.name+" "+std::to_string(hz)+" Hz";
            require(!r.stopped && std::abs(r.used-required)<1.e-5,label+" interrupted fuel delivery");
            require(r.body_bypass<1.e-8 && r.unassigned<1.e-8,label+" unassigned fuel debit");
            if(spec.id=="A-7E")require(r.peak_body_flow>0.,label+" no sump replenishment");
        }
    }
    set_physics_hz(default_physics_hz);
}

void metered(){
    // Vary only the metered request. This is a delivery stand, not an
    // assertion about the thrust or fuel flow at a particular RPM.
    std::cout<<"model,charge,load,design_kg_s,fraction,demand_kg_s,init_kg,total_needed_kg,initial_body_kg,"
                "final_body_kg,burn_kg,transfer_kg_s,start_cut_s,dry_s,pressure,body_bypass_kg,wing_bypass_kg,max_err_kg\n";
    for(const auto key:airframe_ids()){
        const auto& f=airframe(key);
        const auto rating=design_fuel_flow(f.units[0]);
        require(rating>0.,"missing design fuel rate");
        for(double level:{.01,.05,.10})for(double part:{0.,.15,.5,1.})for(const auto& c:loads)if(c.y>0.){
            const double demand=part>0.?rating*part:.5;
            const auto r=exercise(f,level,c,120,9,demand);
            std::cout<<key<<','<<level<<','<<c.name<<','<<rating<<','<<part<<','<<demand<<','
                     <<level*f.fuel_capacity_kg<<','<<demand*f.engine_count*9<<','<<r.body_initial<<','
                     <<r.body_last<<','<<r.used<<','<<r.peak_body_flow<<','<<r.off<<','<<r.body_dry<<','
                     <<r.body_pressure<<','<<r.body_bypass<<','<<r.unassigned<<','<<r.max_error<<'\n';
            require(r.body_bypass<1.e-8 && r.unassigned<1.e-8,std::string(key)+" unassigned demand");
        }
    }
    set_physics_hz(default_physics_hz);
}

void paired_flight(int hz){
    set_physics_hz(hz);
    for(const char* id:{"F-2A","F-16C"}){
        const auto& spec=airframe(id);
        const double rate=design_fuel_flow(spec.units[0]);
        for(const auto& c:loads)if(c.y>0.){
            const auto r=exercise(spec,.10,c,hz,9,rate);
            require(!r.stopped && std::abs(r.used-9.*rate)<1.e-6,std::string(id)+" "+c.name+" rated draw");
        }
        Start start;
        start.aircraft=id;
        start.fuel=.8;
        Dynamics dynamics("data/fdm",start);
        Systems systems(start);
        auto cmd=Systems::initial(start);
        cmd.assist=false;
        auto f=dynamics.state();
        const auto initial=f.tanks_kg;
        const double before=f.fuel_kg;
        double burn=0.;
        std::array<double,2> moved{};
        for(int k=0;k<2*physics_hz;++k){
            const auto& act=systems.update(f,cmd);
            f=dynamics.step(act,start.ground_m);
            systems.settle_fuel(f,&dynamics);
            const auto& line=systems.state().tanks[2].body;
            require(f.engines[0].running && line.unassigned_kg<1.e-7,"paired live supply");
            burn+=f.engines[0].fuel_kg_h/3600.*fixed_dt;
            for(int i=0;i<2;++i){
                moved[i]+=line.received_kg[i];
                require(std::abs(initial[i]-f.tanks_kg[i]-moved[i])<1.e-6,"FDM wing debited twice");
            }
            require(dynamics.state().tanks_kg==f.tanks_kg,"FDM transfer not published");
            require(std::abs(f.tanks_kg[0]+f.tanks_kg[1]+f.tanks_kg[2]-f.fuel_kg)<1.e-7,"FDM total fuel");
        }
        require(moved[0]>0. && moved[1]>0. && burn>0. && std::abs(before-f.fuel_kg-burn)<.01,
                std::string(id)+" live cross-circuit balance");
        std::cout<<id<<" "<<hz<<" Hz FDM left/right "<<moved[0]<<'/'<<moved[1]<<" kg, burn "<<burn
                 <<" kg, net debit "<<before-f.fuel_kg<<" kg\n";
    }
    set_physics_hz(default_physics_hz);
}

void opposite_pumps(){
    for(const char* key:{"B737-200","B737-800"}){
        const auto& spec=airframe(key);
        const auto& layout=fuel_tanks(spec);
        const auto cap=spec.fuel_capacity_kg*layout.tank[1].share;
        for(int lost:{0,1}){
            WingFeed w;
            w.fill(layout,cap,cap*.5);
            require(w.plan->ports==2,"both main boost pumps");
            w.pumps[lost].open=false;
            auto& other=w.pumps[1-lost];
            other.open=true;other.pressure=.8;
            const auto ports=w.plan->pickups();
            const double isolated=w.cells[ports[lost].cell].kg,active=w.cells[ports[1-lost].cell].kg;
            w.request(0,1.);
            w.settle(w.accounted_kg-.01);
            require(w.pressure(0)==.8 && w.cells[ports[lost].cell].kg==isolated &&
                    std::abs(active-w.cells[ports[1-lost].cell].kg-.01)<1.e-8,"main pump isolation");
        }
    }
}

void pack_power(){
    set_physics_hz(120);
    Start start;
    start.aircraft="Lightning-F6";start.fuel=.5;
    const auto& spec=airframe(start.aircraft);
    const auto command=Systems::initial(start);
    const auto supply=[&](bool powered,bool rotating,int isolated=-1){
        Systems system(start);
        FlightState f;
        f.nz=1.;
        f.tanks_kg=fuel_load(spec,spec.fuel_capacity_kg*start.fuel);
        f.tanks_kg[2]=1000.;
        f.fuel_kg=f.tanks_kg[0]+f.tanks_kg[1]+f.tanks_kg[2];
        for(int i=0;i<2;++i){
            f.engines[i].running=rotating;
            f.engines[i].n2=rotating?90.:0.;
        }
        DamageEffects damage;
        if(!powered)damage.generator_health.fill(0.);
        if(isolated>=0)damage.fuel_path[isolated]=0.;
        const auto ctl=system.update(f,command,damage);
        require(!ctl.tank_priority[2],"ventral pack bypassed wing collectors");
        system.settle_fuel(f);
        const auto kg=system.state().tanks[2].body.received_kg;
        require(std::abs(1000.+kg[0]+kg[1]-f.tanks_kg[2])<1.e-8,"pack pump accounting");
        return std::array{-kg[0],-kg[1]};
    };
    const auto normal=supply(true,true),air=supply(false,true),off=supply(false,false);
    require(normal[0]>air[0] && air[0]>0. && off[0]==0. && off[1]==0.,"pack supply power");
    for(int side=0;side<2;++side){
        const auto isolated=supply(true,true,side);
        require(isolated[side]==0. && isolated[1-side]>0.,"lost wing kept drawing");
    }
    const auto isolated=supply(true,true,2);
    require(!isolated[0] && !isolated[1],"severed pack supplied a wing");
    // Load the upper galleries and let JSBSim account for the receipt
    // and actual combustion. No extra fuel enters on subsequent steps.
    Dynamics dynamics("data/fdm",start);
    Systems live(start);
    auto f=dynamics.state();
    const double initial=f.fuel_kg;
    double extra=0.,consumed=0.,sent=0.;
    for(int i=0;i<physics_hz;++i){
        const auto ctl=live.update(f,command);
        if(i==0){
            extra=dynamics.refill(2,1000.);
            live.credit_transfer(2,extra);
        }
        f=dynamics.step(ctl,start.ground_m);
        live.settle_fuel(f,&dynamics);
        const auto& hdr=live.state().tanks[2].body;
        sent-=hdr.received_kg[0]+hdr.received_kg[1];
        for(int k=0;k<2;++k)consumed+=f.engines[k].fuel_kg_h*fixed_dt/3600.;
        require(f.tanks_kg==dynamics.state().tanks_kg && hdr.unassigned_kg<1.e-8,"live pack receipt");
    }
    require(sent>0. && std::abs(f.tanks_kg[2]+sent-extra)<1.e-6 &&
            std::abs(initial+extra-f.fuel_kg-consumed)<.01,"live pack fuel conservation");
}

void pickup_routes(bool long_run){
    opposite_pumps();
    pack_power();
    const auto& lightning=airframe("Lightning-F6");
    const auto& layout=fuel_tanks(lightning);
    const auto rate=design_fuel_flow(lightning.units[0]);
    for(const char* key:{"B737-200","B737-800","Lightning-F6"}){
        const auto& spec=airframe(key);
        const double demand=design_fuel_flow(spec.units[0]);
        for(const auto& c:loads)if(c.y>0.){
            const auto r=exercise(spec,.10,c,120,9,demand);
            require(!r.stopped && r.unassigned<1.e-8 && r.body_bypass<1.e-8 &&
                    std::abs(r.used-9.*spec.engine_count*demand)<1.e-5,std::string(key)+" "+c.name+" boost pump");
        }
    }
    const auto inverted=exercise(lightning,.10,loads[6],120,9,rate);
    const auto zero=exercise(lightning,.10,loads[7],120,9,rate);
    require(!inverted.stopped && inverted.upper_only>0. && zero.stopped && zero.upper_only==0.,
            "upper impeller cannot prime in zero g");
    const double room=lightning.fuel_capacity_kg*layout.tank[1].share;
    WingFeed full;
    full.fill(layout,room,room);
    const double threshold=full.plan->open_deficit_kg;
    require(!full.receiving && threshold>0. && full.flap_kg>0.,"charged pack branch");
    std::cout<<"upper only "<<inverted.upper_only<<" s; zero-g loss "<<zero.off<<" s\n";
    const auto period=long_run?240:32;
    for(int hz:{30,120,540}){
        if(!long_run && hz!=120)continue;
        const auto r=exercise(lightning,.75,loads[0],hz,period,rate);
        require(!r.stopped && r.unassigned<1.e-8 && r.body_bypass<1.e-8,"sustained transfer balance");
        require(std::abs(r.pack_kg[0]-r.pack_kg[1])<1.e-6 && r.pack_kg[0]>0. &&
                std::abs(r.pack_kg[0]+r.pack_kg[1]+r.body_last-r.body_initial)<1.e-6,"pack distribution");
        require(r.first_deficit>=threshold-1.e-8 && r.first_deficit<=threshold+rate/hz+1.e-6,"main float level");
        if(long_run)require(r.flap_kg[0]<full.flap_kg && r.flap_kg[1]<full.flap_kg,"pack low switch did not release flap transfer");
        else require(std::abs(r.flap_kg[0]-full.flap_kg)<1.e-6,"flap emptied before ventral pack");
        std::cout<<hz<<" Hz, "<<period<<" s pack "<<r.body_initial<<" to "<<r.body_last
                 <<" kg, valve deficit "<<r.first_deficit<<" kg, flap "<<full.flap_kg<<" to "
                 <<r.flap_kg[0]<<" kg, error "<<r.max_error<<" kg\n";
    }
    set_physics_hz(default_physics_hz);
}

void survey(bool full,std::ostream* details=nullptr,std::ostream* body=nullptr){
    int circuits=0,models=0,trials=0,violations=0;
    double largest=0.;
    if(full)std::cout<<"model,charge,case,left_dry_s,right_dry_s,both_dry_s,first_stop_s,stopped_mask,consumed_kg,max_error_kg,peak_exchange_kg_s,unassigned_kg\n";
    if(details)*details<<"model,charge,case,side,port,cell,engine_pair_mask,first_dry_s,total_dry_s,longest_dry_s,min_pressure_fraction\n";
    if(body)*body<<"model,charge,case,initial_kg,last_kg,dry_s,min_pressure_fraction,max_transfer_kg_s,accumulator_peak_kg,recharged_kg,delivered_kg,unassigned_kg,max_error_kg,first_stop_s,stopped_mask\n";
    for(const auto id:airframe_ids()){
        const auto& a=airframe(id);
        const auto& t=fuel_tanks(a);
        const WingPlan* p=wing_plan(id);
        const auto* centre=body_plan(id);
        require(bool(centre)==(t.tank[2].share>0.),std::string(id)+" body account mismatch");
        ++models;
        require(bool(p)==(t.tank[1].share>0.),std::string(id)+" wing account mismatch");
        if(p){
            ++circuits;
            require(p->ports>0 && p->links>0 && p->ports<=max_engines/2,std::string(id)+" no passage");
            double volume=0.;
            for(const auto& box:p->cells())volume+=box.volume_m3;
            require(std::abs(volume-t.tank[1].volume_m3)<1.e-6,std::string(id)+" dry volume duplicated");
            for(const auto& link:p->connections())require(link.from!=link.to && link.radius_m>0. &&
                link.from>=0 && link.to>=0 && link.from<p->count && link.to<p->count,std::string(id)+" valve location");
        }
        for(double level:{0.,.01,.05,.10,.35,.75,1.}){
            if(!full && level!=.35)continue;
            double mirror=-1.;
            for(const auto& c:loads){
                if(!full && c.z!=.14)continue;
                const auto r=exercise(a,level,c,full?120:60,full?9:2);
                if(body && centre)*body<<id<<','<<level<<','<<c.name<<','<<r.body_initial<<','<<r.body_last
                    <<','<<r.body_dry<<','<<r.body_pressure<<','<<r.peak_body_flow<<','<<r.accumulator
                    <<','<<r.recharged<<','<<r.delivered<<','<<r.body_bypass<<','<<r.max_error<<','<<r.off<<','<<r.stopped<<'\n';
                ++trials;largest=std::max(largest,r.max_error);
                // Complete the matrix before failing so that a bad port
                // does not hide a similar defect in another aircraft.
                const auto verify=[&](bool ok,const char* reason){
                    if(ok)return;
                    std::cerr<<id<<' '<<level<<' '<<c.name<<' '<<reason<<'\n';
                    ++violations;
                };
                verify(r.unassigned<1.e-8,"debit outside the active wing pump cells");
                verify(r.body_bypass<1.e-8,"debit outside the active fuselage pickups");
                if(level>=.10 && c.y>0.)verify(!r.stopped,"unexpected starvation");
                if(level==0.)require(r.used==0.,std::string(id)+" fuel from empty tanks");
                if(c.x>0.)mirror=r.retained[0];
                if(c.x<0.)verify(std::abs(mirror-r.retained[1])<.0001,"mirror inventory");
                if(p)for(int side=0;side<2;++side)for(int j=0;j<p->ports;++j){
                    const auto& tap=p->pickups()[j];
                    const auto& entry=r.ports[side][j];
                    require(entry.dry+1.e-7>=r.dry[side] && entry.longest<=entry.dry+1.e-7 &&
                            entry.lowest>=0. && entry.lowest<=1.,std::string(id)+" intake samples");
                    if(details)*details<<id<<','<<level<<','<<c.name<<','<<(side?"R":"L")<<','<<j<<','
                        <<tap.cell<<','<<tap.pairs<<','<<entry.first<<','<<entry.dry<<','<<entry.longest<<','<<entry.lowest<<'\n';
                }
                if(full)std::cout<<id<<','<<level<<','<<c.name<<','<<r.dry[0]<<','<<r.dry[1]<<','<<r.both
                                <<','<<r.off<<','<<r.stopped<<','<<r.used<<','<<r.max_error<<','<<r.max_transfer<<','<<r.unassigned<<'\n';
            }
        }
    }
    std::cerr<<models<<" aircraft, "<<circuits<<" with wing fuel, "<<trials<<" runs, peak residual "<<largest<<" kg\n";
    set_physics_hz(default_physics_hz);
    require(!violations,std::to_string(violations)+" fuel checks failed");
}


void baffles(){
    // Two vents, common sill. Change one property at a time: head,
    // direction, flap, bore, pump energy and elevation of the receiver.
    WingPocket box{{},{.5,.5,.5},0.,0.,1.,0,-1,-1,false};
    std::array<WingPocket,2> boxes{box,box};
    WingCharge a,b;
    a.down=b.down=a.gradient=b.gradient={0.,-1.,0.};
    a.limit_kg=b.limit_kg=fuel_density_kg_m3;
    a.acceleration=b.acceleration=1.;
    a.kg=.7*a.limit_kg;b.kg=.3*b.limit_kg;
    a.plane=-.2;b.plane=.2;
    WingPassage link{0,1,WingValve::hole,{0.,-.45,0.},{0.,-.45,0.},.016};
    auto mass=[&](const WingCharge& u,const WingCharge& v,double drive=0.){
        return link.transfer(u,v,boxes,drive,.1);
    };
    const double free=mass(a,b);
    const double expected=.62*std::numbers::pi*.016*.016*fuel_density_kg_m3*std::sqrt(2.*gravity*.4)*.1;
    require(std::abs(free-expected)<1.e-10,"orifice discharge");
    require(mass(b,a)==-free && mass(a,a)==0.,"hydrostatic reversal");
    link.mode=WingValve::check;
    require(mass(a,b)==free && mass(b,a)==0.,"check flap failed");
    link.radius_m*=.5;
    require(std::abs(mass(a,b)-free*.25)<1.e-10,"bore did not set mass flux");
    link.mode=WingValve::pump;
    require(mass(a,b)==0. && mass(b,a,1.)>free,"unpowered gallery or lost pressure lift");
    boxes[1].center.y=80.;
    require(mass(a,b,1.)==0.,"pump lifted against excessive head");
    boxes[1].center.y=0.;
    link.inlet.y=.4;
    require(mass(a,b,1.)==0.,"dry pump drew fuel");
    link.radius_m=0.;
    require(mass(a,b,1.)==0.,"closed passage carried fuel");
}

void transfer_power(){
    // Both models have distinct inner and outer feed tanks. Withdraw
    // from just one receiver and leave its neighbour at the float limit.
    // Shaft drive must not replace an electric bus or a lost motive jet.
    for(const auto* name:{"Tu-144D","C-130H"}){
        const auto& spec=airframe(name);
        const auto& tanks=fuel_tanks(spec);
        const auto limit=spec.fuel_capacity_kg*tanks.tank[1].share;
        const bool electric=spec.id=="Tu-144D";
        WingFeed reference;
        reference.fill(tanks,limit,.85*limit);
        const auto taps=reference.plan->pickups();
        const auto links=reference.plan->connections();
        const auto geo=reference.plan->cells();
        const int inlet=taps[0].cell,other=taps[1].cell;
        const double draw=reference.cells[inlet].kg*.45;
        reference.cells[inlet].kg-=draw;
        reference.accounted_kg-=draw;
        reference.refresh();
        auto delivered=[&](double bus,double motive){
            auto w=reference;
            w.pumps[0].pressure=motive;
            w.pumps[1].pressure=1.;
            w.step(tanks,1,{0.,-1.,0.},1.,1./120.,{},{},bus);
            double incoming=0.,neighbour=0.;
            for(std::size_t i=0;i<links.size();++i){
                const auto& link=links[i];
                if(geo[link.from].bank>=0 || geo[link.to].bank<0)continue;
                require(link.mode==(electric?WingValve::electric:WingValve::ejector),"wrong transfer drive");
                if(link.to==inlet)incoming+=w.exchanged_kg[i];
                if(link.to==other)neighbour+=w.exchanged_kg[i];
            }
            require(std::abs(neighbour)<1.e-7,"float limit crossed between feed tanks");
            require(std::abs(w.bank_kg-reference.bank_kg-incoming)<1.e-7,"transfer lost between feed tanks");
            return incoming;
        };
        require(delivered(0.,0.)==0. && delivered(1.,1.)>0.,"gallery does not respond to power");
        require((delivered(1.,0.)>0.)==electric && (delivered(0.,1.)>0.)!=electric,
                "transfer pump ignored its own supply");
    }
}

void rupture(){
    const auto& spec=airframe("B737-800");
    const auto& t=fuel_tanks(spec);
    const auto limit=spec.fuel_capacity_kg*t.tank[1].share;
    WingFeed a;
    a.fill(t,limit,limit*.4);
    a.step(t,1,{0.,-1.,0.},1.,1./120.);
    const auto tap=a.plan->pickups().front();
    auto known=a;
    const int host=a.plan->cells()[tap.cell].host;
    require(host>=0,"installed pump is not seated");
    const double leak=a.cells[host].kg*.39;
    a.cells[host].leak_kg=leak;
    a.settle(a.accounted_kg-leak);
    for(std::size_t i=0;i<a.cells.size();++i){
        const double lost=known.cells[i].kg-a.cells[i].kg;
        require(std::abs(lost-(int(i)==host?leak:0.))<1.e-7,"remote fuel paid local breach");
    }
    a.credit_kg=leak;
    a.settle(a.accounted_kg+leak);
    double stored=0.;
    for(const auto& item:a.cells)stored+=item.kg;
    require(std::abs(stored-known.accounted_kg)<1.e-6,"refuel credited twice");
}

double suction_time(int hz,double draw){
    const auto& spec=airframe("Tu-144D");
    const auto& t=fuel_tanks(spec);
    const double limit=spec.fuel_capacity_kg*t.tank[1].share;
    WingFeed pump;
    for(auto& outlet:pump.pumps){outlet.open=true;outlet.pressure=1.;}
    pump.fill(t,limit,.35*limit);
    const double initial=pump.accounted_kg;
    const double hold=pump.pumps[0].riser_capacity_kg;
    int samples=0;
    while(samples<20*hz){
        pump.step(t,1,{},1.,1./hz);
        if(!pump.pumps[0].open)break;
        require(pump.pumps[0].wet==0. && pump.pumps[0].refill_kg_s==0.,"zero head primed riser");
        pump.request(1,draw);
        pump.settle(pump.accounted_kg-draw/hz);
        ++samples;
    }
    const double time=samples/double(hz);
    require(std::abs(initial-pump.accounted_kg-time*draw)<1.e-6,"line hold-up double debit");
    require(hold>0. && time>0. && time<=hold/draw+1./hz,"unpowered line outlived its fuel");
    return time;
}

void cadence(){
    const double reference=suction_time(540,.6);
    require(reference>suction_time(540,1.2),"dry line persistence independent of draw");
    for(int hz:{30,120,360,720})
        require(std::abs(suction_time(hz,.6)-reference)<1./hz+1./540.,"riser depends on tick count");
    std::cout<<"uncovered standpipe at 0.6 kg/s "<<reference<<" s, at 1.2 kg/s "<<suction_time(540,1.2)<<" s\n";
}

void redistribution(){
    const auto& s=airframe("F-15C");
    const auto& t=fuel_tanks(s);
    const auto capacity=t.tank[1].share*s.fuel_capacity_kg;
    const Vec level{0.,-1.,0.},brake{0.,-.84,-.32};
    WingFeed wing;
    wing.fill(t,capacity,.48*capacity);
    wing.equilibrate(t,1,level);
    require(wing.shift.length()<1.e-12,"static equilibrium moved the trim datum");
    const auto before=wing;
    for(int j=0;j<4*120;++j)wing.step(t,1,brake,0.,1./120.);
    Vec moment{};
    double net=0.;
    const auto boxes=wing.plan->cells();
    for(std::size_t j=0;j<boxes.size();++j){
        Vec at=boxes[j].center;
        if(boxes[j].recess>=0){
            const auto& insert=boxes[boxes[j].recess];
            at=(at*(boxes[j].volume_m3+insert.volume_m3)-insert.center*insert.volume_m3)/boxes[j].volume_m3;
        }
        const double delta=wing.cells[j].kg-before.cells[j].kg;
        moment+=at*delta;net+=delta;
    }
    require(std::abs(net)<1.e-6 && moment.length()>.01,"no conservative pressure redistribution");
    require((moment/wing.accounted_kg-wing.shift).length()<1.e-8,"fuel moved without its moment");

    // Equal and opposite loading on mirrored wings must give opposite
    // lateral moments even while the check valves are flowing.
    auto right=before;
    WingFeed left;
    left.fill(t,capacity,.48*capacity);
    left.equilibrate(t,0,level);
    for(int i=0;i<360;++i){
        left.step(t,0,{.21,-.9,.12},1.,1./120.);
        right.step(t,1,{-.21,-.9,.12},1.,1./120.);
    }
    require(std::abs(left.shift.x+right.shift.x)<1.e-9 &&
            std::abs(left.shift.z-right.shift.z)<1.e-9,"mirrored transfer moment");
}

void approach(bool trace,const std::string& key="Tu-144D",int duration=8,int hz=default_physics_hz,double fuel=.35){
    Terrain ground("data/terrain/strait.acd");
    Mission m;
    m.scenario=Scenario::formation;m.weather=Weather::clear;m.fuel=fuel;m.physics_hz=hz;
    const auto& field=runways()[m.runway];
    Participant own;own.aircraft=key;own.control=Control::computer;own.fuel=fuel;
    Participant other;other.aircraft="B737-800";other.right_m=12000.;other.up_m=2500.;
    m.participants={own,other};
    auto& start=m.airborne.emplace();
    start.location=field.point(-9000.,0.,480.);
    start.heading=field.heading_deg;
    start.height=start.location->alt;start.sea_level=true;start.speed=120.;
    World world("data/fdm",ground,m);
    world.assign(0,Intent::return_home,60.);
    const auto& a=world.at(0);
    const double initial=a.flight.fuel_kg;
    double lost=-1.,dry=0.,burn=0.,prior=initial;
    if(trace)std::cout<<"time_s,ax_g,az_g,nz,wet_l,wet_r,collector_l_kg,collector_r_kg,feed_l,feed_r,running,fuel_kg\n";
    for(int k=1;k<=world.hz*duration;++k){
        world.step();
        const auto& flight=a.flight;
        const auto& s=a.systems.state();
        int running=0;
        for(int i=0;i<a.spec.engine_count;++i){
            running+=flight.engines[i].running;
            burn+=flight.engines[i].fuel_kg_h/(3600.*world.hz);
        }
        if(running!=a.spec.engine_count && lost<0.)lost=k/double(world.hz);
        const auto& l=s.tanks[0];
        const auto& r=s.tanks[1];
        if(!l.wet && !r.wet)dry+=1./world.hz;
        if(trace && k%(world.hz/4)==0)
            std::cout<<k/double(world.hz)<<','<<flight.acceleration.x/gravity<<','<<flight.acceleration.z/gravity
                     <<','<<flight.nz<<','<<l.wet<<','<<r.wet<<','<<l.collector<<','<<r.collector
                     <<','<<s.feed[0]<<','<<s.feed[1]<<','<<running<<','<<flight.fuel_kg<<'\n';
        require(flight.fuel_kg<=prior+.00001,"fuel appeared without a source");
        prior=flight.fuel_kg;
    }
    std::cout<<key<<" "<<world.hz<<" Hz, exposed "<<dry<<" s, first stop "<<lost
             <<" s, burn "<<burn<<" kg, debit "<<initial-prior<<" kg\n";
    require(lost<0.,"engine stopped during the approach");
    require(std::abs(initial-prior-burn)<.025,"engine fuel debit");
}
}
int main(int argc,char** argv){
    try{
        if(argc>1)std::filesystem::current_path(argv[1]);
        const std::string mode=argc>2?argv[2]:"check";
        if(mode=="usable"){usable({argv+3,argv+std::max(3,argc)});return 0;}
        if(mode=="drain"){drain();return 0;}
        if(mode=="crossfeed"){crossfeed();return 0;}
        if(mode=="endurance"){endurance();return 0;}
        if(mode=="metered"){metered();return 0;}
        if(mode=="routes"){
            pickup_routes(true);
            for(double charge:{.10,.35})for(const char* key:{"B737-200","B737-800","Lightning-F6"}){
                std::cout<<"fuel "<<charge<<" ";
                approach(false,key,20,120,charge);
            }
            return 0;
        }
        if(mode=="paired"){
            for(int hz:{30,60,120,240,540,720})paired_flight(hz);
            return 0;
        }
        if(mode=="survey"){
            std::ofstream details,body;
            if(argc>3){
                details.open(argv[3]);
                require(details.is_open(),"cannot open per-pickup CSV");
            }
            if(argc>4){
                body.open(argv[4]);
                require(body.is_open(),"cannot open fuselage CSV");
            }
            survey(true,details.is_open()?&details:nullptr,body.is_open()?&body:nullptr);
            if(body.is_open())require(bool(body.flush()),"incomplete fuselage CSV");
            if(details.is_open())require(bool(details.flush()),"incomplete per-pickup CSV");
            return 0;
        }
        if(mode=="approaches"){
            for(const auto* key:{"Tu-144D","C-130H","SH-5","B-36J","B747-400","A380-841","A320-214","Su-17M4","Su-22M4"})
                approach(false,key,20);
            for(int hz:{30,360,540,720})approach(false,"Tu-144D",8,hz);
            return 0;
        }
        if(mode=="check"){baffles();transfer_power();rupture();cadence();redistribution();crossfeed();drain();paired_flight(120);pickup_routes(false);survey(false);}
        approach(mode=="trace");
    }catch(const std::exception& e){std::cerr<<"FAILED "<<e.what()<<'\n';return 1;}
}
