// SPDX-License-Identifier: GPL-3.0-or-later
//
// Shared memory layout between eden-cli (software keyboard applet) and
// eden_host (Flutter bridge). Both sides are built from this same header.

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
};

} // namespace Yinglong::SwkbdIpc
