// SPDX-License-Identifier: GPL-3.0-or-later
//
// Software keyboard applet bridge for yuzu-cmd.
//
// The emulator publishes a request in shared memory and waits on an event.
// eden_host polls the request, the Flutter frontend displays the input dialog,
// then eden_host writes the response and signals the event.

#include "yinglong_software_keyboard.h"
#include "yinglong_software_keyboard_ipc.h"

#include <windows.h>

#include <algorithm>
#include <iterator>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <utility>

#include "core/core.h"
#include "core/frontend/applets/software_keyboard.h"
#include "core/hle/service/am/frontend/applets.h"

namespace {

using Core::Frontend::InlineAppearParameters;
using Core::Frontend::InlineTextParameters;
using Core::Frontend::KeyboardInitializeParameters;
using Core::Frontend::SoftwareKeyboardApplet;
using Service::AM::Frontend::SwkbdPasswordMode;
using Service::AM::Frontend::SwkbdReplyType;
using Service::AM::Frontend::SwkbdResult;
using Service::AM::Frontend::SwkbdTextCheckResult;

std::mutex g_request_mutex;

template <std::size_t N>
void CopyText(wchar_t (&destination)[N], const std::u16string& source) {
    const std::size_t count = std::min(source.size(), N - 1);
    for (std::size_t i = 0; i < count; ++i) {
        destination[i] = static_cast<wchar_t>(source[i]);
    }
    destination[count] = L'\0';
}

std::u16string ReadText(const wchar_t* source, std::size_t capacity) {
    std::u16string out;
    out.reserve(capacity);
    for (std::size_t i = 0; i < capacity && source[i] != L'\0'; ++i) {
        out.push_back(static_cast<char16_t>(source[i]));
    }
    return out;
}

class YinglongSoftwareKeyboard final : public SoftwareKeyboardApplet {
public:
    YinglongSoftwareKeyboard(HANDLE map_handle_, void* shared_view_, HANDLE response_event_)
        : map_handle{map_handle_}, shared_view{shared_view_}, response_event{response_event_} {}

    ~YinglongSoftwareKeyboard() override {
        if (map_handle != nullptr) {
            UnmapViewOfFile(shared_view);
            CloseHandle(response_event);
            CloseHandle(map_handle);
        }
    }

    void Close() const override {}

    void InitializeKeyboard(bool is_inline, KeyboardInitializeParameters initialize_parameters,
                            SubmitNormalCallback submit_normal_callback_,
                            SubmitInlineCallback submit_inline_callback_) override {
        (void)is_inline;
        std::lock_guard lock{state_mutex};
        parameters = std::move(initialize_parameters);
        submit_normal_callback = std::move(submit_normal_callback_);
        submit_inline_callback = std::move(submit_inline_callback_);
    }

    void ShowNormalKeyboard() const override {
        KeyboardInitializeParameters params;
        SubmitNormalCallback callback;
        {
            std::lock_guard lock{state_mutex};
            params = parameters;
            callback = submit_normal_callback;
        }
        if (!callback || shared_view == nullptr || response_event == nullptr) {
            return;
        }
        StartRequest(false, std::move(params), std::move(callback), {});
    }

    void ShowTextCheckDialog(SwkbdTextCheckResult,
                             std::u16string) const override {}

    void ShowInlineKeyboard(InlineAppearParameters appear_parameters) const override {
        KeyboardInitializeParameters params;
        SubmitInlineCallback callback;
        {
            std::lock_guard lock{state_mutex};
            params = parameters;
            callback = submit_inline_callback;
        }
        if (!callback || shared_view == nullptr || response_event == nullptr) {
            return;
        }
        if (appear_parameters.max_text_length > 0) {
            params.max_text_length = appear_parameters.max_text_length;
        }
        params.min_text_length = appear_parameters.min_text_length;
        params.type = appear_parameters.type;
        params.password_mode = SwkbdPasswordMode::Disabled;
        params.disable_cancel_button = appear_parameters.disable_cancel_button;
        StartRequest(true, std::move(params), {}, std::move(callback));
    }

