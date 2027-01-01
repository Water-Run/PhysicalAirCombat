// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/motion.hpp>
#include <algorithm>
#include <cmath>
#include <numbers>
#include <limits>

namespace aircombat {
namespace {
// A ray aimed at the nearest point often lands exactly on a mesh
// crease. All incident faces at the same entry time constrain motion.
// Project the incoming direction onto their normal cone. The squared
// projection is the share of kinetic energy normal to the feature.
struct EntryFaces {
    static constexpr double tie=1.e-10; // fraction of the local cell chord
    std::array<Vec,12> normals; // two triangles per face
    int count=0;

    void add(double offset,Vec normal){
        // A new cell starts with first.fraction == 2. An accepted
        // point is in [0,1], so the first face always starts a new set.
        if(offset< -tie)count=0;
        normals[count++]=normal;
    }
    double normal_share(Vec incident)const{
        double best=0.;
        for(int i=0;i<count;++i){
            const auto a=normals[i];
            const double p=a.dot(incident);
            best=std::max(best,p*p);
            for(int j=0;j<i;++j){
                const auto b=normals[j];
                const auto edge=a.cross(b);
                const double d=edge.squared();
                if(d<=1.e-18)continue;
                const double q=b.dot(incident),c=a.dot(b);
                const double along=edge.dot(incident);
                // The edge is active only when both reactions push.
                // A direction outside that wedge sees one face.
                if(p>=c*q && q>=c*p)best=std::max(best,1.-along*along/d);
                for(int k=0;k<j;++k){
                    const auto v=normals[k];
                    const double det=edge.dot(v);
                    if(std::abs(det)<1.e-10)continue;
                    // A nonnegative combination of three independent
                    // normals has no sliding component at a vertex.
                    if(along*det>=0. && b.cross(v).dot(incident)*det>=0. &&
                       v.cross(a).dot(incident)*det>=0.)return 1.;
                }
            }
        }
        return saturate(best);
    }
};

// Test the plane interior and the rounded edges separately. Padding an
// axis-aligned box would report a corner strike in empty space.
struct Sweep {
    Vec start,delta;
    double radius;
    FlightSurface first;
    bool overlaps(const Shape& box)const{
        const auto origin=start-box.center;
        double lo=0.,hi=std::min(1.,first.fraction);
        auto clip=[&](double x,double d,double half){
            const double extent=half+radius;
            if(std::abs(d)<1.e-12)return std::abs(x)<=extent;
            double a=(-extent-x)/d,b=(extent-x)/d;
            if(a>b)std::swap(a,b);
            lo=std::max(lo,a);hi=std::min(hi,b);
            return lo<=hi+1.e-10;
        };
        return clip(origin.x,delta.x,box.half.x) &&
               clip(origin.y,delta.y,box.half.y) &&
               clip(origin.z,delta.z,box.half.z);
    }
    void accept(const SkinCell& cell,double t,Vec q,Vec normal){
        if(t<0. || t>1. || t>=first.fraction)return;
        first={cell.bounds.part,t,start+delta*t,q,normal,cell.interval,cell.panel};
    }
    static double entry(Vec q,Vec v,double r){
        const double c=q.squared()-r*r;
        if(c<=0.)return 0.;
        const double b=q.dot(v),a=v.squared();
        if(b>=0. || a<1.e-22)return 2.;
        const auto disc=b*b-a*c;
        return disc>=0.?c/(-b+std::sqrt(disc)):2.;
    }
    void edge(const SkinCell& cell,Vec a,Vec b){
        const Vec axis=b-a;
        const double length2=axis.squared();
        if(length2<1.e-20)return;
        const Vec q=start-a;
        const double u=q.dot(axis)/length2,du=delta.dot(axis)/length2;
        const double t=entry(q-axis*u,delta-axis*du,radius);
        const double along=u+t*du;
        if(along>=0. && along<=1. && t<=1.){
            const Vec point=a+axis*along;
            accept(cell,t,point,(start+delta*t-point).normalized());
        }
    }
    void face(const SkinCell& cell,Vec a,Vec b,Vec c,EntryFaces* entry){
        const Vec cross=(b-a).cross(c-a);
        if(cross.squared()<1.e-20)return;
        Vec n=cross.normalized();
        double d=(start-a).dot(n);
        if(d<0.){d=-d;n=-n;}
        const double speed=-delta.dot(n);
        if(d>radius && speed<=1.e-12)return;
        const double t=d<=radius?0.:(d-radius)/speed;
        if(t>1. || (t>=first.fraction && (!entry || t-first.fraction>EntryFaces::tie)))return;
        const auto p=start+delta*t-n*(d-speed*t);
        if((b-a).cross(p-a).dot(cross)<-1.e-11 ||
           (c-b).cross(p-b).dot(cross)<-1.e-11 ||
           (a-c).cross(p-c).dot(cross)<-1.e-11)return;
        if(entry)entry->add(t-first.fraction,n);
        accept(cell,t,p,n);
    }
    void faces(const SkinCell& cell,EntryFaces* entry=nullptr){
        const auto& v=cell.point;
        for(int axis=0;axis<3;++axis){
            const int u=1<<((axis+1)%3),w=1<<((axis+2)%3);
            for(int j:{0,1<<axis}){
                face(cell,v[j],v[j|u],v[j|u|w],entry);
                face(cell,v[j],v[j|u|w],v[j|w],entry);
                if(radius>0.)edge(cell,v[j],v[j|u|w]);
            }
        }
    }
};
}
FlightSurface sweep_skin(const std::vector<SkinCell>& skin,Vec start,Vec end,double clearance){
    Sweep test{start,end-start,std::max(0.,clearance),{}};
    for(const auto& cell:skin){
        if(!test.overlaps(cell.bounds))continue;
        test.faces(cell);
        const auto& v=cell.point;
        if(clearance>0.)for(int i=0;i<8;++i){
            for(int bit:{1,2,4})if(!(i&bit))test.edge(cell,v[i],v[i|bit]);
            const auto t=Sweep::entry(start-v[i],test.delta,clearance);
            if(t<=1.)test.accept(cell,t,v[i],(start+test.delta*t-v[i]).normalized());
        }
    }
    return test.first;
}

namespace {
// All the rays of a burst leave one point. For each octant keep the
// cells whose bounds can be reached in that octant. This rejects entire
// far-side sections without sorting or reordering any coincident seams.
// No material fields are cached. Work and holes can change on every ray.
struct SpanIndex {
    struct Candidate { Vec center; double tangent; size_t cell; };
    std::array<std::vector<Candidate>,8> lists;
    static unsigned octant(Vec dir){return (dir.x<0.)+2*(dir.y<0.)+4*(dir.z<0.);}
    SpanIndex(const std::vector<SkinCell>& skin,Vec origin){
        for(auto& list:lists)list.reserve(skin.size()/4+8);
        for(size_t i=0;i<skin.size();++i){
            const auto& box=skin[i].bounds;
            const auto c=box.center-origin;
            const auto h=box.half+Vec{1.e-8,1.e-8,1.e-8};
            const double square=c.squared()-h.squared();
            const auto tangent=square>0.?std::sqrt(square)-1.e-8:-std::numeric_limits<double>::infinity();
            const unsigned negative=(c.x< -h.x)+2*(c.y< -h.y)+4*(c.z< -h.z);
            const unsigned positive=(c.x>h.x)+2*(c.y>h.y)+4*(c.z>h.z);
            const unsigned free=7u^(negative|positive);
            for(unsigned bits=free;;bits=(bits-1)&free){
                lists[negative|bits].push_back({c,tangent,i});
                if(!bits)break;
            }
        }
    }
};

struct FacedSpan:SkinSpan { double normal_share; };
template<bool grouped,class Span>
void trace_spans(const std::vector<SkinCell>& skin,Vec start,Vec end,
                 const SpanIndex* groups,std::vector<Span>& spans,EntryFaces* faces=nullptr){
    spans.clear();
    const auto length=(end-start).length();
    if(!start.finite() || !end.finite() || !(length>1.e-8))return;
    const auto dir=(end-start)/length;
    const Sweep segment{start,end-start,0.,{}};
    const auto* list=grouped?&groups->lists[SpanIndex::octant(end-start)]:nullptr;
    const size_t count=grouped?list->size():skin.size();
    for(size_t i=0;i<count;++i){
        size_t index=i;
        if constexpr(grouped){
            const auto& patch=(*list)[i];
            // The ray must at least enter the sphere enclosing the box.
            if(dir.dot(patch.center)<patch.tangent)continue;
            index=patch.cell;
        }
        const auto& cell=skin[index];
        const auto& box=cell.bounds;
        if(!segment.overlaps(box))continue;
        // Find both faces from outside the cell. The actual segment may
        // start inside the cell or terminate before reaching the far side.
        const double mid=(box.center-start).dot(dir),r=box.half.length()+1.e-5;
        Sweep in{start+dir*(mid-r),dir*(2.*r),0.,{}};
        Sweep out{start+dir*(mid+r),dir*(-2.*r),0.,{}};
        // Only pressure samples need the incident normal. Keep the
        // earliest actual fraction, even for co-incident triangles.
        in.faces(cell,faces);out.faces(cell);
        if(in.first.part<0 || out.first.part<0)continue;
        const double begin=std::max(0.,mid-r+2.*r*in.first.fraction);
        const double stop=std::min(length,mid+r-2.*r*out.first.fraction);
        if(stop-begin<1.e-7)continue;
        const SkinSpan span{begin,stop,box.part,cell.interval,cell.panel,cell.bearing_cell,cell.store_band};
        if constexpr(grouped)spans.push_back({span,faces?faces->normal_share(-dir):1.});
        else spans.push_back(span);
    }
    if(spans.size()<2)return;
    std::sort(spans.begin(),spans.end(),[](const SkinSpan& a,const SkinSpan& b){
        if(a.start_m!=b.start_m)return a.start_m<b.start_m;
        if(a.end_m!=b.end_m)return a.end_m>b.end_m;
        if(a.part!=b.part)return a.part<b.part;
        if(a.store_band!=b.store_band)return a.store_band>b.store_band;
        if(a.interval!=b.interval)return a.interval<b.interval;
        if(a.panel!=b.panel)return a.panel<b.panel;
        return a.bearing_cell<b.bearing_cell;
    });
    // Curved lofts, wheel patches and neighbouring cells can overlap.
    // Clip seams before doing any work. Never bridge a gap in a carrier.
    std::array<double,part_count> covered{};
    size_t used=0;
    for(auto span:spans){
        auto& prior=covered.at(span.part);
        span.start_m=std::max(span.start_m,prior);
        if(span.end_m-span.start_m<1.e-7)continue;
        prior=span.end_m;
        if(used){
            auto& last=spans[used-1];
            if(last.part==span.part && last.panel==span.panel && last.interval==span.interval &&
               last.store_band==span.store_band && span.start_m-last.end_m<1.e-7){
                last.end_m=span.end_m;
                continue;
            }
        }
        spans[used++]=span;
    }
    spans.resize(used);
    // Clipping a duplicate may have moved its leading edge past a
    // different carrier. Restore path order before distributing work.
    const auto earlier=[](const auto& a,const auto& b){return a.start_m<b.start_m;};
    if(!std::is_sorted(spans.begin(),spans.end(),earlier))
        std::stable_sort(spans.begin(),spans.end(),earlier);
}

}

std::vector<SkinSpan> skin_spans(const std::vector<SkinCell>& skin,Vec start,Vec end){
    std::vector<SkinSpan> spans;
    trace_spans<false>(skin,start,end,{},spans);
    return spans;
}

namespace {
// A swept column displaces stock over its length. Spread this volume
// over the footprint corresponding to the grid's fitted plastic stroke.
// Unloaded travel and voids have zero resistance. No armour or ammunition
// performance curves enter the exercise.
struct Column {
    Vec point;
    double depth,area,pressure,stroke;
    double capacity()const{return depth*area*pressure;}
    double width()const{return std::sqrt(area/(std::numbers::pi*stroke));}
};
// Hot stock only resists the local contact at its current strength.
// The affected fraction is bounded by both the covered footprint and
// the superficial layer. Do not weaken a whole bulkhead or count fuel
// heat a second time. The temperature response is a common game fit.
double skin_strength(const Structure& body,int id,Vec point,double radius,double depth){
    const auto& part=body.part(id);
    const auto& hot=part.exhaust;
    if(hot.stored_j<=0. || hot.area<=0.)return 1.;
    const double distance2=(body.material_point(id,hot.center)-point).squared();
    const double area=hot.area+std::numbers::pi*radius*radius;
    const double overlap=(hot.area/area)*std::exp(-std::numbers::pi*distance2/area);
    const double layer=std::min(1.,.0016/std::max(.0016,depth));
    const double soft=saturate(hot.rise(section_material(body.spec(),id).density)/740.);
    return 1.-.78*std::max(0.,soft-part.fire)*overlap*layer;
}
Column column(const Structure& body,const SkinSpan& span,Vec origin,Vec dir,double radius){
    const int id=span.part;
    const auto& part=body.part(id);
    if(!part.active || part.detached || !(radius>0.))return {};
    double enter=span.start_m;
    if(id<Pylon0){
        // Existing skin openings remove only their own local support.
        // The backing material, when present, can still take work.
        for(const auto& cut:body.openings(id)){
            const auto delta=body.material_point(id,cut.center)-origin;
            const double along=delta.dot(dir);
            const double square=cut.radius*cut.radius-(delta-dir*along).squared();
            if(square<=0.)continue;
            const double half=std::sqrt(square);
            if(enter>=along-half-1.e-7 && enter<along+half)enter=along+half;
        }
    }
    if(enter>=span.end_m)return {};
    const auto law=body.compaction(id);
    double pressure=law.plateau_pa;
    const auto point=origin+dir*enter;
    if(span.store_band>=0){
        // The load and the pylon share an attachment, not a density.
        // The removable inventory is carried separately from dry stock.
        const auto h=part.payload_half;
        const double volume=8.*h.x*h.y*h.z;
        const auto material=section_material(body.spec(),id);
        pressure=volume>0.?law.dense_pa*saturate(part.payload/(material.density*volume)):0.;
    }else if(id<Pylon0 && (id<RootL || id>WingR)){
        const auto& grid=body.volume(id);
        if(grid.changed || grid.lost){
            const auto mid=point+dir*((span.end_m-enter)*.5);
            const auto local=mid+(mid-body.material_point(id,mid));
            const int cell=span.bearing_cell>=0?span.bearing_cell:MaterialGrid::at(part,local);
            pressure*=saturate(1.-grid.strain.at(cell));
        }
    }
    if(span.store_band<0 && part.exhaust.stored_j>0.)
        pressure*=skin_strength(body,id,point,radius,span.end_m-enter);
    return {point,span.end_m-enter,std::numbers::pi*radius*radius,pressure,law.stroke_fraction};
}

ContactSample apply_column(Structure& body,const SkinSpan& span,const Column& patch,
                           double work,Vec impulse,double width,bool facing=true){
    const auto& part=body.part(span.part);
    const double before=part.opened_m2;
    const double travelled=patch.depth*saturate(work/patch.capacity());
    body.crush(span.part,patch.point,impulse,width,work,span.interval,span.panel,span.bearing_cell,facing);
    return {span.part,patch.point,impulse,work,std::max(0.,part.opened_m2-before),travelled,span.store_band};
}

// A loft encloses several internal cells. Pull a chord back into the
// undeformed carrier, then intersect its actual 12 by 4 by 4 grid planes.
// The wing already has separate conformal rib/panel intervals.
struct Layer {
    SkinSpan span;
    Column patch;
    bool entry,exit;
};
void material_layers(std::vector<Layer>& layers,const Structure& body,SkinSpan span,Vec start,Vec dir,double radius){
    const int id=span.part;
    const auto patch=column(body,span,start,dir,radius);
    if(!(patch.depth>0.))return;
    if((id>=RootL && id<=WingR) || pylon(id)){
        if(patch.capacity()>0.)layers.push_back({span,patch,true,true});
        return;
    }
    const auto& part=body.part(id);
    auto rest=[&](Vec p){return p+(p-body.material_point(id,p))-part.center;};
    const auto a=rest(patch.point),b=rest(patch.point+dir*patch.depth);
    const double from[]{a.x,a.y,a.z},to[]{b.x,b.y,b.z};
    const double extent[]{part.half.x,part.half.y,part.half.z};
    const int longest=MaterialGrid::axis(part.half);
    std::array<double,MaterialGrid::length+2*MaterialGrid::across> cuts{0.,1.};
    int count=2;
    for(int axis=0;axis<3;++axis){
        const double delta=to[axis]-from[axis];
        if(std::abs(delta)<1.e-8)continue;
        const int divisions=axis==longest?MaterialGrid::length:MaterialGrid::across;
        for(int k=1;k<divisions;++k){
            const double at=(extent[axis]*(2.*k/divisions-1.)-from[axis])/delta;
            if(at>1.e-7 && at<1.-1.e-7)cuts[count++]=at;
        }
    }
    std::sort(cuts.begin(),cuts.begin()+count);
    const auto& cells=body.volume(id);
    const auto law=body.compaction(id);
    for(int i=1;i<count;++i){
        const double lo=cuts[i-1],hi=cuts[i];
        if(hi-lo<1.e-7)continue;
        const int index=MaterialGrid::at(part,part.center+a+(b-a)*(.5*(lo+hi)));
        double pressure=law.plateau_pa*saturate(1.-cells.strain[index]);
        if(lo==0. && part.exhaust.stored_j>0.)
            pressure*=skin_strength(body,id,patch.point,radius,patch.depth*(hi-lo));
        if(!(pressure>0.))continue;
        auto piece=span;
        piece.start_m=span.end_m-patch.depth*(1.-lo);
        piece.end_m=span.end_m-patch.depth*(1.-hi);
        piece.bearing_cell=index;
        Column slice{patch.point+dir*(lo*patch.depth),patch.depth*(hi-lo),patch.area,pressure,patch.stroke};
        layers.push_back({piece,slice,lo==0.,hi==1.});
    }
}
}

std::array<Vec,round_packets> round_axes(Vec axial){
    // One equal-area cell per sample in the moving frame. Symmetric
    // octants conserve momentum and do not favour a wing on a normal hit.
    const Vec n=axial.squared()>1.e-12?axial.normalized():Vec{0.,0.,1.};
    const Vec u=n.cross(std::abs(n.y)<.9?Vec{0.,1.,0.}:Vec{1.,0.,0.}).normalized();
    const Vec v=n.cross(u);
    constexpr int rings=4,columns=3;
    static_assert(round_packets==8*rings*columns);
    static const auto local=[](){
        std::array<Vec,round_packets/8> octant{};
        for(int i=0;i<rings;++i)for(int j=0;j<columns;++j){
            const auto z=(i+.5)/rings;
            const auto r=std::sqrt(1.-z*z);
            const auto t=.5*std::numbers::pi*(j+.5)/columns;
            octant[i*columns+j]={r*std::cos(t),r*std::sin(t),z};
        }
        return octant;
    }();
    std::array<Vec,round_packets> out;
    size_t at=0;
    for(const auto p:local){
        const Vec a=u*p.x,b=v*p.y,c=n*p.z;
        for(const auto q:{c+a+b,c-a-b,c+a-b,c-a+b}){
            out[at++]=q;
            out[at++]=-q;
        }
    }
    return out;
}

ShellStock::Debit ShellStock::debit(double kinetic,double capacity,double other_young)const{
    if(!(kinetic>0.) || !(capacity>0.))return {};
    if(!(young>0.) || !(other_young>0.))return {std::min(kinetic,capacity)};
    const double ratio=other_young/young;
    const double target=std::min(kinetic/(1.+ratio),capacity);
    if(available_j<=target*ratio)return {available_j/ratio,available_j,true};
    return {target,target*ratio};
}

Passage cross_sections(Structure& body,const std::vector<SkinCell>& skin,Vec start,Vec end,
                       double radius,double kinetic,double reduced_kg,ShellStock shell){
    Passage result;
    if(!(kinetic>0.) || !std::isfinite(kinetic))return result;
    result.remaining_j=kinetic;
    if(!(radius>0.) || !(reduced_kg>0.) || !std::isfinite(radius+reduced_kg))return result;
    const auto dir=(end-start).normalized();
    std::vector<Layer> layers;
    for(const auto& span:skin_spans(skin,start,end))
        material_layers(layers,body,span,start,dir,radius);
    std::stable_sort(layers.begin(),layers.end(),[](const auto& a,const auto& b){
        return a.span.start_m<b.span.start_m;
    });
    for(auto [span,patch,entry,exit]:layers){
        if(body.part(span.part).detached)continue;
        const auto debit=shell.debit(result.remaining_j,patch.capacity(),
            shell.young>0.?section_material(body.spec(),span.part).young:0.);
        const double work=debit.work;
        if(!(work>0.))continue;
        result.shell_j+=debit.shell;
        shell.available_j-=debit.shell;
        const double next=debit.total()>=result.remaining_j*(1.-1.e-14)?
            0.:result.remaining_j-debit.total();
        // The same relative momentum is shared across all traversed
        // sections. An exiting body retains its unused kinetic energy.
        const double loss=std::sqrt(2.*reduced_kg)*(std::sqrt(result.remaining_j)-std::sqrt(next));
        const bool back=exit && next>0. && !debit.fractured;
        const double travel=patch.depth*(work/patch.capacity());
        const double speed=std::sqrt(2.*result.remaining_j/reduced_kg);
        const double slower=std::sqrt(2.*next/reduced_kg);
        const double start_s=result.last_s+std::max(0.,span.start_m-result.last_m)/speed;
        const double end_s=start_s+2.*travel/(speed+slower);
        if(!entry)patch.point+=dir*(back?travel:.5*travel);
        // A very short first/last layer cannot mobilise the full lateral
        // footprint of a deep column. Limit spread by actual travel.
        const double width=std::min(patch.width(),radius+travel);
        if(entry && back && span.part<Pylon0 && !gear_part_id(span.part)){
            // A thin chord can cross both faces without crossing a grid
            // boundary. Divide the same pressure work and momentum at
            // mid-depth; never charge another full column at the exit.
            const double middle=result.remaining_j-.5*debit.total();
            const double first=std::sqrt(2.*reduced_kg)*(std::sqrt(result.remaining_j)-std::sqrt(middle));
            auto front=apply_column(body,span,patch,.5*work,dir*first,width);
            front.arrival_s=start_s;
            body.warm_edge(front);
            result.samples.push_back(front);
            patch.point+=dir*travel;
            auto far=apply_column(body,span,patch,.5*work,dir*(loss-first),width);
            far.arrival_s=end_s;
            body.warm_edge(far);
            result.samples.push_back(far);
        }else{
            auto hit=apply_column(body,span,patch,work,dir*loss,width,entry || back);
            hit.arrival_s=entry?start_s:back?end_s:.5*(start_s+end_s);
            if(entry || back)body.warm_edge(hit);
            result.samples.push_back(hit);
        }
        result.last_s=end_s;
        result.last_m=std::max(result.last_m,span.start_m+travel);
        if(debit.fractured){
            result.fractured=true;
            result.carried_j=next;
            result.remaining_j=0.;
            break;
        }
        result.remaining_j=next;
        if(next<=0.)break;
    }
    return result;
}

// A display-scale parcel sweeps up stationary air in the frame of the
// burst. Mixing conserves its radial momentum. Energy surrendered to the
// surrounding air is not available again at a later surface. Distances
// inside solid material cannot entrain a second volume of air.
void WorkPacket::gap(double end){
    const double length=end-distance;
    if(!(length>0.) || !(kg>0.) || !(remaining>0.))return;
    const double add=length*air_per_m;
    const double momentum=std::sqrt(2.*remaining*kg);
    age+=length*(kg+.5*add)/momentum;
    const double spent=remaining*(add/(kg+add));
    kg+=add;air_kg+=add;
    air_j+=spent;remaining-=spent;
    distance=end;
}
double WorkPacket::lose(double work,double depth){
    const double after=std::max(0.,remaining-work);
    double impulse=std::numeric_limits<double>::infinity();
    if(kg>0.){
        const double sum=std::sqrt(2.*remaining*kg)+std::sqrt(2.*after*kg);
        impulse=2.*work*kg/sum;
        age+=2.*depth*kg/sum;
        distance+=depth;
    }
    remaining=after;
    return impulse;
}

namespace {
// A finite set of connected arc samples and a spherical pressure sample.
// Each fraction of the simulated effect can do work at most once. Sectors
// escaping through open air and pre-existing holes do not redistribute it.
BurstWork transfer(Structure& structure,const std::vector<SkinCell>& skin,Vec origin,
                   Vec axis,double reach,double energy,double ring,int exclude,Vec nearest={},
                   Spread distribution=Spread::uniform,BurstMedium medium={}){
    BurstWork out;
    if(!(energy>0.) || !(reach>0.) || !origin.finite() || !axis.finite())return out;
    const auto forward=axis.squared()>1.e-12?axis.normalized():Vec{0,0,1};
    const auto x=forward.cross(std::abs(forward.y)<.9?Vec{0,1,0}:Vec{1,0,0}).normalized();
    const auto y=forward.cross(x);
    constexpr unsigned segments=32;
    constexpr int samples=384;
    if(ring>0.){out.first_axis=x;out.arc.fill(reach);}
    const SpanIndex groups{skin,origin};
    std::vector<FacedSpan> spans;
    EntryFaces faces;
    auto trace=[&](Vec dir,double allocation,double width,int sector){
        if(allocation<=0.)return;
        const double share=allocation/energy;
        const double kg=share*medium.kg;
        // The share is set before superposing the velocity of the
        // parent. Faster samples carry more energy, never more mass.
        if(kg>0. && medium.drift.squared()>0.){
            const auto velocity=medium.drift+dir*std::sqrt(2.*allocation/kg);
            allocation=.5*kg*velocity.squared();
            if(!(allocation>0.)){out.mass+=kg;return;}
            dir=velocity.normalized();
        }
        // Project the contribution onto the axial plane. These bins
        // are passive diagnostics and never select a direction of travel.
        const double theta=std::atan2(dir.dot(x),dir.dot(forward));
        const int bin=(int(std::lround(theta*segments/(2.*std::numbers::pi)))+int(segments))%int(segments);
        out.incident_j[bin]+=allocation;
        bool touched=false;
        WorkPacket parcel{allocation,kg,share*medium.area_m2*medium.density};
        out.mass+=parcel.kg;
        out.emitted_momentum+=dir*std::sqrt(2.*allocation*parcel.kg);
        trace_spans<true>(skin,origin,origin+dir*reach,&groups,spans,
                          sector<0 && !medium.discrete?&faces:nullptr);
        for(const auto& span:spans){
            if(span.part==exclude)continue;
            const auto& part=structure.part(span.part);
            const double footprint=sector<0 && !medium.discrete?
                std::max(width,2.*span.start_m/std::sqrt(double(samples))):width;
            auto patch=column(structure,span,origin,dir,footprint);
            if(!medium.discrete)patch.pressure*=patch.stroke;
            const double capacity=patch.capacity();
            if(!(capacity>0.))continue;
            parcel.gap((patch.point-origin).dot(dir));
            // Only the normal velocity compresses a face under pressure.
            // A grazing sector retains its tangential kinetic energy.
            // An internal origin has no intervening free surface.
            if(span.start_m>1.e-7 && span.normal_share<1.){
                // The sliding share leaves along this face. It cannot
                // encounter an internal bulkhead on the original ray.
                const double bypass=parcel.remaining*(1.-span.normal_share);
                out.escaped+=bypass;out.escaped_j[bin]+=bypass;
                parcel.remaining-=bypass;
            }
            const double work=std::min(parcel.remaining,capacity);
            if(!(work>0.))break;
            const double when=parcel.age;
            const double mass=part.mass*std::min(1.,patch.area/std::max(.01,part.half.squared()));
            // Keep the structure's existing translation allowance and
            // additionally cap it by the impulse lost by this parcel.
            const double travel=patch.depth*(work/capacity);
            const auto debit=parcel.lose(work,travel);
            const auto impulse=dir*std::min(debit,std::sqrt(2.*work*.08*mass));
            // A round can open within the volume. Its origin is then
            // internal stock, never a new face at the release point.
            const bool internal=medium.discrete && span.start_m<=1.e-7;
            const bool through=internal && parcel.remaining>0.;
            if(internal)patch.point+=dir*(through?travel:.5*travel);
            auto hit=apply_column(structure,span,patch,work,impulse,footprint,!internal || through);
            hit.arrival_s=!internal?when:through?parcel.age:.5*(parcel.age+when);
            hit.sector=bin;hit.outward=through;
            // Heat arriving with a packet is proportional to the
            // fraction actually intercepted here. No pooling at a miss.
            hit.heat_j=medium.thermal_j*share*(work/allocation);
            out.samples.push_back(hit);
            out.transfer.include(hit.arrival_s);
            if(sector>=0 && !touched){
                out.contacts|=1u<<sector;
                out.arc[sector]=(hit.point-origin).length();
                out.arc_s[sector]=when;
            }
            touched=true;
            out.work+=work;
            out.absorbed_j[bin]+=work;
            out.impulse+=impulse;out.moment+=hit.point.cross(impulse);
            if(parcel.remaining<=0.)break;
        }
        parcel.gap(reach);
        if(sector>=0 && !touched)out.arc_s[sector]=parcel.age;
        out.air_work+=parcel.air_j;out.air_j[bin]+=parcel.air_j;
        out.escaped+=parcel.remaining;out.escaped_j[bin]+=parcel.remaining;
        out.entrained+=parcel.air_kg;
        out.last_s=std::max(out.last_s,parcel.age);
    };
    if(medium.discrete){
        // A particle carries its own contact area. It cannot widen into
        // a pressure sector or acquire an entire bore per direction.
        const double width=std::sqrt(medium.area_m2/(std::numbers::pi*round_packets));
        for(Vec ray:round_axes(forward))trace(ray,energy/round_packets,width,-1);
        return out;
    }
    for(unsigned j=0;j<segments;++j){
        const double angle=2.*std::numbers::pi*j/segments;
        trace(x*std::cos(angle)+y*std::sin(angle),energy*ring/segments,.116,int(j));
    }
    // Rotate the equal-area sphere so the first patch covers the known
    // closest point. A narrow nose can fall between fixed global rays.
    const Vec pole=nearest.squared()>1.e-10?nearest.normalized():forward;
    const Vec tangent=pole.cross(std::abs(pole.y)<.9?Vec{0,1,0}:Vec{1,0,0}).normalized();
    const Vec bitangent=pole.cross(tangent);
    // Normalise before any intersection is known. A ray that crosses
    // empty space takes its allocation with it. Coarse demonstration
    // shapes only, without measured fragment or material distributions.
    std::array<Vec,samples> rays;
    std::array<double,samples> weights;
    double sum=0.;
    // Exact opposing pairs in the moving frame. The first ray samples
    // the closest material and the opposite member balances its momentum.
    static_assert(samples%2==0);
    for(int j=0;j<samples/2;++j){
        const double u=1.-2.*j/samples;
        const double angle=std::numbers::pi*(3.-std::sqrt(5.))*j;
        const Vec radial=tangent*std::cos(angle)+bitangent*std::sin(angle);
        const Vec ray=pole*u+radial*std::sqrt(1.-u*u);
        const double d=ray.dot(forward);
        const double transverse=saturate(1.-d*d);
        double weight=1.;
        if(distribution==Spread::annular)weight=.5+transverse;
        if(distribution==Spread::focused)weight=.25+transverse*transverse;
        rays[2*j]=ray;rays[2*j+1]=-ray;
        weights[2*j]=weights[2*j+1]=weight;
        sum+=2.*weight;
    }
    for(int j=0;j<samples;++j)
        trace(rays[j],energy*(1.-ring)*weights[j]/sum,.156,-1);
    return out;
}
}
BurstWork Structure::rod_slice(Vec origin,Vec axis,double radius,double energy_j,int skip_part){
    return transfer(*this,collision_skin(*this,{},0.),origin,axis,radius,energy_j,1.,skip_part);
}
BurstWork Structure::burst(Vec origin,Vec axis,double radius,double energy_j,double ring_fraction,Vec nearest,Spread distribution){
    return burst(collision_skin(*this,{},0.),origin,axis,radius,energy_j,ring_fraction,nearest,distribution);
}
BurstWork Structure::burst(const std::vector<SkinCell>& skin,Vec origin,Vec axis,double radius,
                           double energy_j,double ring_fraction,Vec nearest,Spread distribution,BurstMedium medium){
    auto result=transfer(*this,skin,origin,axis,radius,energy_j,saturate(ring_fraction),-1,nearest,distribution,medium);
    for(auto& sample:result.samples){
        warm_edge(sample);
        if(sample.heat_j>0.){
            sample.heat_j=heat_edge(sample,sample.heat_j);
            result.heat_j+=sample.heat_j;
        }
    }
    return result;
}

// Local heat is an accounting of already dissipated work. A pulse can
// heat the edge opened by first contact, even if it did not enlarge it.
// Cold structural slices and a path through a void supply no heat.
void Structure::warm_edge(const ContactSample& sample){
    heat_edge(sample,.055*sample.work);
}

double Structure::heat_edge(const ContactSample& sample,double joules){
    if(!(sample.work>0.) || !(joules>0.) || sample.part<0 || sample.part>=Pylon0)return 0.;
    const auto& part=parts_[sample.part];
    const auto h=part.half;
    const auto material=section_material(spec_,sample.part);
    const double sheet=std::min((part.mass+removed_[sample.part])*.12/
        std::max(.01,8.*(h.x*h.y+h.y*h.z+h.z*h.x)),material.density*.0024);
    auto& cuts=openings_[sample.part];
    double gap=std::numeric_limits<double>::max();
    Opening* edge=nullptr;
    for(auto& cut:cuts){
        const double d=(material_point(sample.part,cut.center)-sample.point).length();
        if(d<gap){edge=&cut;gap=d;}
    }
    if(!edge || gap>edge->radius+.04)return 0.;
    const double rim_kg=std::max(.001,2.*std::numbers::pi*edge->radius*.009*sheet);
    const double capacity=material.density>5000.?480.:890.;
    const double scale=rim_kg*capacity*480.;
    const double accepted=std::min(joules,(1.-edge->rim_heat)*scale);
    edge->rim_heat=saturate(edge->rim_heat+accepted/scale);
    return accepted;
}
} // namespace aircombat
