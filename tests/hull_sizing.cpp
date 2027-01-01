// SPDX-License-Identifier: GPL-3.0-or-later
// The shell sizing rule against eight transports. Inputs, skins and weights:
// NASA TM-110392, tables 4 and 8 (feet, pounds, psi). Zero fuel mass is not
// in the report and is taken as 0.75 of takeoff mass for all eight.
#include <aircombat/hull.hpp>
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <filesystem>
#include <stdexcept>
#include <string>
using namespace aircombat;
namespace {
struct Transport {
    const char* name;
    double length,diameter,nose,tail;     // ft, ft, fineness ratios
    double takeoff,wing,engines;          // lb
    double front,gear,ultimate_psi,skin_in,structure;
    bool aft_engines;
    double area,aspect,taper,thick_root,thick_tip,box,sweep; // ft2, lb of load carrying wing, deg
};
// Wing totals: table 5. Main legs stand near mid hull (CLRG2).
constexpr Transport fleet[]={
    {"B-720", 130.5,  14.21, 1.81, 2.86,  202000,23528,18202,.2963,.510,12.9,  .040, 9013,false,2460,6.958,0.333,0.1551,0.0902,11747,35},
    {"B-727", 116.67, 14.2,  2.,   2.831, 160000,17860,12759,.376, .5896,12.9, .040, 8790,true,1587,7.67,0.2646,0.154,0.09,8791,32},
    {"B-737", 90.58,  13.167,1.915,2.361, 100800,10687,8165, .35,  .5254,11.25,.036, 5089,false,1005,8.21,0.2197,0.126,0.112,5414,25},
    {"B-747", 225.167,20.2,  2.13, 3.29,  713000,88202,44290,.249, .466,13.65, .071,39936,false,5469,6.96,0.2646,0.1794,0.078,50395,37.17},
    {"DC-8",  153.,   13.5,  2.,   2.9375,335000,35330,27058,.302, .499,13.155,.050,13312,false,2927,7.52,0.1974,0.1256,0.105,19130,30.6},
    {"MD-11", 192.42, 19.75, 1.67, 2.27,  602500,62985,40955,.218, .57,11.5,   .055,25970,false,3648,7.5,0.255,0.167,0.093,35157,35},
    {"MD-83", 135.5,  11.44, 1.15, 2.73,  140000,15839,10340,.468, .597,12.5,  .055, 9410,true,1270,9.62,0.156,0.138,0.12,8720,24.16},
    {"L-1011",177.67, 19.583,1.76, 2.96,  409000,46233,34797,.359, .56,12.6,   .075,28352,false,3590,6.98,0.3,0.13,0.09,28355,35}};
}
// Mean panels of every type. With a path the table is written as JSON for
// data/panels.json, otherwise the compiled data has to agree with the rule.
int panels(const char* root){
    int bad=0,count=0;
    if(root){
        std::filesystem::current_path(root);
        std::printf("{\n  \"about\": \"Mean skin and stringers of the fuselage and of the wing covers: gauge in mm with the stringers spread over it, distance between stringers in mm, stringer share. Fitted: derived from design loads by src/hull_shell.cpp and written by build/hull_sizing. Do not edit.\",\n  \"aircraft\": {");
    }
    for(const auto id:airframe_ids()){
        const auto& spec=airframe(id);
        const Structure body(spec);
        const auto& shell=body.hull_shell();
        const auto wing=size_wing(spec);
        if(root){
            const auto row=[](const Planform::Support& p){
                std::printf("[%.3f, %.1f, %.3f]",1000.*p.gauge,1000.*p.width,p.framed);
            };
            std::printf("%s\n    \"%s\": {\"hull\": ",count?",":"",std::string(id).c_str());row(shell.panel);
            std::printf(", \"wing\": ");row(wing.panel);std::printf("}");
        }else{
            const auto same=[](const Planform::Support& a,const Planform::Support& b){
                return std::abs(a.gauge-b.gauge)<=.006*b.gauge && std::abs(a.width-b.width)<=.006*b.width &&
                       std::abs(a.framed-b.framed)<=.006;
            };
            if(!same(spec.plan.hull_support,shell.panel) || !same(spec.plan.wing_support,wing.panel)){
                ++bad;std::printf("STALE %s: run build/hull_sizing . > data/panels.json\n",std::string(id).c_str());
            }
        }
        ++count;
    }
    if(root)std::printf("\n  }\n}\n");
    return bad;
}
int main(int argc,char** argv){
    try{
        if(argc>1)return panels(argv[1]);
        constexpr double ft=.3048,lb=.45359237,psi=6894.76;
        const auto metal=section_material(airframe("B737-800"),Keel);
        double thick=0.,heavy=0.,spread_t=0.,spread_w=0.,worst_t=0.,worst_w=0.;
        double ratio_t[8],ratio_w[8],ratio_b[8],boxes=0.,spread_b=0.,worst_b=0.;
        int k=0;
        for(const auto& t:fleet){
            HullDesign d;
            const double length=t.length*ft,r=.5*t.diameter*ft,fore=2.*r*t.nose,aft=2.*r*t.tail;
            for(int i=0;i<=HullDesign::bays;++i)d.edge[i]=length*i/HullDesign::bays;
            const double zero=.75*t.takeoff*lb,hung=(t.wing+(t.aft_engines?0.:t.engines))*lb;
            double volume=0.;
            for(int i=0;i<HullDesign::bays;++i){
                const double z=.5*(d.edge[i]+d.edge[i+1]);
                const double u=z<fore?1.-z/fore:z>length-aft?1.-(length-z)/aft:0.;
                d.half[i]=d.depth[i]=r*std::sqrt(std::max(.02,z<fore?1.-u*u:1.-std::pow(u,1.6)));
                d.kg[i]=d.half[i];volume+=d.kg[i];
            }
            const double inside=zero-hung-(t.aft_engines?t.engines*lb:0.);
            for(auto& kg:d.kg)kg*=inside/volume;
            if(t.aft_engines)d.kg[int(.8*HullDesign::bays)]+=t.engines*lb;
            // Main legs carry about 0.92 of the weight and stand behind the
            // centre of gravity; the wing box lies ahead of them.
            const double leg=t.gear*length;
            d.gear=leg;d.rear=leg-.6;d.front=d.rear-.13*length;
            d.wing_kg=hung;d.wing_z=.5*(d.front+d.rear);
            d.fore=.5*d.front;d.trim_share=.05;d.trim=d.tail=.95*length;d.fin=.92*length;d.fin_arm=1.7*r;
            d.takeoff_kg=t.takeoff*lb;d.landing_kg=.9*d.takeoff_kg;
            d.stroke=.42*std::pow(d.landing_kg/70000.,.2);
            d.limit_g=2.5;d.speed_mps=130.;d.pressure_pa=t.ultimate_psi/1.5*psi;
            d.fin_force_n=.17*2.5*gravity*d.takeoff_kg; // fin of 17% of the wing area
            const auto shell=size_hull(d,{metal,metal,metal});
            const auto& mid=shell.cut[HullShell::cuts/2];
            double gauge=1.;for(const auto& c:shell.cut)if(c.half>.98*r)gauge=std::min(gauge,c.skin);
            ratio_t[k]=std::log(gauge/(t.skin_in*.0254));
            ratio_w[k]=std::log(t.structure*lb/shell.kg);
            std::printf("%-7s skin %.2f mm, published %.2f | shell %6.0f kg, load carrying %6.0f, ratio %.2f | middle sheet %.2f mm, sag %.1f hog %.1f MN m, needed %.1f %.1f\n",
                t.name,1000.*gauge,t.skin_in*25.4,shell.kg,t.structure*lb,t.structure*lb/shell.kg,
                1000.*(mid.skin+mid.stringer),mid.sag/1.e6,mid.hog/1.e6,mid.need_sag/1.e6,mid.need_hog/1.e6);
            // Exposed wing outside the body, same rule as the fleet uses.
            const double area=t.area*ft*ft,semi=.5*std::sqrt(area*t.aspect);
            const double centre=area/semi/(1.+t.taper);
            const auto rib=[&](double y){
                const double u=y/semi,chord=centre*(1.-(1.-t.taper)*u);
                const double lead=y*std::tan(t.sweep*radians)-.25*chord;
                return Rib{y,lead,lead+chord,0.,chord*std::lerp(t.thick_root,t.thick_tip,u)};
            };
            const std::array<Rib,2> ribs{rib(r),rib(semi)};
            // Zero fuel, full lift, wing and pods relieving it, as design_moment().
            const double share=std::clamp(.91-.355*r/semi,.673,.875);
            const double limit=2.5*gravity*2.*semi*(.106*share*zero-.172*.5*t.wing*lb)-
                               (t.aft_engines?0.:2.5*gravity*.5*t.engines*lb*.28*semi);
            const auto cover=size_wing(ribs,limit,.22,section_material(airframe("B737-800"),RootL));
            ratio_b[k]=std::log(t.box*lb/(2.*cover.kg));boxes+=ratio_b[k]/8.;
            std::printf("        wing box: covers %.1f mm mean, %.1f at the root, %.0f kg, load carrying %.0f, ratio %.2f\n",
                1000.*cover.panel.gauge,1000.*cover.root,2.*cover.kg,t.box*lb,std::exp(ratio_b[k]));
            thick+=ratio_t[k]/8.;heavy+=ratio_w[k]/8.;++k;
        }
        for(int i=0;i<8;++i){
            spread_t+=ratio_t[i]*ratio_t[i]/8.;spread_w+=(ratio_w[i]-heavy)*(ratio_w[i]-heavy)/8.;
            spread_b+=(ratio_b[i]-boxes)*(ratio_b[i]-boxes)/8.;worst_b=std::max(worst_b,std::abs(ratio_b[i]-boxes));
            worst_t=std::max(worst_t,std::abs(ratio_t[i]));worst_w=std::max(worst_w,std::abs(ratio_w[i]-heavy));
        }
        std::printf("skin: mean %+.0f %%, rms %.0f %%, worst %.0f %%. Structure over shell %.2f, rms %.0f %%, worst %.0f %%\n",
            100.*std::expm1(thick),100.*std::sqrt(spread_t),100.*worst_t,std::exp(heavy),100.*std::sqrt(spread_w),100.*worst_w);
        std::printf("wing box over covers %.2f, rms %.0f %%, worst %.0f %%\n",std::exp(boxes),100.*std::sqrt(spread_b),100.*worst_b);
        // The mean of the skins set the hoop stress. The scatter is the test.
        if(std::sqrt(spread_t)>.25 || worst_t>.5 || std::sqrt(spread_w)>.3 || std::sqrt(spread_b)>.2)
            throw std::runtime_error("sizing rule left the published airliners");
        if(panels(nullptr))return 1;
    }catch(const std::exception& e){std::fprintf(stderr,"FAILED %s\n",e.what());return 1;}
}
