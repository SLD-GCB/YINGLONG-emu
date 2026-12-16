// SPDX-License-Identifier: GPL-3.0-or-later
//
// Shared memory layout for the host channel (software keyboard and pause
// control) between eden-cli and eden_host. Both sides use this same header.

#pragma once

#include <cstdint>

namespace Yinglong::SwkbdIpc {

inline constexpr wchar_t kMapEnvironment[] = L"YINGLONG_SWKB_MAP";
inline constexpr wchar_t kResponseEventEnvironment[] = L"YINGLONG_SWKB_RSP";

struct Shared {
    volatile long request_id;
    volatile long response_id;
    std::uint32_t kind; // 0 = normal keyboard, 1 = inline keyboard
    std::uint32_t max_length;
    std::uint32_t min_length;
    std::uint32_t swkbd_type;
    std::uint32_t password;
    std::uint32_t disable_cancel;
    std::uint32_t result; // 0 = ok, 1 = cancel
    wchar_t title[256];
    wchar_t guide[512];
    wchar_t initial_text[512];
    wchar_t result_text[512];
    // Host-driven engine pause. The engine applies pause_request through
    // Core::System::Pause()/Run() and records the applied value in pause_ack.
    volatile long pause_request;
    volatile long pause_ack;
    volatile long pause_supported;
};

} // namespace Yinglong::SwkbdIpc
