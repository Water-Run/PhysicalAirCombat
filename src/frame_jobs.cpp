// SPDX-License-Identifier: GPL-3.0-or-later
#include "frame_jobs.hpp"
#if defined(__APPLE__)
#include <pthread/qos.h>
#elif defined(_WIN32)
// MinGW hides SetThreadInformation below Windows 8. Godot needs Windows 10.
#if !defined(_WIN32_WINNT) || _WIN32_WINNT<0x0A00
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <cstddef>
#include <vector>
#endif

namespace aircombat {
#if defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
namespace {
// Logical processors of the fastest kind. Empty when all are alike.
std::vector<ULONG> fast_processors(){
    ULONG bytes=0;
    GetSystemCpuSetInformation(nullptr,0,&bytes,GetCurrentProcess(),0);
    std::vector<std::byte> data(bytes);
    if(!bytes || !GetSystemCpuSetInformation(reinterpret_cast<SYSTEM_CPU_SET_INFORMATION*>(data.data()),bytes,&bytes,
            GetCurrentProcess(),0))return {};
    std::vector<ULONG> best;
    int top=-1,kinds=0;
    for(ULONG at=0;at<bytes;){
        const auto& entry=*reinterpret_cast<const SYSTEM_CPU_SET_INFORMATION*>(data.data()+at);
        if(!entry.Size)break;
        at+=entry.Size;
        if(entry.Type!=CpuSetInformation)continue;
        const int kind=entry.CpuSet.EfficiencyClass;
        if(kind>top){
            top=kind;++kinds;
            best.clear();
        }else if(kind<top && kinds==1)kinds=2;
        if(kind==top)best.push_back(entry.CpuSet.Id);
    }
    if(kinds<2)best.clear();
    return best;
}
}
#endif
void prefer_fast_core() noexcept {
    // Asking again on the same thread changes nothing.
    static thread_local bool asked=false;
    if(asked)return;
    asked=true;
#if defined(__APPLE__)
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE,0);
#elif defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
    // Opt out of power throttling, which would favour the efficient cores.
    // Older systems reject the request and keep their default.
    THREAD_POWER_THROTTLING_STATE state{};
    state.Version=THREAD_POWER_THROTTLING_CURRENT_VERSION;
    state.ControlMask=THREAD_POWER_THROTTLING_EXECUTION_SPEED;
    SetThreadInformation(GetCurrentThread(),ThreadPowerThrottling,&state,sizeof(state));
    // The opt-out alone still leaves a thread of an unfocused window on a
    // slow core. A CPU set is a preference, not a fixed assignment: the
    // system may use other processors when these are taken.
    try {
        static const auto fast=fast_processors();
        if(!fast.empty())SetThreadSelectedCpuSets(GetCurrentThread(),fast.data(),ULONG(fast.size()));
    } catch(...){}
#endif
}
} // namespace aircombat
