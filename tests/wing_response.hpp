// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <aircombat/flight.hpp>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string_view>

// Optional observation bench for the initial-value test. It does not
// represent a recovered control history. All later loads are solver output.
namespace wing_response {
using namespace aircombat;

struct Surface {
    double total=0.,material=0.,effective=0.;
    int holes=0;
};

inline double edge(const Planform& plan,int row){
    constexpr int count=span_cells/2;
    const double start=plan.ribs[0].span,seam=plan.ribs[plan.division].span;
    const double tip=plan.ribs[plan.count-1].span;
    return row<count?std::lerp(start,seam,double(row)/count):std::lerp(seam,tip,double(row-count)/count);
}

inline Surface area(const Structure& frame,int side){
    const auto& plan=frame.spec().plan;
    const auto& wing=frame.wing_state(side);
    Surface result;
    for(int row=0;row<span_cells;++row){
        const auto x=edge(plan,row),y=edge(plan,row+1);
        const double strip=plan.at(.5*(x+y)).chord()*(y-x);
        result.total+=strip;
        int missing=0;
        for(int j=0;j<depth_cells;++j)missing+=wing.hole(row,j);
        result.holes+=missing;
        const int owner=(row<span_cells/2?RootL:WingL)+side;
        if(!frame.part(owner).detached)result.material+=strip*(1.-double(missing)/depth_cells);
    }
    for(const auto& strip:wing.strip)result.effective+=strip.area*strip.fraction;
    return result;
}

// Integral grid coordinates, with no global-body impulse. The two
// one-web profiles differ in the surviving chord station only.
inline void pierce(Structure& frame,int side,int row,int kept,bool single){
    const auto& plan=frame.spec().plan;
    const int part=(row<span_cells/2?RootL:WingL)+side;
    const auto rib=plan.at(.5*(edge(plan,row)+edge(plan,row+1)));
    const auto& sheet=frame.wing_state(side);
    const auto pulse=.001*frame.part(part).mass*section_material(frame.spec(),part).specific_work();
    for(int j=0;j<depth_cells;++j){
        if(single?j!=kept:j==kept)continue;
        const auto point=rib.point(side,(j+.5)/depth_cells);
        for(int n=0;n<80 && !sheet.hole(row,j);++n)
            frame.crush(part,point,{},.08,pulse,row/5);
        if(!sheet.hole(row,j))throw std::runtime_error("incomplete material fixture");
    }
    if(!single && sheet.hole(row,kept))throw std::runtime_error("missing prescribed ligament");
}

inline void check(bool value,const char* text){if(!value)throw std::runtime_error(text);}

// A measured transverse boundary is input to the experiment. Use the
// ordinary material grid and connectivity pass to remove the strip,
// without giving the rigid body an arbitrary collision impulse. Preparation
// work is external to the free-flight energy ledger and is reported apart.
inline double prepare(Structure& frame,int side,double station){
    const auto& plan=frame.spec().plan;
    check(station>plan.ribs[0].span && station<plan.ribs[plan.count-1].span,"station outside the wing");
    int row=1;
    for(int i=2;i<span_cells;++i)
        if(std::abs(edge(plan,i)-station)<std::abs(edge(plan,row)-station))row=i;
    const int part=(row<span_cells/2?RootL:WingL)+side;
    const double spacing=edge(plan,row+1)-edge(plan,row);
    const auto rib=plan.at(edge(plan,row)+.5*spacing);
    const auto& panel=frame.wing_state(side);
    double supplied=0.;
    for(int j=0;j<depth_cells;++j){
        const auto rest=rib.point(side,(j+.5)/depth_cells);
        const auto at=rest+panel.offset(plan,rest);
        constexpr double pulse=14000.;
        for(int pass=0;pass<180 && !panel.hole(row,j);++pass){
            frame.crush(part,at,{},.081,pulse,row/5);
            supplied+=pulse;
        }
        check(panel.hole(row,j),"incomplete initial material boundary");
    }
    int outer=-1;
    for(int i=0;i<span_cells;++i)for(int j=0;j<depth_cells;++j)
        if(!panel.hole(i,j))outer=i;
    const double end=edge(plan,outer+1);
    check(std::abs(end-station)<=.5*spacing+1.e-6,"excess loss beyond the initial transverse strip");
    std::cerr<<"initial edge "<<end<<" m, spacing "<<spacing<<" m, preparation "<<supplied<<" J\n";
    return end;
}

using Cut=double (*)(Structure&,int,double);

inline void run(Terrain& terrain,const Mission& mission,std::string_view trial,double seconds,
                double edge_m,Cut cut){
    World w("data/fdm",terrain,mission);
    auto& a=w.at(0);
    const auto& f=a.flight;
    const auto& frame=a.structure;
    if(trial=="skin" || trial=="spar")pierce(a.structure,0,span_cells/2+7,trial=="skin"?2:3,false);
    else if(trial=="pierced")pierce(a.structure,0,span_cells/2+7,6,true);
    else if(trial=="inboard")pierce(a.structure,0,span_cells/2-7,6,true);
    else if(trial=="port" || trial=="starboard" || trial=="hold" || trial=="roll" || trial=="coordinated")
        cut(a.structure,trial=="starboard",edge_m);
    else if(trial!="intact")throw std::invalid_argument("unknown response trial");
    if(trial=="hold")a.command("level",1.);
    if(trial=="roll" || trial=="coordinated")a.input.touch.roll=1.;
    if(trial=="coordinated")a.input.touch.yaw=1.;
    std::cout<<std::setprecision(12)
        <<"trial,hz,step,s,wall_s,status,bank_deg,p_dps,pitch_deg,q_dps,heading_deg,r_dps,"
          "alpha_deg,beta_deg,nz,tas_mps,altitude_m,climb_mps,qbar_Pa,kg,fuel_kg,cg_x,cg_y,cg_z,Ixx,"
          "aero_roll_Nm,aero_pitch_Nm,aero_yaw_Nm,net_roll_Nm,net_pitch_Nm,net_yaw_Nm,"
          "input_roll,input_pitch,input_yaw,level,control_roll,control_pitch,control_yaw,"
          "lost_links,first_release_s,part,release_kg,free_body_s";
    for(auto side:{"L","R"})for(auto name:{"total_m2","remaining_m2","effective_m2","holes","lift_N",
            "aileron_deg","aileron_jammed","aileron_authority","pressure","thrust_N","N2","running","separation_s"})
        std::cout<<','<<side<<'_'<<name;
    std::cout<<'\n';
    std::array<double,2> engine{-1.,-1.};
    double release=-1.,released_kg=0.,free_body=-1.;
    int part=-1;
    // The connectivity pass can release another island on the very
    // first loaded step. Do not lump it in with the prepared cut.
    std::array<bool,part_count> initial_members{};
    for(int id=0;id<part_count;++id)initial_members[id]=frame.part(id).detached;
    std::array<std::array<float,patch_count>,2> initial_grid{
        frame.wing_state(0).damage,frame.wing_state(1).damage};
    const auto prepared=[&](const Debris& piece){
        if(piece.part<0 || piece.part>=part_count)return false;
        if(piece.cluster.empty() || piece.part<RootL || piece.part>WingR)return initial_members[piece.part];
        const auto& grid=initial_grid[(piece.part-RootL)%2];
        return std::all_of(piece.cluster.begin(),piece.cluster.end(),[&](const auto& cell){
            return cell.tile>=0 && cell.tile<patch_count && grid[cell.tile]>=1.f;
        });
    };
    const auto begin=std::chrono::steady_clock::now();
    const int steps=std::lround(seconds*w.hz);
    for(int k=0;k<=steps;++k){
        if(k)w.step();
        bool changed=false;
        if(release<0.)for(const auto& piece:w.debris){
            if(piece.owner!=a.id || piece.carrier || prepared(piece))continue;
            part=piece.part;released_kg=piece.mass;release=w.time()-piece.age;
            changed=true;break;
        }
        if(!a.alive() && free_body<0.){free_body=w.time();changed=true;}
        for(int j:{0,1})if(engine[j]<0. && frame.part(engine_part(j)).detached){
            engine[j]=w.time();changed=true;
        }
        bool mark=k<4 || k==steps || k==w.hz/10;
        for(int t:{1,3,5,10,20,53})mark|=k==t*w.hz;
        if(!mark && !changed && a.end!=End::shattered)continue;
        // This bench is airborne, without stores or external impulses.
        // Add the two axial jet couples at the loaded CG. Once handed
        // off, the free-body solver applies thrust at each nacelle.
        Vec net{f.aero_pitch_nm,-f.aero_yaw_nm,-f.aero_roll_nm};
        for(int i=0;i<a.spec.engine_count;++i){
            const auto& pod=frame.part(engine_part(i));
            if(pod.detached || pod.contained)continue;
            const Vec point=a.alive()?a.spec.units[i].point:pod.center;
            net+=(point-f.mass_center).cross({0.,0.,-f.engines[i].thrust_n});
        }
        const auto& sys=a.systems.state();
        const auto& cmd=a.commands.stick;
        const auto elapsed=std::chrono::duration<double>(std::chrono::steady_clock::now()-begin).count();
        std::cout<<trial<<','<<w.hz<<','<<k<<','<<w.time()<<','<<elapsed<<','<<int(a.end)
                 <<','<<f.roll_deg<<','<<f.p_rad_s/radians<<','<<f.pitch_deg<<','<<f.q_rad_s/radians
                 <<','<<f.heading_deg<<','<<f.r_rad_s/radians<<','<<f.alpha_deg<<','<<f.beta_deg
                 <<','<<f.nz<<','<<f.tas_mps<<','<<f.altitude_m<<','<<f.climb_mps<<','<<f.qbar_pa
                 <<','<<f.mass_kg<<','<<f.fuel_kg<<','<<f.mass_center.x<<','<<f.mass_center.y
                 <<','<<f.mass_center.z<<','<<f.inertia_kg_m2[0]<<','<<f.aero_roll_nm
                 <<','<<f.aero_pitch_nm<<','<<f.aero_yaw_nm<<','<<-net.z<<','<<net.x<<','<<-net.y
                 <<','<<cmd.roll<<','<<cmd.pitch<<','<<cmd.yaw<<','<<a.task.autopilot
                 <<','<<sys.controls.roll<<','<<sys.controls.pitch<<','<<sys.controls.yaw
                 <<','<<frame.broken_links()<<','<<release<<','<<part<<','<<released_kg<<','<<free_body;
        for(int side:{0,1}){
            const auto shape=area(frame,side);
            const auto& wing=frame.wing_state(side);
            const auto& drive=f.engines[side];
            std::cout<<','<<shape.total<<','<<shape.material<<',';
            // The ordinary strip table is not updated on free bodies.
            if(k && a.alive())std::cout<<shape.effective;
            std::cout<<','<<shape.holes<<',';
            if(k && a.alive())std::cout<<wing.normal;
            std::cout<<','<<wing.aileron.angle/radians<<','<<wing.aileron.jammed<<',';
            if(k && a.alive())std::cout<<wing.control;
            std::cout<<','<<sys.hydraulic[side]<<','<<drive.thrust_n<<','<<drive.n2<<','<<drive.running
                     <<','<<engine[side];
        }
        std::cout<<std::endl;
        if(a.end==End::shattered)break;
    }
}
} // namespace wing_response
