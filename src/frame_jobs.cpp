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
#endif

namespace aircombat {
void prefer_fast_core() noexcept {
#if defined(__APPLE__)
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE,0);
#elif defined(_WIN32) && defined(THREAD_POWER_THROTTLING_CURRENT_VERSION)
    // Opt out of power throttling, which would favour the efficient cores.
    // Older systems reject the request and keep their default.
    THREAD_POWER_THROTTLING_STATE state{};
    state.Version=THREAD_POWER_THROTTLING_CURRENT_VERSION;
    state.ControlMask=THREAD_POWER_THROTTLING_EXECUTION_SPEED;
    SetThreadInformation(GetCurrentThread(),ThreadPowerThrottling,&state,sizeof(state));
#endif
}
} // namespace aircombat
