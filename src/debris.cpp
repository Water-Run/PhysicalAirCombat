// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/flight.hpp>
#include <algorithm>
#include <cmath>

namespace aircombat {
namespace {
Vec center(Vec h,int i) {
    PartState box;
    box.half=h;
    return MaterialGrid::point(box,i/16+.5,i/4%4+.5,i%4+.5);
}
Vec cell_half(Vec half){
    PartState box;
    box.half=half;
    return MaterialGrid::point(box,6.5,2.5,2.5);
}
}

Vec Debris::contact_corner(int corner) const {
    const Vec extreme=Shape{{},half,part}.corner(corner);
    if(!material.lost)return extreme;
    const auto step=cell_half(half);
    const auto offset=Shape{{},step,part}.corner(corner);
    Vec result{};
    double best=1.e30;
    for(int i=0;i<MaterialGrid::size;++i)if(material.strain[i]<1.f){
        const Vec q=center(half,i)+offset;
        const auto d=extreme-q;
        const auto distance=d.squared();
        if(distance<best){result=q;best=distance;}
    }
    return result-removed_center;
}

FragmentSet Debris::erode(Motion& body,Vec point,Vec normal,double work,bool water){
    FragmentSet chips;
    if(!(work>0.) || !(work_capacity>0.) || body.mass<=0.)return chips;
    constexpr int count=MaterialGrid::size;
    const int available=count-material.lost;
    if(available<=0)return chips;
    const double kg=body.mass/available;
    const double cost=work_capacity/available;
    const Vec cell=cell_half(half);
    const Vec contact=point+removed_center;
    const double scale=std::max(.0025,cell.squared());
    // Split the dissipated work among exposed neighbours. A sliding
    // contact leaves a permanent groove even between separate bounces.
    std::array<double,count> weights{};
    double total=0.;
    for(int i=0;i<count;++i){
        if(material.strain[i]>=1.f)continue;
        const auto r=center(half,i)-contact;
        const auto inward=r.dot(normal);
        const auto d2=r.squared()+inward*inward;
        if(d2>9.*scale)continue;
        weights[i]=std::exp(-.72*d2/scale);
        total+=weights[i];
    }
    if(total<=0.)return chips;
    std::array<bool,count> torn{};
    int broken=0;
    for(int i=0;i<count;++i)if(weights[i]>0.){
        auto& strain=material.strain[i];
        const float before=strain;
        strain=float(saturate(double(strain)+work*weights[i]/(total*cost)));
        chips.work+=(strain-before)*cost;
        material.changed=true;
        if(strain>=1.f){torn[i]=true;++broken;}
    }
    if(!broken)return chips;
    // A severed bridge must not leave floating islands in one rigid body.
    // Flood the remaining six-neighbour paths, preserving the largest.
    std::array<int,count> label{},queue{};
    int largest=0,kept=0;
    for(int i=0;i<count;++i)if(material.strain[i]<1.f&&!label[i]){
        int tail=0;
        auto visit=[&](int j){
            if(!label[j]&&material.strain[j]<1.f){label[j]=i+1;queue[tail++]=j;}
        };
        visit(i);
        for(int j=0;j<tail;++j){
            int q=queue[j];
            if(q>=16)visit(q-16);
            if(q+16<count)visit(q+16);
            if(q%16>=4)visit(q-4);
            if(q%16<12)visit(q+4);
            if(q%4)visit(q-1);
            if(q%4<3)visit(q+1);
        }
        if(tail>kept){kept=tail;largest=i+1;}
    }
    chips.owner=owner;
    chips.origin=body.pos;
    chips.wet=water;
    const double fraction=double(available-kept)/available;
    chips.fuel=water?0.:fuel*fraction;
    fuel*=1.-fraction;
    Vec displaced{};
    for(int i=0;i<count;++i){
        if(!torn[i]&&(!label[i]||label[i]==largest))continue;
        material.strain[i]=1.f;
        ++material.lost;
        const auto arm=center(half,i)-removed_center;
        auto& chip=chips.shards.emplace_back();
        chip.part=part;chip.mass=kg;chip.center=body.basis.world(arm);
        chip.half=cell;chip.axes=body.basis;
        chip.velocity=body.point_velocity(arm);
        chip.omega=body.basis.world(body.omega);
        chip.seed=double((i*137+serial*19u)%997u)/997.;
        displaced+=arm;
    }
    // The contact impulse has already been integrated. Do not give the
    // shed material an additional explosion velocity. Retain the first
    // moment and linear momentum in the new mass-centred frame.
    if(kept){
        const auto delta=displaced*(-1./kept);
        body.velocity=body.point_velocity(delta);
        body.pos=body.basis.world(delta).added_to(body.pos);
        removed_center+=delta;
    }
    mass=body.mass=kg*kept;
    work_capacity=cost*kept;
    body.inertia=Motion::box_tensor(body.mass,half);
    return chips;
}
} // namespace aircombat
