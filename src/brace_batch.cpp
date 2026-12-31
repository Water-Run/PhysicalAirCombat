// SPDX-License-Identifier: GPL-3.0-or-later
#include <aircombat/structure.hpp>
#include <algorithm>
#include <cstdlib>

// All internal braces are built from the same frame pattern. Four disjoint
// parts can project corresponding links in parallel, while the connections
// between a part and its parent retain their original Gauss-Seidel order.
// No approximate reciprocals or changes to the integration interval.
#if defined(__x86_64__) && defined(__GNUC__) && !defined(__clang__)
#include <immintrin.h>
namespace aircombat {
namespace {
bool use_vectors(){
    const auto* scalar=std::getenv("PAC_SCALAR_BRACES");
    return (!scalar || scalar[0]!='1') && __builtin_cpu_supports("avx2");
}
}
#pragma GCC push_options
#pragma GCC target("avx2,no-fma")
namespace {
using Four=__m256d;
struct alignas(32) Triple {
    Four x,y,z;
    Triple operator+(const Triple& b)const{return {x+b.x,y+b.y,z+b.z};}
    Triple operator-(const Triple& b)const{return {x-b.x,y-b.y,z-b.z};}
    Triple operator*(Four b)const{return {x*b,y*b,z*b};}
    Triple operator/(Four b)const{return {x/b,y/b,z/b};}
    Four dot(const Triple& b)const{return x*b.x+y*b.y+z*b.z;}
    void insert(unsigned k,Vec v){x[k]=v.x;y[k]=v.y;z[k]=v.z;}
    Vec get(unsigned k)const{return {x[k],y[k],z[k]};}
};
struct alignas(32) Block {
    int a,b;
    Four active,rest,alpha,beta,axial,bound,yielding,held;
    Triple tangent,set,shear,grip;
};
struct alignas(32) Point {
    Four inverse;
    Triple pos;
};
// Explicit alignment is also required while allocating the scratch
// buffer from a non-AVX translation unit on Win64.
static_assert(alignof(Block)>=32 && alignof(Point)>=32);
inline Four mask(Four value,Four valid){return _mm256_and_pd(value,valid);}
inline void apply(Block& link,Point* points,Four h2){
    auto& a=points[link.a];
    auto& b=points[link.b];
    const Triple d=a.pos-b.pos;
    const Four length=_mm256_sqrt_pd(d.dot(d));
    const Four valid=mask(link.active,_mm256_cmp_pd(length,_mm256_set1_pd(1.e-9),_CMP_GE_OQ));
    const Four w=a.inverse+b.inverse;
    Four dl=mask((link.rest-length-link.alpha*link.axial)/(w+link.alpha),valid);
    const Triple rel=d-link.set;
    const Triple transverse=rel-link.tangent*link.tangent.dot(rel);
    const Triple delta=(Triple{}-(transverse+link.shear*link.beta))/(w+link.beta);
    Triple shear{mask(delta.x,valid),mask(delta.y,valid),mask(delta.z,valid)};
    // Same radial return as Structure::Link::bound. Internal braces carry
    // no seat reaction.
    const Four total=link.axial+dl+link.held;
    const Triple side=link.shear+shear+link.grip;
    const Four limit=link.bound*_mm256_blendv_pd(_mm256_set1_pd(1.),_mm256_set1_pd(.81),
        _mm256_cmp_pd(total,_mm256_setzero_pd(),_CMP_GT_OQ))*h2;
    const Four size=_mm256_sqrt_pd(total*total+_mm256_set1_pd(1.4)*side.dot(side));
    const Four over=mask(_mm256_cmp_pd(size,limit,_CMP_GT_OQ),valid);
    const Four keep=limit/_mm256_max_pd(size,_mm256_set1_pd(1.e-300));
    link.yielding=over;
    dl=_mm256_blendv_pd(dl,total*keep-link.held-link.axial,over);
    shear.x=_mm256_blendv_pd(shear.x,side.x*keep-link.grip.x-link.shear.x,over);
    shear.y=_mm256_blendv_pd(shear.y,side.y*keep-link.grip.y-link.shear.y,over);
    shear.z=_mm256_blendv_pd(shear.z,side.z*keep-link.grip.z-link.shear.z,over);
    link.axial+=dl;
    link.shear=link.shear+shear;
    const Triple step=d*(dl/_mm256_max_pd(length,_mm256_set1_pd(1.e-9)))+shear;
    a.pos=a.pos+step*a.inverse;
    b.pos=b.pos-step*b.inverse;
}
}

// Keep the entry decision free of AVX instructions on older processors.
#pragma GCC pop_options
bool Structure::project_batches(double inv_h2,int iterations,bool awake){
    static const bool enabled=use_vectors();
    return enabled && project_four(inv_h2,iterations,awake);
}

#pragma GCC push_options
#pragma GCC target("avx2,no-fma")
bool Structure::project_four(double inv_h2,int iterations,bool awake){
    std::array<LinkRange,part_count> runs;
    unsigned count=0;
    for(const auto& r:ranges_){
        if(parts_[r.part].detached)continue;
        if(count && r.joint-r.first!=runs[0].joint-runs[0].first)return false;
        runs[count++]=r;
    }
    if(count<4)return false;
    const double h2=1./inv_h2;
    const Four square=_mm256_set1_pd(h2);
    const auto length=runs[0].joint-runs[0].first;
    const auto groups=(count+3)/4;
    static thread_local std::vector<Block> buffer;
    if(buffer.size()<groups*length)buffer.resize(groups*length);
    for(unsigned i=0;i<groups;++i){
        for(unsigned j=0;j<length;++j){
            auto& block=buffer[i*length+j];
            Four keep{};
            for(unsigned lane=0;lane<4;++lane){
                const auto& run=runs[std::min(count-1,4*i+lane)];
                const auto& link=links_[run.first+j];
                const int first=begin_[run.part];
                if(lane==0){block.a=link.a-first;block.b=link.b-first;}
                const auto& a=nodes_[link.a];const auto& b=nodes_[link.b];
                keep[lane]=double(!link.broken && a.connected && b.connected && a.inv_mass+b.inv_mass>0.);
                const double soft=link.softening();
                block.alpha[lane]=link.compliance*inv_h2*soft;
                block.beta[lane]=link.transverse*inv_h2*soft;
                block.rest[lane]=link.rest-link.lag;
                block.bound[lane]=link.capacity(parts_[run.part].fire);
                // Same expressions as in Link::bound for a zero seat, so
                // that both paths round alike.
                block.held[lane]=(0.+link.held)*h2;
                block.grip.insert(lane,(Vec{}+link.grip)*h2);
                block.tangent.insert(lane,link.tangent);
                block.set.insert(lane,link.set+link.drift);
            }
            block.shear=Triple{};
            block.axial=_mm256_setzero_pd();
            block.yielding=_mm256_setzero_pd();
            block.active=_mm256_cmp_pd(keep,_mm256_setzero_pd(),_CMP_GT_OQ);
        }
    }
    for(int pass=0;pass<iterations;++pass){
        const bool reverse=pass%2!=0;
        // Parents always precede children in module(). No interior from
        // a later module can have been touched by an earlier seam.
        const auto joints=[&]{
            for(unsigned n=0;n<count;++n){
                const auto& r=runs[reverse?count-n-1:n];
                for(unsigned j=0;j<r.end-r.joint;++j){
                    auto& c=links_[reverse?r.end-1-j:r.joint+j];
                    if(c.broken)continue;
                    auto& a=nodes_[c.a];auto& b=nodes_[c.b];
                    if(!a.connected || !b.connected)continue;
                    const double w=a.inv_mass+b.inv_mass;
                    if(w<=0.)continue;
                    const Vec d=a.pos-b.pos;
                    const double length=d.length();
                    if(length<1.e-9)continue;
                    const double softening=c.softening();
                    const double alpha=c.compliance*inv_h2*softening;
                    double dl=((c.rest-c.lag)-length-alpha*c.accumulated)/(w+alpha);
                    const double shear_alpha=c.transverse*inv_h2*softening;
                    const Vec relative=d-(c.set+c.drift);
                    const Vec transverse=relative-c.tangent*c.tangent.dot(relative);
                    Vec shear=-(transverse+c.shear*shear_alpha)/(w+shear_alpha);
                    c.bound(dl,shear,h2,parts_[c.part].fire);
                    c.accumulated+=dl;
                    c.shear+=shear;
                    const Vec correction=d*(dl/length)+shear;
                    a.pos+=correction*a.inv_mass;
                    b.pos-=correction*b.inv_mass;
                }
            }
        };
        if(reverse)joints();
        for(unsigned i=0;i<groups;++i){
            Point points[cell_nodes];
            for(unsigned lane=0;lane<4;++lane){
                const auto base=begin_[runs[std::min(count-1,4*i+lane)].part];
                for(int j=0;j<cell_nodes;++j){
                    points[j].pos.insert(lane,nodes_[base+j].pos);
                    points[j].inverse[lane]=nodes_[base+j].inv_mass;
                }
            }
            auto* block=buffer.data()+i*length;
            if(reverse){for(unsigned j=length;j>0;--j)apply(block[j-1],points,square);}
            else for(unsigned j=0;j<length;++j)apply(block[j],points,square);
            for(unsigned lane=0;lane<4 && 4*i+lane<count;++lane){
                const auto& run=runs[4*i+lane];
                const auto base=begin_[run.part];
                for(int j=0;j<cell_nodes;++j)nodes_[base+j].pos=points[j].pos.get(lane);
                if(pass+1==iterations)for(unsigned j=0;j<length;++j){
                    auto& link=links_[run.first+j];
                    link.accumulated=block[j].axial[lane];
                    link.shear=block[j].shear.get(lane);
                    link.yielding=(_mm256_movemask_pd(block[j].yielding)>>lane)&1;
                }
            }
        }
        if(!reverse)joints();
        if(pass+1==iterations || (awake && pass%3==1))volume_projection(inv_h2,pass+1==iterations);
    }
    return true;
}
#pragma GCC pop_options
}
#else
namespace aircombat {
bool Structure::project_batches(double,int,bool){return false;}
}
#endif
