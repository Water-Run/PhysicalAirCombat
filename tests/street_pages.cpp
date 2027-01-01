// SPDX-License-Identifier: GPL-3.0-or-later
// WL02 page bodies must return the WL01 body byte for byte.
#include <aircombat/street_pages.hpp>
#include <cstdio>
#include <random>

using namespace aircombat::street_pages;

// The facade pages also get `spare` vertices of a roof triangle.
static std::vector<std::uint8_t> page(std::uint32_t quads,bool road,std::uint32_t spare,std::mt19937& dice){
    std::vector<float> v(quads*40+spare*10);
    std::uniform_real_distribution<float> jitter(-3.f,3.f);
    for(std::uint32_t q=0;q<quads;++q)for(int c=0;c<4;++c)for(int k=0;k<10;++k){
        // Stations q and q+1 of one ribbon, left and right edge.
        const bool far=c>1, right=c==1 || c==2;
        v[(q*4+c)*10+k]=road?float(q+far)*12.7f+(right?k*.31f:k*-.77f):jitter(dice);
    }
    for(std::size_t i=quads*40;i<v.size();++i)v[i]=jitter(dice);
    std::vector<std::uint8_t> out;
    const auto put=[&](const void* p,std::size_t n){const auto* b=static_cast<const std::uint8_t*>(p);out.insert(out.end(),b,b+n);};
    constexpr int from[]={0,3,6,8}, width[]={3,3,2,2};
    for(int part=0;part<4;++part)for(std::uint32_t i=0;i<quads*4+spare;++i)put(&v[i*10+from[part]],width[part]*4);
    for(std::uint32_t q=0;q<quads;++q){
        std::uint32_t a=4*q, list[]={a,a+1,a+2,a,a+2,a+3};
        // Every third facade panel is turned over, as around a window recess.
        if(!road && q%3==0)std::swap(list[1],list[2]);
        put(list,sizeof list);
    }
    if(spare)for(std::uint32_t k=0;k<3;++k){const std::uint32_t at=quads*4+k%spare;put(&at,4);}
    return out;
}

int main(){
    int failures=0;
    std::mt19937 dice(20270101);
    for(const std::uint32_t quads:{1u,2u,3u,64u,4097u})for(const bool road:{false,true})for(const std::uint32_t spare:{0u,1u,3u})for(const std::uint32_t first:{0u,CHAIN}){
        if(road && spare)continue;
        const std::uint32_t nv=quads*4+spare, ni=quads*6+(spare?3:0);
        const auto raw=page(quads,road,spare,dice);
        std::uint32_t mode=first;
        const auto body=braid(raw.data(),nv,ni,mode);
        if(body.size()!=stored(nv,ni,mode) || bool(mode&INDICES)==road){std::printf("layout %u %d %u\n",quads,road,mode);++failures;}
        std::vector<std::uint8_t> back(raw.size());
        if(!weave(body.data(),body.size(),nv,ni,mode,back.data()) || back!=raw){std::printf("page %u %d %u differs\n",quads,road,mode);++failures;}
        // A short, long or mislabelled page is refused before anything is read.
        if(weave(body.data(),body.size()-4,nv,ni,mode,back.data()) || weave(body.data(),body.size(),nv,ni,mode^INDICES,back.data()) ||
           weave(body.data(),body.size(),nv,ni,mode|4,back.data()) || weave(body.data(),body.size(),nv+1,ni,mode,back.data())){std::printf("bad page %u accepted\n",quads);++failures;}
    }
    std::printf("street pages: %d failures\n",failures);
    return failures!=0;
}
