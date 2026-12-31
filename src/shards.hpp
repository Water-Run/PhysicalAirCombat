// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <json.hpp>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace aircombat::detail {
// Large map layers are stored as one complete archive per 2 x 2 degree block.
// city/shards.json lists them in order. Every page lives in exactly one shard,
// and its bytes are those of the undivided archive, which is also accepted.
inline std::vector<std::string> shard_paths(const std::string& directory,const std::string& layer){
    std::ifstream file(directory+"shards.json");
    if(!file)return {directory+layer};
    const auto book=nlohmann::json::parse(file);
    if(book.at("format")!=1)throw std::runtime_error("Unsupported shard list");
    const auto& layers=book.at("layers");
    const auto it=layers.find(layer);
    if(it==layers.end())return {directory+layer};
    std::vector<std::string> out;
    for(const auto& row:it->at("files")){
        const auto name=row.at("file").get<std::string>();
        if(name.empty() || name.find("..")!=std::string::npos || name.front()=='/' || name.find('\\')!=std::string::npos)
            throw std::runtime_error("Invalid shard name");
        const auto path=directory+name;
        std::ifstream part(path,std::ios::binary|std::ios::ate);
        if(!part || part.tellg()!=row.at("bytes").get<std::streamoff>())
            throw std::runtime_error("Missing or incomplete map shard: "+name);
        out.push_back(path);
    }
    return out;
}
} // namespace aircombat::detail
