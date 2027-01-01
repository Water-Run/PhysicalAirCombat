// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/wind_cone.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <utility>

namespace aircombat {
namespace {
constexpr int free_links=WindCone::links-WindCone::framed;
using Column=std::array<double,free_links>;
constexpr double gravity=9.80665,link=WindCone::length/WindCone::links;
// Cross-flow drag of a cylinder below the critical Reynolds number, and skin
// friction along the cloth.
constexpr double across=1.1,along=.01;
// A folded tube carries this angle before its full moment, radians.
constexpr double bend=.06;

struct Loads {
    std::array<double,WindCone::links+1> radius{},pressure{};
    std::array<double,WindCone::links> weight{},fold{};
    double dynamic=0.;
};
// Moment about the upper joint of every free link, positive where it lifts.
Column moments(const Loads& s,const Column& droop,double* drag=nullptr,double* lift=nullptr){
    Column out{};
    double fx=0.,fy=0.,below=0.;
    for(int k=free_links-1;k>=0;--k){
        const int i=k+WindCone::framed;
        const double t=droop[k],c=std::cos(t),v=std::sin(t);
        const double r=.5*(s.radius[i]+s.radius[i+1]);
        const double normal=s.dynamic*across*2.*r*link*v*std::abs(v);
        const double pull=.5*(s.pressure[i]+s.pressure[i+1])*std::numbers::pi*(s.radius[i]*s.radius[i]-s.radius[i+1]*s.radius[i+1])
            +s.dynamic*along*2.*std::numbers::pi*r*link*c*std::abs(c);
        // The pressure inside keeps a tube straight up to the moment that
        // folds it, pi p r3. The cloth alone has next to none.
        const double d=t-(k?droop[k-1]:0.);
        const double joint=s.fold[i]*d/std::sqrt(bend*bend+d*d)+.002*d;
        out[k]=(.5*normal-.5*s.weight[i]*c+fx*v+fy*c)*link+joint-below;
        below=joint;
        fx+=normal*v+pull*c;
        fy+=normal*c-pull*v-s.weight[i];
    }
    if(drag)*drag=fx;
    if(lift)*lift=fy;
    return out;
}
double largest(const Column& v){
    double m=0.;
    for(const double x:v)m=std::max(m,std::abs(x));
    return m;
}
Column solved(std::array<Column,free_links> a,Column b){
    for(int i=0;i<free_links;++i){
        int best=i;
        for(int j=i+1;j<free_links;++j)if(std::abs(a[j][i])>std::abs(a[best][i]))best=j;
        std::swap(a[i],a[best]);std::swap(b[i],b[best]);
        for(int j=i+1;j<free_links;++j){
            const double f=a[j][i]/a[i][i];
            for(int k=i;k<free_links;++k)a[j][k]-=f*a[i][k];
            b[j]-=f*b[i];
        }
    }
    for(int i=free_links-1;i>=0;--i){
        for(int k=i+1;k<free_links;++k)b[i]-=a[i][k]*b[k];
        b[i]/=a[i][i];
    }
    return b;
}
} // namespace

WindCone wind_cone(double speed,double density){
    Loads s;
    s.dynamic=.5*std::max(0.,density)*speed*speed;
    for(int i=0;i<=WindCone::links;++i)s.radius[i]=WindCone::radius(double(i)/WindCone::links);
    for(int i=0;i<=WindCone::links;++i){
        // The air leaves through the small end at the speed of the wind. In
        // the wider part it is slower, and its pressure is higher by that.
        const double ratio=s.radius[WindCone::links]/s.radius[i];
        s.pressure[i]=s.dynamic*(1.-ratio*ratio*ratio*ratio);
    }
    for(int i=0;i<WindCone::links;++i){
        s.weight[i]=WindCone::cloth*gravity*std::numbers::pi*(s.radius[i]+s.radius[i+1])*link;
        s.fold[i]=std::numbers::pi*s.pressure[i]*s.radius[i]*s.radius[i]*s.radius[i];
    }
    Column droop;
    droop.fill(s.dynamic>0.?.25*std::numbers::pi:.5*std::numbers::pi);
    auto left=moments(s,droop);
    // Implicit steps of the overdamped cloth, longer as it comes to rest.
    for(int step=0;step<60 && largest(left)>1.e-9;++step){
        constexpr double h=1.e-6;
        std::array<Column,free_links> slope{};
        for(int k=0;k<free_links;++k){
            auto moved=droop;
            moved[k]+=h;
            const auto other=moments(s,moved);
            for(int j=0;j<free_links;++j)slope[j][k]=(other[j]-left[j])/h;
        }
        const double damping=.5*largest(left);
        Column push;
        for(int k=0;k<free_links;++k){slope[k][k]+=damping;push[k]=-left[k];}
        const auto change=solved(slope,push);
        for(int k=0;k<free_links;++k)droop[k]+=std::clamp(change[k],-.3,.3);
        left=moments(s,droop);
    }
    WindCone out;
    moments(s,droop,&out.drag,&out.lift);
    out.residual=largest(left);
    for(int i=0;i<WindCone::links;++i){
        const int k=i-WindCone::framed;
        if(k>=0)out.droop[i]=droop[k];
        // The air opens the section once it pushes harder than the cloth weighs.
        const double c=std::cos(out.droop[i]);
        out.filled[i]=k<0?1.:std::min(1.,s.dynamic*c*c/(WindCone::cloth*gravity));
    }
    return out;
}
} // namespace aircombat
