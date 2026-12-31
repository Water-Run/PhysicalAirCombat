// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "../src/shards.hpp"
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <sstream>
#include <tuple>

// The railway layer as one RR02 archive, however it is installed. Checks
// refer to pages by their place in the undivided directory.
inline std::stringstream undivided_rails(const std::string& city){
    using Key=std::tuple<std::int32_t,std::int32_t,std::uint32_t>;
    std::vector<std::pair<Key,std::string>> pages;
    for(const auto& path:aircombat::detail::shard_paths(city,"railways.rls")){
        std::ifstream file(path,std::ios::binary);
        std::array<char,4> tag{};
        std::uint32_t count=0;
        file.read(tag.data(),4);file.read(reinterpret_cast<char*>(&count),4);
        if(!file || std::memcmp(tag.data(),"RR02",4))throw std::runtime_error("Invalid railway shard");
        for(std::uint32_t i=0;i<count;++i){
            std::array<std::uint32_t,4> head{};
            file.read(reinterpret_cast<char*>(head.data()),16);
            std::string bytes(16+std::size_t(head[3])*64,'\0');
            std::memcpy(bytes.data(),head.data(),16);
            if(!file.read(bytes.data()+16,std::streamsize(bytes.size()-16)))
                throw std::runtime_error("Truncated railway shard");
            pages.emplace_back(Key{std::int32_t(head[0]),std::int32_t(head[1]),head[2]},std::move(bytes));
        }
    }
    std::ranges::sort(pages,{},[](const auto& p){return p.first;});
    std::stringstream out(std::ios::in|std::ios::out|std::ios::binary);
    const auto count=std::uint32_t(pages.size());
    out.write("RR02",4);out.write(reinterpret_cast<const char*>(&count),4);
    for(const auto& p:pages)out.write(p.second.data(),std::streamsize(p.second.size()));
    return out;
}
