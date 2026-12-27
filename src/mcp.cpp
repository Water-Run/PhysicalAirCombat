// SPDX-License-Identifier: GPL-3.0-or-later
// Desktop MCP stdio server. The simulator owns the command registry, policy
// and state. This process never evaluates a command as a shell expression.
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <shellapi.h>
#include <io.h>
#include <fcntl.h>
#else
#include <arpa/inet.h>
#include <unistd.h>
#include <csignal>
#include <sys/socket.h>
#endif
#include <json.hpp>
#include <algorithm>
#include <array>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>

namespace {
using J=nlohmann::json;
const J server={{"name","PhysicalAirCombat"},{"version","1.0.0"}};
const J capabilities={{"tools",J::object()}};
const char *modern="2026-07-28";
const J versions=J::array({modern,"2025-11-25","2025-06-18","2025-03-26","2024-11-05"});
const auto metadata=J{{"io.modelcontextprotocol/serverInfo",server}};
std::filesystem::path session;

struct Link {
#ifdef _WIN32
    SOCKET fd=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP);
    ~Link(){if(fd!=INVALID_SOCKET)closesocket(fd);}
    bool valid()const{return fd!=INVALID_SOCKET;}
#else
    int fd=socket(AF_INET,SOCK_STREAM,0);
    ~Link(){if(fd>=0)close(fd);}
    bool valid()const{return fd>=0;}
#endif
};

J exchange_command(const std::string& op,const std::string& input){
    if(input.size()>24576)return {{"ok",false},{"error","Command exceeds 24 KiB"}};
    std::ifstream cfg(session,std::ios::binary);
    if(!cfg || std::filesystem::file_size(session)>1024)
        return {{"ok",false},{"error","Open PhysicalAirCombat and enable local MCP access in Agent settings."}};
    auto auth=J::parse(cfg,nullptr,false);
    if(!auth.is_object() || !auth["port"].is_number_integer() || !auth["token"].is_string() ||
       auth["token"].get_ref<const std::string&>().size()!=64)
        return {{"ok",false},{"error","Invalid game session. Re-enable local MCP access."}};
    const auto port=auth["port"].get<int>();
    Link channel;
    if(port<1 || port>65535 || !channel.valid())throw std::runtime_error("session");
    sockaddr_in local{};
    local.sin_family=AF_INET;
    local.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    local.sin_port=htons(static_cast<unsigned short>(port));
#ifdef _WIN32
    DWORD timeout=12000;
#else
    timeval timeout{12,0};
#endif
    for(int type:{SO_RCVTIMEO,SO_SNDTIMEO})
        setsockopt(channel.fd,SOL_SOCKET,type,reinterpret_cast<const char*>(&timeout),sizeof(timeout));
    if(connect(channel.fd,reinterpret_cast<const sockaddr*>(&local),sizeof(local))!=0)
        return {{"ok",false},{"error","The selected local game session is not running."}};
    std::string line=J{{"op",op},{"input",input},{"token",auth["token"]}}.dump()+"\n";
    for(size_t offset=0;offset<line.size();){
        const auto n=send(channel.fd,line.data()+offset,int(line.size()-offset),0);
        if(n<=0)throw std::runtime_error("send");
        offset+=size_t(n);
    }
    std::array<char,16384> buffer{};
    std::string response;
    while(response.size()<4*1024*1024){
        const auto n=recv(channel.fd,buffer.data(),int(buffer.size()),0);
        if(n<=0)break;
        response.append(buffer.data(),size_t(n));
        if(response.back()=='\n'){
            auto result=J::parse(response,nullptr,false);
            if(result.is_object() && result.contains("ok"))return result;
            break;
        }
    }
    return {{"ok",false},{"error","No response. Verify game state before repeating a command."}};
}

