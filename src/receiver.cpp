// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <aircombat/receiver.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>

namespace aircombat {
namespace {
constexpr double tau=2.*std::numbers::pi;
using L=ReceiverLayout;
constexpr L dark{};
constexpr L radial{L::radial,0,{{{L::hub,.98,5,.48,0.}}}};
constexpr L staggered{L::staggered,0,{{{L::hub,.55,4,.47,0.},{.55,.98,4,.59,.64}}}};
constexpr L short_staggered{L::staggered,1,staggered.bands};
constexpr L stripes{L::striped,1,{{{L::hub,.40,7,.38,.12},{.40,.70,7,.49,.25},{.70,.98,7,.61,.39}}}};
constexpr L dry_stripes{L::striped,0,stripes.bands};
constexpr L cooled_stripes{L::striped,2,stripes.bands};
constexpr L crosses{L::interleaved,1,{{{L::hub,.33,3,.62,.1},{.33,.62,6,.45,.4},{.62,.98,9,.56,.14}}}};
constexpr L cooled_crosses{L::interleaved,2,crosses.bands};
constexpr L reflected{L::external,0};
constexpr L active{L::active,0};
constexpr L array{L::imaging,2};

constexpr auto coordinates=[]{
    std::array<double,detector_grid> result{};
    for(int i=0;i<detector_grid;++i)result[i]=(2.*i+1.-detector_grid)/detector_grid;
    return result;
}();

using Axis=std::array<double,detector_grid>;
Axis blur(double coord){
    Axis line;
    for(int i=0;i<detector_grid;++i){
        const double delta=coordinates[i]-coord;
        line[i]=std::exp(-44.*delta*delta);
    }
    return line;
}

// Educational finite spot. One bright core and a broader penumbra;
// optical power outside the pupil is lost, not re-normalised.
constexpr std::array<std::array<double,2>,8> circle{{
    {1.,0.},{.7071067811865476,.7071067811865476},{0.,1.},{-.7071067811865476,.7071067811865476},
    {-1.,0.},{-.7071067811865476,-.7071067811865476},{0.,-1.},{.7071067811865476,-.7071067811865476}}};
}

const ReceiverLayout& receiver_layout(Weapon w){
    switch(w){
    case Weapon::aim9b:return radial;
    case Weapon::r3s:case Weapon::pl2:case Weapon::pl2b:return staggered;
    case Weapon::r60:return short_staggered;
    case Weapon::aim9l:case Weapon::pl5e:case Weapon::magic2:return stripes;
    case Weapon::tc1:case Weapon::aim9p4:return dry_stripes;
    case Weapon::pl8:return crosses;
    case Weapon::r27t:return cooled_stripes;
    case Weapon::aim9m:case Weapon::r73:return cooled_crosses;
    default:break;
    }
    switch(receiver(w)){
    case Receiver::reflected:return reflected;
    case Receiver::active:return active;
    case Receiver::imaging:return array;
    default:return dark;
    }
}

double ReceiverLayout::mask(double x,double y,double phase)const{
    const double radius2=x*x+y*y;
    if(!(radius2<1.) || pattern==none)return 0.;
    if(!wheel())return 1.;
    for(const auto& band:bands){
        if(!band.apertures || radius2<band.inner*band.inner || radius2>=band.outer*band.outer)continue;
        const double a=(std::atan2(y,x)-phase-band.offset)*band.apertures/tau;
        return a-std::floor(a)<band.fraction?1.:0.;
    }
    return 0.;
}

void DetectorField::add(double x,double y,double intensity){
    if(!(intensity>0.) || !std::isfinite(x+y+intensity) || count==points.size())return;
    points[count++]={x,y,intensity};
}

bool DetectorState::powered(const DetectorField& field)const{
    return field.powered && (field.external_power || energy>0.);
}

DetectorReading DetectorState::expose(const ReceiverLayout& layout,const DetectorField& field,DetectorPixels* image,
                                      ReceivedLight* receipts)const{
    DetectorReading result;
    if(image)image->fill(0.);
    if(receipts)receipts->fill(0.);
    if(layout.pattern==L::none)return result;
    const bool on=powered(field);
    result.gain=layout.radio()?1.:std::clamp(.76-.009*(element-12.),.12,1.);
    if(!field.uncovered || field.count==0 || (layout.pattern==L::active && !on))return result;
    double flux=0.;
    if(layout.pattern==L::imaging){
        DetectorPixels scratch;
        auto& pixels=image?*image:scratch;
        if(!image)pixels.fill(0.);
        const bool separate=receipts && field.count>1;
        struct Profile {Axis x,y;};
        std::array<Profile,DetectorField::max_points> light_profiles;
        for(size_t i=0;i<field.count;++i){
            const auto& light=field.points[i];
            result.input+=light.intensity;
            const auto x=blur(light.x),y=blur(light.y);
            if(separate)light_profiles[i]={x,y};
            for(int v=0;v<detector_grid;++v){
                const double line=light.intensity*y[v];
                for(int u=0;u<detector_grid;++u)pixels[v*detector_grid+u]+=x[u]*line;
            }
        }
        for(int v=0;v<detector_grid;++v)for(int u=0;u<detector_grid;++u){
            double& cell=pixels[v*detector_grid+u];
            const double x=coordinates[u],y=coordinates[v];
            if(x*x+y*y>1. || cell<=0.){cell=0.;continue;}
            if(separate){
                // Overlapping spots share a saturated element in proportion
                // to their contribution. Outside the pupil no source is read.
                const double scale=1./std::max(1.,cell);
                for(size_t i=0;i<field.count;++i){
                    const auto& p=light_profiles[i];
                    (*receipts)[i]+=p.x[u]*p.y[v]*field.points[i].intensity*scale;
                }
            }
            cell=saturate(cell);
            flux+=cell;
            result.x+=cell*x;result.y+=cell*y;
            result.transmitted=std::max(cell,result.transmitted);
        }
        if(receipts && field.count==1)(*receipts)[0]=flux;
    }else{
        for(size_t i=0;i<field.count;++i){
            const auto& light=field.points[i];
            result.input+=light.intensity;
            double received=layout.mask(light.x,light.y,phase);
            if(layout.wheel()){
                double field_sum=0.,halo=0.;
                for(const auto& tap:circle){
                    field_sum+=layout.mask(light.x+tap[0]*L::core,light.y+tap[1]*L::core,phase);
                    halo+=layout.mask(light.x+tap[0]*L::skirt,light.y+tap[1]*L::skirt,phase);
                }
                received=.2*received+.05*(field_sum+halo);
            }
            const double strength=received*light.intensity;
            if(receipts)(*receipts)[i]=strength;
            flux+=strength;
            result.x+=strength*light.x;result.y+=strength*light.y;
        }
        result.transmitted=saturate(flux);
    }
    if(flux>1.e-12){result.x/=flux;result.y/=flux;}
    result.response=on?result.transmitted*result.gain:0.;
    return result;
}

void DetectorState::step(const ReceiverLayout& layout,const DetectorField& field,DetectorPixels* image,
                         ReceivedLight* receipts){
    if(layout.pattern==L::none)return;
    const bool on=powered(field);
    const bool cooling=field.cooler && on && layout.cooling>0 && cold_store>0.;
    const double demand=on?((layout.pattern==L::active?1.5:layout.radio()?.95:.72)+(cooling?.91:0.)):0.;
    const double draw=field.external_power?demand*step_s:std::min(energy,demand*step_s);
    if(field.external_power)external_j+=draw;
    else energy=std::max(0.,energy-draw);
    draw_w=draw/step_s;
    spent_j+=draw;
    const double ambient=(field.ambient-housing)*.75*step_s;
    const double path=(housing-element)*.135*step_s;
    double pumped=0.;
    if(cooling){
        const double cop=layout.cooling==1?1.55:2.1;
        pumped=std::min(cold_store,draw*cop/(1.+.014*std::max(0.,housing-element)));
        if(layout.cooling==1)cold_store=std::max(0.,cold_store-pumped);
    }
    ambient_j+=ambient;
    pumped_j+=pumped;
    housing+=(ambient-path+pumped+.85*draw)/housing_capacity;
    element+=(path-pumped+.15*draw)/element_capacity;
    if(layout.wheel()){
        angular_speed=std::lerp(angular_speed,on?1.27:0.,-std::expm1(-step_s/.22));
        phase=std::fmod(phase+angular_speed*step_s,tau);
    }
    reading=expose(layout,field,image,receipts);
    output=std::lerp(output,reading.response,-std::expm1(-step_s/(layout.cooling?.032:.049)));
}

void DetectorState::advance(const ReceiverLayout& layout,const DetectorField& field,double dt,ReceivedLight* receipts){
    if(layout.pattern==L::none || !(dt>0.) || !std::isfinite(dt))return;
    pending_s+=dt;
    while(pending_s+1.e-11>=step_s){
        step(layout,field,nullptr,pending_s+1.e-11<2.*step_s?receipts:nullptr);
        pending_s=std::max(0.,pending_s-step_s);
    }
}

double DetectorState::heat_error()const{
    return (housing-22.)*housing_capacity+(element-22.)*element_capacity-spent_j-ambient_j;
}

double DetectorState::battery_error()const{
    return capacity_j+external_j-energy-spent_j;
}
} // namespace aircombat
