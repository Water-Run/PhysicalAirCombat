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
    int yielding; // one bit per lane
    Four active,rest,alpha,beta,axial,bound,held;
    Four give,slide; // reciprocals of mass plus compliance, along and across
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
__attribute__((always_inline)) inline void apply(Block& link,Point* points,Four h2){
    auto& a=points[link.a];
    auto& b=points[link.b];
    const Triple d=a.pos-b.pos;
    const Four length=_mm256_sqrt_pd(d.dot(d));
    const Four valid=mask(link.active,_mm256_cmp_pd(length,_mm256_set1_pd(1.e-9),_CMP_GE_OQ));
    Four dl=mask((link.rest-length-link.alpha*link.axial)*link.give,valid);
    const Triple rel=d-link.set;
    const Triple transverse=rel-link.tangent*link.tangent.dot(rel);
    const Triple delta=(Triple{}-(transverse+link.shear*link.beta))*link.slide;
    Triple shear{mask(delta.x,valid),mask(delta.y,valid),mask(delta.z,valid)};
    // Same radial return as Structure::Link::bound. Internal braces carry
    // no seat reaction.
    const Four total=link.axial+dl+link.held;
    const Triple side=link.shear+shear+link.grip;
    const Four limit=link.bound*_mm256_blendv_pd(_mm256_set1_pd(1.),_mm256_set1_pd(.81),
        _mm256_cmp_pd(total,_mm256_setzero_pd(),_CMP_GT_OQ))*h2;
    const Four load=total*total+_mm256_set1_pd(1.4)*side.dot(side);
    const Four over=mask(_mm256_cmp_pd(load,limit*limit,_CMP_GT_OQ),valid);
    link.yielding=_mm256_movemask_pd(over);
    if(__builtin_expect(link.yielding!=0,0)){
        const Four keep=limit/_mm256_sqrt_pd(_mm256_max_pd(load,_mm256_set1_pd(1.e-300)));
        dl=_mm256_blendv_pd(dl,total*keep-link.held-link.axial,over);
        shear.x=_mm256_blendv_pd(shear.x,side.x*keep-link.grip.x-link.shear.x,over);
        shear.y=_mm256_blendv_pd(shear.y,side.y*keep-link.grip.y-link.shear.y,over);
        shear.z=_mm256_blendv_pd(shear.z,side.z*keep-link.grip.z-link.shear.z,over);
    }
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
    const __m256i three=_mm256_set_epi64x(0,-1,-1,-1);
    const auto length=runs[0].joint-runs[0].first;
    const auto groups=(count+3)/4;
#if defined(__MINGW32__)
    // MinGW can destroy a worker's over-aligned vectors during TLS
    // teardown after their backing storage has gone away. Use trivial
    // storage with no TLS destructor. Structure::module joins 6 edges
    // per ring, 16 to the previous ring and 16 longer braces from ring 2.
    constexpr unsigned max_groups=(part_count+3)/4;
    constexpr unsigned per_part=6*rings+16*(rings-1)+16*(rings-2);
    alignas(32) static thread_local std::array<Block,max_groups*per_part> buffer;
    alignas(32) static thread_local std::array<Point,max_groups*cell_nodes> cells;
    if(groups*length>buffer.size() || groups*cell_nodes>cells.size())return false;
#else
    static thread_local std::vector<Block> buffer;
    static thread_local std::vector<Point> cells;
    if(buffer.size()<groups*length)buffer.resize(groups*length);
    if(cells.size()<groups*cell_nodes)cells.resize(groups*cell_nodes);
#endif
    for(unsigned i=0;i<groups;++i){
        for(unsigned j=0;j<length;++j){
            auto& block=buffer[j*groups+i];
            Four keep{},w{};
            for(unsigned lane=0;lane<4;++lane){
                const auto& run=runs[std::min(count-1,4*i+lane)];
                const auto& link=links_[run.first+j];
                const int first=begin_[run.part];
                if(lane==0){block.a=link.a-first;block.b=link.b-first;}
                const auto& a=nodes_[link.a];const auto& b=nodes_[link.b];
                w[lane]=a.inv_mass+b.inv_mass;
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
            const Four one=_mm256_set1_pd(1.);
            block.give=one/(w+block.alpha);
            block.slide=one/(w+block.beta);
            block.shear=Triple{};
            block.axial=_mm256_setzero_pd();
            block.yielding=0;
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
                    const double shear_alpha=c.transverse*inv_h2*softening;
                    const double give=1./(w+alpha),slide=1./(w+shear_alpha);
                    double dl=((c.rest-c.lag)-length-alpha*c.accumulated)*give;
                    const Vec relative=d-(c.set+c.drift);
                    const Vec transverse=relative-c.tangent*c.tangent.dot(relative);
                    Vec shear=-(transverse+c.shear*shear_alpha)*slide;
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
        const auto gather=[&](unsigned i,Point* points){
            std::array<const Node*,4> from;
            for(unsigned lane=0;lane<4;++lane)from[lane]=&nodes_[begin_[runs[std::min(count-1,4*i+lane)].part]];
            for(int j=0;j<cell_nodes;++j){
                const Four a=_mm256_maskload_pd(&from[0][j].pos.x,three),b=_mm256_maskload_pd(&from[1][j].pos.x,three),
                    c=_mm256_maskload_pd(&from[2][j].pos.x,three),d=_mm256_maskload_pd(&from[3][j].pos.x,three);
                const Four ab=_mm256_unpacklo_pd(a,b),cd=_mm256_unpacklo_pd(c,d);
                auto& p=points[j];
                p.pos.x=_mm256_permute2f128_pd(ab,cd,0x20);
                p.pos.z=_mm256_permute2f128_pd(ab,cd,0x31);
                p.pos.y=_mm256_permute2f128_pd(_mm256_unpackhi_pd(a,b),_mm256_unpackhi_pd(c,d),0x20);
                p.inverse=_mm256_set_pd(from[3][j].inv_mass,from[2][j].inv_mass,from[1][j].inv_mass,from[0][j].inv_mass);
            }
        };
        const auto scatter=[&](unsigned i,const Point* points){
            for(unsigned lane=0;lane<4 && 4*i+lane<count;++lane){
                const auto& run=runs[4*i+lane];
                const auto base=begin_[run.part];
                for(int j=0;j<cell_nodes;++j)nodes_[base+j].pos=points[j].pos.get(lane);
                if(pass+1==iterations)for(unsigned j=0;j<length;++j){
                    auto& link=links_[run.first+j];
                    const auto& block=buffer[j*groups+i];
                    link.accumulated=block.axial[lane];
                    link.shear=block.shear.get(lane);
                    link.yielding=(block.yielding>>lane)&1;
                }
            }
        };
        // Links within one part wait for each other. Going through all
        // groups before the next link gives the processor independent work
        // for that time. The blocks lie in memory in the same order.
        for(unsigned i=0;i<groups;++i)gather(i,cells.data()+i*cell_nodes);
        auto* const blocks=buffer.data();
        auto* const points=cells.data();
        for(unsigned k=0;k<length;++k){
            auto* row=blocks+(reverse?length-1-k:k)*groups;
            for(unsigned i=0;i<groups;++i)apply(row[i],points+i*cell_nodes,square);
        }
        for(unsigned i=0;i<groups;++i)scatter(i,cells.data()+i*cell_nodes);
        if(!reverse)joints();
        if(pass+1==iterations || (awake && pass%3==1))volume_projection(inv_h2,pass+1==iterations);
    }
    return true;
}
#pragma GCC pop_options
}
#elif defined(__aarch64__) && defined(__clang__)
// The same projection on Arm. Written with the vector extension and with the
// expressions of the scalar loop in Structure::solve, so that fused products
// round alike and both paths return identical bits. Eight parts at a time
// keep the pipes busy, since links within one part depend on each other.
namespace aircombat {
namespace {
constexpr unsigned lanes=8;
using Wide=double __attribute__((ext_vector_type(lanes)));
using Mask=long long __attribute__((ext_vector_type(lanes)));
inline Wide root(Wide v){return __builtin_elementwise_sqrt(v);}
struct Triple {
    Wide x,y,z;
    Triple operator+(const Triple& v)const{return {x+v.x,y+v.y,z+v.z};}
    Triple operator-(const Triple& v)const{return {x-v.x,y-v.y,z-v.z};}
    Triple operator-()const{return {-x,-y,-z};}
    Triple operator*(Wide a)const{return {x*a,y*a,z*a};}
    Triple operator/(Wide a)const{return {x/a,y/a,z/a};}
    Wide dot(const Triple& v)const{return x*v.x+y*v.y+z*v.z;}
    void insert(unsigned k,Vec v){x[k]=v.x;y[k]=v.y;z[k]=v.z;}
    Vec get(unsigned k)const{return {x[k],y[k],z[k]};}
};
inline Triple choose(Mask m,const Triple& a,const Triple& b){return {m?a.x:b.x,m?a.y:b.y,m?a.z:b.z};}
struct Block {
    int a,b;
    Mask active,yielding;
    Wide rest,alpha,beta,axial,bound,held;
    Wide give,slide; // reciprocals of mass plus compliance, along and across
    Triple tangent,set,shear,grip;
};
struct Point {Wide inverse;Triple pos;};
bool use_vectors(){
    const auto* scalar=std::getenv("PAC_SCALAR_BRACES");
    return !scalar || scalar[0]!='1';
}
inline void apply(Block& c,Point* points,Wide h2){
    auto& a=points[c.a];
    auto& b=points[c.b];
    const Wide none=0.;
    const Triple d=a.pos-b.pos;
    const Wide length=root(d.dot(d));
    const Mask valid=c.active & (length>=1.e-9);
    const Wide safe=valid?length:Wide(1.);
    Wide dl=(c.rest-length-c.alpha*c.axial)*c.give;
    const Triple relative=d-c.set;
    const Triple transverse=relative-c.tangent*c.tangent.dot(relative);
    Triple shear=-(transverse+c.shear*c.beta)*c.slide;
    const Wide axial=c.axial+dl+c.held;
    const Triple side=c.shear+shear+c.grip;
    const Wide limit=c.bound*((axial>none)?Wide(.81):Wide(1.))*h2;
    const Wide load=axial*axial+1.4*side.dot(side);
    const Mask over=valid & (load>limit*limit);
    if(__builtin_expect(__builtin_reduce_or(over)!=0,0)){
        const Wide keep=limit/root(over?load:Wide(1.));
        dl=over?axial*keep-c.held-c.axial:dl;
        shear=choose(over,side*keep-c.grip-c.shear,shear);
    }
    c.yielding=over;
    const Triple step=d*(dl/safe)+shear;
    c.axial=valid?c.axial+dl:c.axial;
    c.shear=choose(valid,c.shear+shear,c.shear);
    a.pos=choose(valid,a.pos+step*a.inverse,a.pos);
    b.pos=choose(valid,b.pos-step*b.inverse,b.pos);
}
}

bool Structure::project_batches(double inv_h2,int iterations,bool awake){
    static const bool enabled=use_vectors();
    return enabled && project_four(inv_h2,iterations,awake);
}

bool Structure::project_four(double inv_h2,int iterations,bool awake){
    std::array<LinkRange,part_count> runs;
    unsigned count=0;
    for(const auto& r:ranges_){
        if(parts_[r.part].detached)continue;
        if(count && r.joint-r.first!=runs[0].joint-runs[0].first)return false;
        runs[count++]=r;
    }
    if(count<2)return false;
    const double h2=1./inv_h2;
    const unsigned length=runs[0].joint-runs[0].first,groups=(count+lanes-1)/lanes;
    static thread_local std::vector<Block> buffer;
    static thread_local std::vector<Point> cells;
    if(buffer.size()<groups*length)buffer.resize(groups*length);
    if(cells.size()<groups*cell_nodes)cells.resize(groups*cell_nodes);
    for(unsigned i=0;i<groups;++i)for(unsigned j=0;j<length;++j){
        auto& block=buffer[i*length+j];
        Wide w=0.;
        for(unsigned lane=0;lane<lanes;++lane){
            const auto& run=runs[std::min(count-1,lanes*i+lane)];
            const auto& c=links_[run.first+j];
            const int first=begin_[run.part];
            if(lane==0){block.a=c.a-first;block.b=c.b-first;}
            const auto& a=nodes_[c.a];const auto& b=nodes_[c.b];
            block.active[lane]=!c.broken && a.connected && b.connected && a.inv_mass+b.inv_mass>0.?-1:0;
            const double softening=c.softening();
            block.alpha[lane]=c.compliance*inv_h2*softening;
            block.beta[lane]=c.transverse*inv_h2*softening;
            w[lane]=a.inv_mass+b.inv_mass;
            block.rest[lane]=c.rest-c.lag;
            block.bound[lane]=c.capacity(parts_[run.part].fire);
            // The expressions of Link::bound for a zero seat.
            const double along=c.seat.dot(c.tangent);
            block.held[lane]=(along+c.held)*h2;
            block.grip.insert(lane,(c.seat-c.tangent*along+c.grip)*h2);
            block.tangent.insert(lane,c.tangent);
            block.set.insert(lane,c.set+c.drift);
        }
        block.give=1./(w+block.alpha);
        block.slide=1./(w+block.beta);
        block.shear=Triple{};
        block.axial=0.;
        block.yielding=0;
    }
    for(int pass=0;pass<iterations;++pass){
        const bool reverse=pass%2!=0;
        const auto joints=[&]{
            for(unsigned n=0;n<count;++n){
                const auto& r=runs[reverse?count-n-1:n];
                for(unsigned j=0;j<r.end-r.joint;++j)project_tie(links_[reverse?r.end-1-j:r.joint+j],inv_h2,h2);
            }
        };
        if(reverse)joints();
        for(unsigned i=0;i<groups;++i){
            Point* points=cells.data()+i*cell_nodes;
            for(unsigned lane=0;lane<lanes;++lane){
                const auto base=begin_[runs[std::min(count-1,lanes*i+lane)].part];
                for(int j=0;j<cell_nodes;++j){
                    points[j].pos.insert(lane,nodes_[base+j].pos);
                    points[j].inverse[lane]=nodes_[base+j].inv_mass;
                }
            }
            auto* block=buffer.data()+i*length;
            if(reverse){for(unsigned j=length;j>0;--j)apply(block[j-1],points,h2);}
            else for(unsigned j=0;j<length;++j)apply(block[j],points,h2);
            for(unsigned lane=0;lane<lanes && lanes*i+lane<count;++lane){
                const auto base=begin_[runs[lanes*i+lane].part];
                for(int j=0;j<cell_nodes;++j)nodes_[base+j].pos=points[j].pos.get(lane);
            }
        }
        if(!reverse)joints();
        if(pass+1==iterations)for(unsigned n=0;n<count;++n)for(unsigned j=0;j<length;++j){
            const auto& block=buffer[n/lanes*length+j];
            auto& c=links_[runs[n].first+j];
            c.accumulated=block.axial[n%lanes];
            c.shear=block.shear.get(n%lanes);
            c.yielding=block.yielding[n%lanes]!=0;
        }
        if(pass+1==iterations || (awake && pass%3==1))volume_projection(inv_h2,pass+1==iterations);
    }
    return true;
}
}
#else
namespace aircombat {
bool Structure::project_batches(double,int,bool){return false;}
}
#endif
