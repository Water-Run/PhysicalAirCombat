// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/rect2i.hpp>
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <dwmapi.h>
#endif

// What the engine has no call for: whether Windows itself draws the frame of a
// window, and the place to which a maximised window goes back.
class WindowFrame : public godot::Object {
    GDCLASS(WindowFrame, godot::Object)
#ifdef _WIN32
    static HWND handle(int64_t id){
        const auto h=reinterpret_cast<HWND>(static_cast<intptr_t>(id));
        return IsWindow(h)?h:nullptr;
    }
#endif
protected:
    static void _bind_methods(){
        using namespace godot;
        ClassDB::bind_static_method("WindowFrame",D_METHOD("drawn","id"),&WindowFrame::drawn);
        ClassDB::bind_static_method("WindowFrame",D_METHOD("renew","id"),&WindowFrame::renew);
        ClassDB::bind_static_method("WindowFrame",D_METHOD("set_normal","id","place"),&WindowFrame::set_normal);
    }
public:
    // 1 when the compositor draws the title bar, 0 when a window that has one
    // is left with the old kind, -1 when there is nothing to ask about.
    static int drawn(int64_t id){
#ifdef _WIN32
        const HWND h=handle(id);
        if(!h || (GetWindowLongPtrW(h,GWL_STYLE)&WS_CAPTION)!=WS_CAPTION)return -1;
        BOOL on=FALSE;
        if(FAILED(DwmGetWindowAttribute(h,DWMWA_NCRENDERING_ENABLED,&on,sizeof(on))))return -1;
        return on?1:0;
#else
        (void)id;
        return -1;
#endif
    }
    static int renew(int64_t id){
#ifdef _WIN32
        const HWND h=handle(id);
        if(!h)return -1;
        SetWindowRgn(h,nullptr,TRUE);
        const DWMNCRENDERINGPOLICY on=DWMNCRP_ENABLED;
        DwmSetWindowAttribute(h,DWMWA_NCRENDERING_POLICY,&on,sizeof(on));
        SetWindowPos(h,nullptr,0,0,0,0,SWP_FRAMECHANGED|SWP_NOMOVE|SWP_NOSIZE|SWP_NOZORDER|SWP_NOACTIVATE);
        RedrawWindow(h,nullptr,nullptr,RDW_FRAME|RDW_INVALIDATE);
#endif
        return drawn(id);
    }
    static void set_normal(int64_t id,godot::Rect2i place){
#ifdef _WIN32
        const HWND h=handle(id);
        WINDOWPLACEMENT now{};
        now.length=sizeof(now);
        if(!h || !GetWindowPlacement(h,&now) || now.showCmd!=SW_SHOWMAXIMIZED)return;
        now.rcNormalPosition={place.position.x,place.position.y,place.position.x+place.size.x,place.position.y+place.size.y};
        SetWindowPlacement(h,&now);
#else
        (void)id;(void)place;
#endif
    }
};
