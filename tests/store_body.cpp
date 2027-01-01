// SPDX-License-Identifier: GPL-3.0-or-later
// Mechanical workbench. Inputs are a relative pose, a material and a
// velocity. No requested event, preferred fracture or target assignment.
#include <aircombat/store_body.hpp>
#include <algorithm>
#include <cmath>
#include <iostream>
#include <numeric>
#include <stdexcept>

using namespace aircombat;
namespace {
void check(bool ok,const std::string& msg){if(!ok)throw std::runtime_error(msg);}
void near(double a,double b,double tol,const std::string& msg){
    if(!(std::abs(a-b)<=tol))throw std::runtime_error(msg+" "+std::to_string(a)+" vs "+std::to_string(b));
}
Effector blank(Weapon model){
    Effector article{2,1,-1,model,{25.,119.,2400.},{0.,0.,-90.}};
    article.up={0.,1.,0.};
    return article;
}
void contours(){
    int skins=0,plates=0;
    for(int code=2;code<int(Weapon::count);++code){
        const auto type=Weapon(code);
        const auto& cells=store_skin(type);
        if(external_tank(type)){
            check(cells.empty(),"tank wall duplicated");
            continue;
        }
        check(!cells.empty(),"missing dry shell");
        const auto h=Avionics::envelope(type);
        double lo=0.,hi=0.;
        int count=0;
        for(const auto& cell:cells){
            for(const auto& p:cell.point){
                check(p.finite(),"non-finite contour vertex");
                lo=std::min(lo,p.z);hi=std::max(hi,p.z);
                check(std::abs(p.x)<=h.x+.0001 && std::abs(p.y)<=h.y+.0001,"outboard of baked envelope");
            }
            count=std::max(count,cell.interval);
        }
        near(lo,-Avionics::nose(type),.0001,"nose drift "+std::to_string(code));
        near(hi-lo,h.z*2.,.0001,"tail drift "+std::to_string(code));
        if(receiver(type)!=Receiver::none){
            const auto across=skin_spans(cells,{-1.,0.,0.},{1.,0.,0.});
            double length=0.;
            for(const auto& span:across)length+=span.end_m-span.start_m;
            check(length>=Avionics::body_radius(type)*1.94,"hole in model waist "+std::to_string(code));
        }
        check(count%4==0,"missing clocked surface");
        plates+=count;
        ++skins;
    }
    auto& cells=store_skin(Weapon::aim120c5);
    const auto fin=sweep_skin(cells,{.125,.125,2.},{.125,.125,.9},.002);
    check(fin.part>=0 && fin.interval>0,"fin not solid");
    check(sweep_skin(cells,{.125,0.,2.},{.125,0.,.9},.002).part<0,"air between fins became solid");
    check(sweep_skin(cells,{.125,.125,.9},{.125,.125,.05},.002).part<0,"fin extended to empty waist");
    std::cout<<skins<<" hulls and "<<plates<<" plates agree with baked envelopes\n";
}

StoreImpact load(Effector& article,const SectionMaterial& material,Vec start,Vec end,double speed,int family=5){
    auto round=blank(Weapon::gun);
    round.gun=family;
    const auto radius=gun_type(family).bore_mm*.0005;
    const auto site=sweep_skin(store_skin(article.type),start,end,radius);
    auto before=store_motion(article);
    const auto initial=article.damage.work_j;
    round.vel=before.point_velocity(site.local)+before.basis.world((end-start).normalized()*speed);
    const auto mv=before.velocity*before.mass+round.vel*round.mass_kg();
    const auto ke=before.kinetic_energy()+.5*round.mass_kg()*round.vel.squared();
    const auto result=cross_store(round,article,material,site,radius);
    const auto after=store_motion(article);
    near((mv-after.velocity*after.mass-round.vel*round.mass_kg()).length(),0.,1.e-8,"linear momentum");
    near(ke-after.kinetic_energy()-.5*round.mass_kg()*round.vel.squared(),result.work_j,1.e-6,"kinetic work");
    near(result.residual_j+result.work_j,result.incident_j,1.e-6,"passage budget");
    near(article.damage.work_j-initial,result.work_j,1.e-6,"double-funded structure");
    return result;
}

void passages(const SectionMaterial& material){
    const auto model=Weapon::aim120c5;
    auto fresh=blank(model);
    auto miss=fresh,wing=fresh,mild=fresh;
    const auto gap=load(miss,material,{.125,0.,2.},{.125,0.,.9},200.);
    check(gap.incident_j==0. && miss.damage.work_j==0.,"empty gap applied an impulse");
    const auto bevel=load(wing,material,{.125,.125,2.},{.125,.125,.9},200.);
    check(bevel.work_j>0. && wing.damage.fin_j>0. && !wing.damage.broken() &&
          !wing.damage.disconnected(),"plate load reached remote electronics");
    const auto light=load(mild,material,{-1.,0.,0.},{1.,0.,0.},.01);
    check(light.work_j>0. && light.stopped && !mild.damage.broken() && !mild.damage.disconnected(),"light contact");
    for(int i=0;i<StoreDamage::count;++i){
        const auto& unit=store_units[i];
        const double z=Avionics::envelope(model).z*(unit.start+unit.stop)-Avionics::nose(model);
        Vec a{-1.,0.,z},b{1.,0.,z};
        auto left=fresh,right=fresh;
        const auto x=load(left,material,a,b,360.);
        const auto y=load(right,material,b,a,360.);
        near(x.work_j,y.work_j,.001,"asymmetric passage work");
        near(x.depth_m,y.depth_m,1.e-6,"asymmetric path");
        near(left.spin.y,-right.spin.y,1.e-7,"asymmetric rotation");
        near(left.vel.x,-right.vel.x,1.e-7,"asymmetric translation");
        check(left.damage.loss[i]>0.,"unit received no work");
        for(int j=0;j<StoreDamage::count;++j)if(i!=j)near(left.damage.loss[j],0.,0.,"distant group failed");
        auto near_skin=fresh;
        const auto radius=Avionics::body_radius(model);
        a.y=b.y=radius*.93;
        const auto shallow=load(near_skin,material,a,b,360.);
        check(shallow.work_j>0. && shallow.work_j<x.work_j && near_skin.damage.loss[i]==0.,"grazing depth");
    }
    auto full=fresh,empty=fresh;
    empty.reserve=0.;
    const auto first=load(full,material,{-1.,0.,0.},{1.,0.,0.},620.);
    const auto second=load(empty,material,{-1.,0.,0.},{1.,0.,0.},620.);
    check(first.residual_j>0. && first.work_j>=second.work_j,"remaining mass ignored");
    std::cout<<"Miss, bevel, mirrored work, five inner volumes and tangential controls passed\n";
}
}
int main(int argc,char** argv){
    try{
        contours();
        const std::string root=argc>1?argv[1]:".";
        Terrain terrain(root+"/data/terrain/strait.acd");
        Mission m;m.aircraft="F-15C";m.scenario=Scenario::free;m.weather=Weather::clear;
        World w(root+"/data/fdm",terrain,m);
        passages(section_material(w.at(0).spec,Pylon0));
    }catch(const std::exception& e){std::cerr<<"store body: "<<e.what()<<"\n";return 1;}
}