    void HideInlineKeyboard() const override {}
    void InlineTextChanged(InlineTextParameters) const override {}
    void ExitKeyboard() const override {}

private:
    void StartRequest(bool inline_request, KeyboardInitializeParameters params,
                      SubmitNormalCallback normal_callback,
                      SubmitInlineCallback inline_callback) const {
        auto* shared = static_cast<Yinglong::SwkbdIpc::Shared*>(shared_view);
        const HANDLE event = response_event;

        std::thread([shared, event, inline_request, params = std::move(params),
                     normal_callback = std::move(normal_callback),
                     inline_callback = std::move(inline_callback)]() {
            std::lock_guard lock{g_request_mutex};

            shared->kind = inline_request ? 1U : 0U;
            shared->max_length = params.max_text_length;
            shared->min_length = params.min_text_length;
            shared->swkbd_type = static_cast<std::uint32_t>(params.type);
            shared->password = params.password_mode == SwkbdPasswordMode::Enabled ? 1U : 0U;
            shared->disable_cancel = params.disable_cancel_button ? 1U : 0U;
            CopyText(shared->title, params.header_text);
            CopyText(shared->guide, params.guide_text);
            CopyText(shared->initial_text, params.initial_text);
            MemoryBarrier();
            const long request_id = InterlockedIncrement(&shared->request_id);
            bool responded = false;
            for (;;) {
                if (WaitForSingleObject(event, INFINITE) != WAIT_OBJECT_0) {
                    break;
                }
                MemoryBarrier();
                if (InterlockedCompareExchange(&shared->response_id, 0, 0) == request_id) {
                    responded = true;
                    break;
                }
            }

            std::u16string text;
            if (responded) {
                text = ReadText(shared->result_text, std::size(shared->result_text));
            }
            const bool accepted = responded && shared->result == 0;
            if (inline_request) {
                if (inline_callback) {
                    if (accepted) {
                        const auto cursor = static_cast<s32>(text.size());
                        inline_callback(SwkbdReplyType::DecidedEnter, std::move(text), cursor);
                    } else {
                        inline_callback(SwkbdReplyType::DecidedCancel, u"", 0);
                    }
                }
            } else if (normal_callback) {
                normal_callback(accepted ? SwkbdResult::Ok : SwkbdResult::Cancel,
                                accepted ? std::move(text) : std::u16string{}, true);
            }
        }).detach();
    }

    HANDLE map_handle{};
    void* shared_view{};
    HANDLE response_event{};
    mutable std::mutex state_mutex;
    KeyboardInitializeParameters parameters{};
    SubmitNormalCallback submit_normal_callback;
    SubmitInlineCallback submit_inline_callback;
};

} // namespace

namespace Yinglong {

namespace {

Yinglong::SwkbdIpc::Shared* g_host_shared = nullptr;

} // namespace

void RegisterSoftwareKeyboard(Core::System& system) {
    wchar_t map_name[512]{};
    wchar_t event_name[512]{};
    if (GetEnvironmentVariableW(Yinglong::SwkbdIpc::kMapEnvironment, map_name,
                                std::size(map_name)) == 0 ||
        GetEnvironmentVariableW(Yinglong::SwkbdIpc::kResponseEventEnvironment, event_name,
                                std::size(event_name)) == 0) {
        return;
    }

    HANDLE map = OpenFileMappingW(FILE_MAP_ALL_ACCESS, FALSE, map_name);
    if (map == nullptr) {
        return;
    }
    void* view = MapViewOfFile(map, FILE_MAP_ALL_ACCESS, 0, 0,
                               sizeof(Yinglong::SwkbdIpc::Shared));
    if (view == nullptr) {
        CloseHandle(map);
        return;
    }
    HANDLE event = OpenEventW(SYNCHRONIZE, FALSE, event_name);
    if (event == nullptr) {
        UnmapViewOfFile(view);
        CloseHandle(map);
        return;
    }

    auto* shared = static_cast<Yinglong::SwkbdIpc::Shared*>(view);
    g_host_shared = shared;
    InterlockedExchange(&shared->pause_request, 0);
    InterlockedExchange(&shared->pause_ack, 0);
    MemoryBarrier();
    InterlockedExchange(&shared->pause_supported, 1);

    Service::AM::Frontend::FrontendAppletSet set;
    set.software_keyboard =
        std::make_unique<YinglongSoftwareKeyboard>(map, view, event);
    system.SetFrontendAppletSet(std::move(set));
}

void PollHostPause(Core::System& system) {
    auto* shared = g_host_shared;
    if (shared == nullptr || !system.IsPoweredOn()) {
        return;
    }

    const LONG requested = InterlockedCompareExchange(&shared->pause_request, 0, 0);
    const LONG acknowledged = InterlockedCompareExchange(&shared->pause_ack, 0, 0);
    if (requested == acknowledged) {
        // Internal work can briefly resume the system while the host holds a
        // pause request; keep the host-driven pause authoritative.
        if (requested != 0 && !system.IsPaused()) {
            system.Pause();
        }
        return;
    }

    const bool pause = requested != 0;
    if (pause != system.IsPaused()) {
        if (pause) {
            system.Pause();
        } else {
            system.Run();
        }
    }
    InterlockedExchange(&shared->pause_ack, pause ? 1 : 0);
}

} // namespace Yinglong
