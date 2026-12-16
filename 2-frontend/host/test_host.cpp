// SPDX-License-Identifier: GPL-3.0-or-later
//
// Smoke test for eden_host.dll: embeds test_child.exe, checks geometry, stops it.

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define UNICODE
#define _UNICODE

#include <windows.h>

#include <cstdio>
#include <string>

namespace {

std::string wide_to_utf8(const std::wstring& text) {
    if (text.empty()) {
        return {};
    }
    const int size = WideCharToMultiByte(CP_UTF8, 0, text.c_str(), -1, nullptr, 0, nullptr, nullptr);
    if (size <= 1) {
        return {};
    }
    std::string out(static_cast<size_t>(size - 1), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.c_str(), -1, out.data(), size, nullptr, nullptr);
    return out;
}

using VersionFn = const char* (*)();
using SetParentFn = int32_t (*)(uint64_t);
using SetEngineFn = int32_t (*)(const char*, const char*);
using LaunchEmbeddedFn = int32_t (*)(const char*);
using RectFn = int32_t (*)(int32_t, int32_t, int32_t, int32_t);
using RunningFn = int32_t (*)();
using StopFn = int32_t (*)();
using LastErrorFn = char* (*)();
using FreeStringFn = void (*)(char*);

HWND g_parent = nullptr;
int g_failures = 0;

void Check(bool condition, const char* what) {
    std::printf("[%s] %s\n", condition ? " ok " : "FAIL", what);
    if (!condition) {
        ++g_failures;
    }
}

LRESULT CALLBACK ParentProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, message, wparam, lparam);
}

HWND CreateParentWindow(HINSTANCE instance) {
    WNDCLASSW window_class{};
    window_class.lpfnWndProc = ParentProc;
    window_class.hInstance = instance;
    window_class.lpszClassName = L"EdenHostTestParent";
    window_class.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_APPWORKSPACE + 1);
    RegisterClassW(&window_class);

    HWND window = CreateWindowExW(0, window_class.lpszClassName, L"EdenHostTestParent",
                                  WS_OVERLAPPEDWINDOW, 100, 100, 1024, 720, nullptr, nullptr,
                                  instance, nullptr);
    if (window != nullptr) {
        ShowWindow(window, SW_SHOW);
        UpdateWindow(window);
    }
    return window;
}

struct FindContext {
    HWND parent;
    DWORD pid;
    HWND found;
};

BOOL CALLBACK FindChildProc(HWND hwnd, LPARAM lparam) {
    auto* context = reinterpret_cast<FindContext*>(lparam);
    if (GetParent(hwnd) != context->parent || !IsWindowVisible(hwnd)) {
        return TRUE;
    }
    context->found = hwnd;
    return FALSE;
}

} // namespace

int wmain(int argc, wchar_t** argv) {
    HINSTANCE instance = GetModuleHandleW(nullptr);

    g_parent = CreateParentWindow(instance);
    if (g_parent == nullptr) {
        std::printf("FAIL: cannot create parent window\n");
        return 1;
    }

    HMODULE library = LoadLibraryW(L"eden_host.dll");
    if (library == nullptr) {
        std::printf("FAIL: cannot load eden_host.dll (error %lu)\n", GetLastError());
        return 1;
    }

    auto version = reinterpret_cast<VersionFn>(GetProcAddress(library, "eden_ffi_version"));
    auto set_parent = reinterpret_cast<SetParentFn>(GetProcAddress(library, "eden_set_parent"));
    auto set_engine = reinterpret_cast<SetEngineFn>(GetProcAddress(library, "eden_set_engine"));
    auto launch_embedded =
        reinterpret_cast<LaunchEmbeddedFn>(GetProcAddress(library, "eden_launch_embedded"));
    auto game_rect = reinterpret_cast<RectFn>(GetProcAddress(library, "eden_game_rect"));
    auto running = reinterpret_cast<RunningFn>(GetProcAddress(library, "eden_game_running"));
    auto stop = reinterpret_cast<StopFn>(GetProcAddress(library, "eden_stop_game"));
    auto last_error = reinterpret_cast<LastErrorFn>(GetProcAddress(library, "eden_last_error"));
    auto free_string = reinterpret_cast<FreeStringFn>(GetProcAddress(library, "eden_free_string"));

    if (!version || !set_parent || !set_engine || !launch_embedded || !game_rect || !running ||
        !stop || !last_error || !free_string) {
        std::printf("FAIL: missing export\n");
        return 1;
    }

    std::printf("eden_host %s\n", version());

    const std::string child_utf8 = argc > 1 ? wide_to_utf8(argv[1]) : "test_child.exe";

    set_parent(reinterpret_cast<uint64_t>(g_parent));
    Check(set_engine(child_utf8.c_str(), nullptr) == 0, "set_engine");

    const int32_t launched = launch_embedded("");
    if (launched != 0) {
        char* error = last_error();
        std::printf("FAIL: launch_embedded -> %s\n", error != nullptr ? error : "(no error)");
        if (error != nullptr) {
            free_string(error);
        }
        return 1;
    }
    Check(true, "launch_embedded");

    FindContext context{g_parent, 0, nullptr};
    EnumChildWindows(g_parent, FindChildProc, reinterpret_cast<LPARAM>(&context));
    Check(context.found != nullptr, "engine window is a child of the Flutter window");

    Check(game_rect(16, 16, 640, 480) == 0, "game_rect");

    if (context.found != nullptr) {
        POINT origin{0, 0};
        ClientToScreen(g_parent, &origin);
        RECT child_rect{};
        GetWindowRect(context.found, &child_rect);
        const int x = child_rect.left - origin.x;
        const int y = child_rect.top - origin.y;
        const int width = child_rect.right - child_rect.left;
        const int height = child_rect.bottom - child_rect.top;

        char buffer[160];
        std::snprintf(buffer, sizeof(buffer), "geometry (%d,%d %dx%d)", x, y, width, height);
        Check(x == 16 && y == 16 && width == 640 && height == 480, buffer);
    }

    Check(running() == 1, "game_running");
    Sleep(300);
    Check(stop() == 0, "stop_game");
    Sleep(200);
    Check(running() == 0, "game_running after stop");

    std::printf("%s (%d failure(s))\n", g_failures == 0 ? "PASS" : "FAILED", g_failures);
    DestroyWindow(g_parent);
    return g_failures == 0 ? 0 : 1;
}
