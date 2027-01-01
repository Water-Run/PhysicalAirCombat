// SPDX-License-Identifier: GPL-3.0-or-later
// Page bodies of the WL02 street and facade archives.
//
// A WL01 page holds the vertex arrays as the renderer wants them: position,
// normal, UV and UV2 of every vertex, then the indices. WL02 stores the same
// words by column over whole quads, which compresses to about a quarter. Up
// to three vertices of a page with triangles follow the quads as they are.
// Nothing is rounded: weave() returns the WL01 body byte for byte.
#pragma once
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace aircombat::street_pages {
// Consecutive quads of a road share an edge. The first two corners of a quad
// are then stored as the difference from the last two of the one before, and
// the words are split into byte planes.
constexpr std::uint32_t CHAIN=1;
// Indices follow as differences. Without this bit each quad has 0 1 2 0 2 3.
constexpr std::uint32_t INDICES=2;
constexpr std::uint32_t WORDS=40;

constexpr std::size_t stored(std::size_t vertices,std::size_t indices,std::uint32_t mode){
    return vertices*40+(mode&INDICES?indices*4:0);
}

// False when the sizes do not describe a page. Little endian, like the archive.
inline bool weave(const std::uint8_t* body,std::size_t size,std::uint32_t vertices,std::uint32_t indices,std::uint32_t mode,std::uint8_t* out){
    const std::size_t quads=vertices/4, rest=(vertices%4)*40;
    if(mode>3 || size!=stored(vertices,indices,mode) || (!(mode&INDICES) && (rest || indices!=quads*6)))return false;
    std::vector<std::uint32_t> words(std::size_t(vertices)*10);
    std::memcpy(words.data()+quads*WORDS,body+quads*160,rest);
    if(mode&CHAIN){
        for(std::size_t w=0;w<WORDS;++w)for(std::size_t b=0;b<4;++b){
            const auto* plane=body+(w*4+b)*quads;
            for(std::size_t q=0;q<quads;++q)words[q*WORDS+w]|=std::uint32_t(plane[q])<<(8*b);
        }
        for(std::size_t q=1;q<quads;++q){
            auto* row=words.data()+q*WORDS;
            for(std::size_t k=0;k<10;++k){row[k]^=row[k-10];row[10+k]^=row[k-20];}
        }
    }else for(std::size_t w=0;w<WORDS;++w){
        const auto* column=body+w*4*quads;
        for(std::size_t q=0;q<quads;++q)std::memcpy(&words[q*WORDS+w],column+4*q,4);
    }
    // Position, normal, UV, UV2.
    constexpr std::size_t from[]={0,3,6,8}, width[]={3,3,2,2};
    for(std::size_t part=0;part<4;++part){
        for(std::size_t v=0;v<vertices;++v){
            std::memcpy(out,words.data()+v*10+from[part],width[part]*4);
            out+=width[part]*4;
        }
    }
    if(mode&INDICES){
        const auto* source=body+std::size_t(vertices)*40;
        std::uint32_t index=0;
        for(std::size_t i=0;i<indices;++i){
            std::uint32_t step;
            std::memcpy(&step,source+4*i,4);
            index+=step;
            std::memcpy(out+4*i,&index,4);
        }
    }else for(std::size_t q=0;q<quads;++q){
        const std::uint32_t a=std::uint32_t(4*q), list[]={a,a+1,a+2,a,a+2,a+3};
        std::memcpy(out+24*q,list,24);
    }
    return true;
}

// The reverse of weave(), for tests and tools. Indices are kept unless regular.
inline std::vector<std::uint8_t> braid(const std::uint8_t* raw,std::uint32_t vertices,std::uint32_t indices,std::uint32_t& mode){
    const std::size_t quads=vertices/4, rest=(vertices%4)*40;
    std::vector<std::uint32_t> words(std::size_t(vertices)*10);
    constexpr std::size_t from[]={0,3,6,8}, width[]={3,3,2,2};
    for(std::size_t part=0;part<4;++part)for(std::size_t v=0;v<vertices;++v){
        std::memcpy(words.data()+v*10+from[part],raw,width[part]*4);
        raw+=width[part]*4;
    }
    bool regular=!rest && indices==quads*6;
    for(std::size_t i=0;regular && i<indices;++i){
        constexpr std::uint32_t corner[]={0,1,2,0,2,3};
        std::uint32_t at;
        std::memcpy(&at,raw+4*i,4);
        regular=at==4*(i/6)+corner[i%6];
    }
    mode=(mode&CHAIN)|(regular?0:INDICES);
    std::vector<std::uint8_t> out(stored(vertices,indices,mode));
    if(mode&CHAIN){
        for(std::size_t q=quads;q-->1;){
            auto* row=words.data()+q*WORDS;
            for(std::size_t k=0;k<10;++k){row[k]^=row[k-10];row[10+k]^=row[k-20];}
        }
        for(std::size_t w=0;w<WORDS;++w)for(std::size_t b=0;b<4;++b)for(std::size_t q=0;q<quads;++q)
            out[(w*4+b)*quads+q]=std::uint8_t(words[q*WORDS+w]>>(8*b));
    }else for(std::size_t w=0;w<WORDS;++w)for(std::size_t q=0;q<quads;++q)
        std::memcpy(out.data()+(w*quads+q)*4,&words[q*WORDS+w],4);
    std::memcpy(out.data()+quads*160,words.data()+quads*WORDS,rest);
    if(mode&INDICES){
        std::uint32_t last=0;
        for(std::size_t i=0;i<indices;++i){
            std::uint32_t at;
            std::memcpy(&at,raw+4*i,4);
            const std::uint32_t step=at-last;
            std::memcpy(out.data()+std::size_t(vertices)*40+4*i,&step,4);
            last=at;
        }
    }
    return out;
}
}