J descriptor(std::string name,std::string note,bool query){
    return {{"name",name},{"description",note},
            {"inputSchema",{{"type","object"},{"properties",{{"input",{{"type","string"},{"maxLength",8192}}}}},
                {"required",J::array({"input"})},{"additionalProperties",false}}},
            {"annotations",{{"readOnlyHint",query},{"destructiveHint",!query},{"openWorldHint",false}}}};
}
struct Protocol {
    bool started=false;
    bool legacy=false;
    J serve(const J& msg){
        if(!msg.is_object() || msg.value("jsonrpc","")!="2.0" || !msg.contains("method") ||
           !msg.at("method").is_string())return {{"jsonrpc","2.0"},{"id",nullptr},{"error",{{"code",-32600},{"message","Invalid Request"}}}};
        const auto method=msg["method"].get<std::string>();
        if(!msg.contains("id")){
            if(method=="notifications/initialized" && started)legacy=true;
            return nullptr;
        }
        const auto& id=msg.at("id");
        auto error=[&](int code,std::string why){
            return J{{"jsonrpc","2.0"},{"id",id},{"error",{{"code",code},{"message",why}}}};
        };
        const auto params=msg.value("params",J::object());
        if(!params.is_object())return error(-32602,"Invalid params");
        auto meta=params.value("_meta",J::object());
        if(!meta.is_object())return error(-32602,"Invalid request metadata");
        const auto version=meta.value("io.modelcontextprotocol/protocolVersion","");
        const bool current=version==modern || method=="server/discover";
        if(!version.empty() && version!=modern){
            auto problem=error(-32022,"Unsupported protocol version");
            problem["error"]["data"]={{"supported",versions},{"requested",version}};
            return problem;
        }
        auto result=[&](J value){
            if(current){
                value["resultType"]="complete";
                value["_meta"]=metadata;
                if(method=="tools/list" || method=="server/discover"){
                    value["ttlMs"]=60000;
                    value["cacheScope"]="public";
                }
            }
            return J{{"jsonrpc","2.0"},{"id",id},{"result",value}};
        };
        if(method=="server/discover")
            return result({{"supportedVersions",versions},{"capabilities",capabilities}});
        if(method=="initialize"){
            const auto requested=params.value("protocolVersion","");
            const std::string active=(requested!=modern && std::find(versions.begin(),versions.end(),requested)!=versions.end())?
                requested:"2025-11-25";
            started=true;
            return result({{"protocolVersion",active},{"capabilities",capabilities},{"serverInfo",server}});
        }
        if(method=="ping")return result(J::object());
        if(!current && !legacy)return error(-32002,"Session has not initialized");
        if(method=="tools/list")return result({{"tools",J::array({
            descriptor("pac_execute","Execute one in-game console command. Start with Get-Command, Get-Help Set-FlightPlan or Find-Manual -Query 翼. Only game commands are accepted. Check ok and never repeat a state change blindly.",false),
            descriptor("pac_complete","Complete a partial game command, parameter or value. Preserve any trailing space.",true)})}});
        if(method!="tools/call")return error(-32601,"Method not found");
        const auto name=params.value("name","");
        const auto args=params.value("arguments",J::object());
        if(name!="pac_execute" && name!="pac_complete")return error(-32602,"Unknown tool");
        if(!args.is_object() || args.size()!=1 || !args.contains("input") || !args["input"].is_string())
            return error(-32602,"Expected a single input string");
        J out;
        try{out=exchange_command(name=="pac_complete"?"complete":"line",args["input"].get<std::string>());}
        catch(const std::exception&){out={{"ok",false},{"error","Could not exchange a request with the local simulator."}};}
        return result({{"isError",!out.value("ok",false)},
            {"content",J::array({{{"type","text"},{"text",out.dump()}}})},{"structuredContent",out}});
    }
};
}

int main(int argc,char** argv){
#ifdef _WIN32
    _setmode(_fileno(stdin),_O_BINARY);
    _setmode(_fileno(stdout),_O_BINARY);
    WSADATA data{};
    if(WSAStartup(MAKEWORD(2,2),&data))return 1;
#else
    std::signal(SIGPIPE,SIG_IGN);
#endif
    if(argc==3 && std::string(argv[1])=="--session"){
#ifdef _WIN32
        int count=0;
        if(auto wide=CommandLineToArgvW(GetCommandLineW(),&count)){
            if(count==3)session=wide[2];
            LocalFree(wide);
        }
#else
        session=argv[2];
#endif
    }
    Protocol p;
    std::string line;
    while(std::getline(std::cin,line)){
        J reply;
        try{
            auto msg=line.size()>128*1024?J(J::value_t::discarded):J::parse(line,nullptr,false);
            if(msg.is_discarded())reply={{"jsonrpc","2.0"},{"id",nullptr},{"error",{{"code",-32700},{"message","Parse error"}}}};
            else reply=p.serve(msg);
        }catch(const std::exception&){
            reply={{"jsonrpc","2.0"},{"id",nullptr},{"error",{{"code",-32602},{"message","Invalid request parameters"}}}};
        }
        if(!reply.is_null())std::cout<<reply.dump()<<"\n"<<std::flush;
    }
#ifdef _WIN32
    WSACleanup();
#endif
}
