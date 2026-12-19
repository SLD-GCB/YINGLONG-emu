// SPDX-License-Identifier: GPL-3.0-or-later
//
// eden_host: Windows sidecar that owns the engine process and its window.
//
// Stage 1: the engine runs out of process (eden-cli.exe / eden.exe) and its
// game window is reparented into the Flutter window. This keeps the UI alive
// when the engine crashes and lets the engine binary be swapped independently.

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX

#include "eden_abi.h"

#include <fstream>
#include <set>
#include <map>
#include <windows.h>
#include <shellapi.h>
#include <shlobj_core.h>
#include <userenv.h>
#include <vulkan/vulkan.h>
#include <tlhelp32.h>

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <iterator>
#include <memory>
#include <mutex>
#include <regex>
#include <string>
#include <chrono>
#include <thread>
#include <vector>

#include "yinglong_software_keyboard_ipc.h"

namespace fs = std::filesystem;

#define EDEN_EXPORT extern "C" __declspec(dllexport)

namespace {

std::mutex g_mutex;
std::string g_error;

HWND g_parent = nullptr;
HWND g_child = nullptr;
HANDLE g_process = nullptr;
bool g_paused = false;
bool g_pause_native = false;
DWORD g_pid = 0;
HANDLE g_keyboard_map = nullptr;
HANDLE g_keyboard_event = nullptr;
void* g_keyboard_view = nullptr;
std::wstring g_engine;
std::wstring g_config;
std::wstring g_profile;
std::wstring g_launch_title;
RECT g_rect{0, 0, 0, 0};
std::vector<std::wstring> g_updates;
std::vector<std::wstring> g_dlcs;
bool g_embedded = false;

// ---------------------------------------------------------------- utilities

std::wstring Utf8ToWide(const char* text) {
    if (text == nullptr) {
        return {};
    }
    const int size = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
    if (size <= 1) {
        return {};
    }
    std::wstring out(static_cast<size_t>(size - 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text, -1, out.data(), size);
    return out;
}

std::string WideToUtf8(const std::wstring& text) {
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

void HostFail(std::string message) {
    g_error = std::move(message);
}

char* Duplicate(const std::string& text) {
    auto* buffer = static_cast<char*>(std::malloc(text.size() + 1));
    if (buffer == nullptr) {
        return nullptr;
    }
    std::memcpy(buffer, text.c_str(), text.size() + 1);
    return buffer;
}

std::string LastSystemError() {
    const DWORD code = GetLastError();
    char* text = nullptr;
    const DWORD size = FormatMessageA(
        FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
        nullptr, code, MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT),
        reinterpret_cast<char*>(&text), 0, nullptr);
    std::string message = size != 0 && text != nullptr ? std::string(text, size) : std::string();
    if (text != nullptr) {
        LocalFree(text);
    }
    while (!message.empty() &&
           (message.back() == '\r' || message.back() == '\n' || message.back() == ' ')) {
        message.pop_back();
    }
    return message.empty() ? ("error " + std::to_string(code)) : message;
}

void ReleaseKeyboardBridge() {
    if (g_keyboard_view != nullptr) {
        UnmapViewOfFile(g_keyboard_view);
        g_keyboard_view = nullptr;
    }
    if (g_keyboard_map != nullptr) {
        CloseHandle(g_keyboard_map);
        g_keyboard_map = nullptr;
    }
    if (g_keyboard_event != nullptr) {
        CloseHandle(g_keyboard_event);
        g_keyboard_event = nullptr;
    }
    SetEnvironmentVariableW(Yinglong::SwkbdIpc::kMapEnvironment, nullptr);
    SetEnvironmentVariableW(Yinglong::SwkbdIpc::kResponseEventEnvironment, nullptr);
}

bool CreateKeyboardBridge() {
    ReleaseKeyboardBridge();
    static unsigned long sequence = 0;
    const std::wstring base = L"Local\\YinglongSwkbd-" +
                              std::to_wstring(GetCurrentProcessId()) + L"-" +
                              std::to_wstring(GetTickCount64()) + L"-" +
                              std::to_wstring(++sequence);
    const std::wstring map_name = base + L"-map";
    const std::wstring event_name = base + L"-event";

    g_keyboard_map = CreateFileMappingW(
        INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0,
        sizeof(Yinglong::SwkbdIpc::Shared), map_name.c_str());
    if (g_keyboard_map == nullptr) {
        HostFail("CreateFileMapping failed: " + LastSystemError());
        return false;
    }
    g_keyboard_view = MapViewOfFile(g_keyboard_map, FILE_MAP_ALL_ACCESS, 0, 0,
                                    sizeof(Yinglong::SwkbdIpc::Shared));
    if (g_keyboard_view == nullptr) {
        HostFail("MapViewOfFile failed: " + LastSystemError());
        ReleaseKeyboardBridge();
        return false;
    }
    std::memset(g_keyboard_view, 0, sizeof(Yinglong::SwkbdIpc::Shared));

    g_keyboard_event = CreateEventW(nullptr, FALSE, FALSE, event_name.c_str());
    if (g_keyboard_event == nullptr) {
        HostFail("CreateEvent failed: " + LastSystemError());
        ReleaseKeyboardBridge();
        return false;
    }

    SetEnvironmentVariableW(Yinglong::SwkbdIpc::kMapEnvironment, map_name.c_str());
    SetEnvironmentVariableW(Yinglong::SwkbdIpc::kResponseEventEnvironment,
                            event_name.c_str());
    return true;
}

std::string JsonEscape(const std::string& text) {
    std::string out;
    out.reserve(text.size() + 8);
    for (const char ch : text) {
        switch (ch) {
        case '"':
            out += "\\\"";
            break;
        case '\\':
            out += "\\\\";
            break;
        case '\n':
            out += "\\n";
            break;
        case '\r':
            out += "\\r";
            break;
        case '\t':
            out += "\\t";
            break;
        default:
            if (static_cast<unsigned char>(ch) < 0x20) {
                char buf[8];
                std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(ch) & 0xFF);
                out += buf;
            } else {
                out += ch;
            }
        }
    }
    return out;
}

std::wstring EdenDataDir() {
    // 婵犵數濮烽弫鍛婃叏閻戣棄鏋侀柟闂寸绾惧鏌ｉ幇顒佹儓缂佺姳鍗抽弻銈嗘叏閹邦兘鍋撻弴銏犲嚑闁割偀鎳囬崑鎾荤嵁閸喖濮庡┑鐐跺皺婵炩偓鐎规洘鍨块獮姗€宕滄担铏规殽婵犵數鍋為崹鎯版懌闂佺懓鍚嬮崝妤冩閹烘鍋愰柛鎰絻閹界敻姊洪崫鍕缂佸顫夋穱濠囨倻閼恒儲娅嗛梺鍛婃寙閸涱厾銈﹂梻鍌氬€烽懗鍓佸垝椤栨凹娼栧┑鐘宠壘閸屻劎鎲搁弮鍫濈畺婵☆垵娅ｉ弳锕傛煕閵夘垳鍒板ù婊堢畺閹嘲鈻庤箛鎿冧痪缂備讲鍋撻柍褜鍓欓埞鎴︽倷閼碱剚鍕鹃梺鍛婃⒐閸ㄦ寧淇婄€涙鐟归柍褜鍓欓悾鐑藉Ω瑜夐崑鎾斥槈濞呰鲸宀搁獮蹇撁洪鍛嫼闂侀潻瀵岄崣搴ㄦ倿閻愵剛绠鹃悗鐢殿焾閸樻挳鏌涢埡渚婅含鐎殿喗鎸虫慨鈧柨娑樺楠炴﹢鏌ｉ悢鍝ョ煂濠⒀勵殘閺侇噣鎮欓悜妯轰患闂佺粯鍨堕敃鈺佲枔娴犲鐓熼柟閭﹀墮缁狙勩亜閵壯冧槐闁哄瞼鍠栭、娑樷槈濞嗘ɑ顥堝┑鐘殿暯閸撴繈骞冮崒娑楃箚闁汇値鍨煎銊モ攽闄囩亸娆撳礂濡警娼栫紓浣诡焽閻熷綊鏌嶈閸撴瑩鈥﹂崶顏嶆▌闂佺偨鍎荤粻鎾崇暦婵傜唯闁靛／宥囧惞闂傚倷绀侀幖顐ゆ偖椤愶箑纾块柡灞诲劚绾惧鏌ｉ弬鍨倯闁绘挸绻橀弻娑㈩敃閿濆洨顓煎┑鈩冨絻缂嶅﹪寮婚敐澶婄閻庨潧鎲￠崳浼存⒑鐠団€虫灈缂傚秴锕獮鏍亹閹烘挸浠梺瑙勵問閸犳顢樻繝姘厽閹兼番鍊ゅ鎰版煙椤旇偐鍩ｇ€规洘娲栭悾鐑藉炊椤垶缍楅梻浣告贡閸庛倝銆冮崨顖滀笉闁靛鍎嶈ぐ鎺撴櫜闁割偒鍋呯紞鍫ユ⒑缂佹绠栭柤瑙勫礃閻忓啴姊虹紒姗堣€挎繛浣冲嫮顩烽柨鏇炲€归悡鐔兼煟閺囩偛鈧鎮鹃崹顐闁绘劕寮堕ˉ銏⑩偓娈垮櫘閸ｏ絽鐣烽悡搴樻斀闁归偊鍘剧粔閬嶆⒒閸屾瑧鍔嶉柡瀣偢瀵彃鈽夐姀鐘电崶濠殿喗顭堝▔娑㈡偪椤曗偓閺屽秷顧侀柛鎾跺枎椤繑绻濆顒傦紲濠电偛妫欑敮鎺楀储閳ユ剚娓婚柕鍫濆暙閻忊晠鏌ㄩ弴銊ら偗闁靛棔绀侀～婵堟崉閸濆嫬鏁ゆ俊鐐€栭幐楣冨磻閻斿吋鍋橀柕澶堝劗閺€鑺ャ亜閺冣偓閺嬬粯绗熷☉銏＄厱閹兼惌鍠曠花濠氭偂閵堝棎浜滈煫鍥ㄦ尭椤忣偅銇勯弬鎸庮棦闁哄矉缍€缁犳盯寮撮悙鏉挎憢婵＄偑鍊栭弻銊╂晝閵堝棙娅忔繝寰锋澘鈧洟骞婅箛娑樼厱闁硅揪闄勯悡鏇熺節闂堟稒顥滄い蹇ｄ簽閳ь剛鎳撻幉锛勬崲閸儱钃熸繛鎴欏灪閸嬫劙鏌＄仦璇插姎鐎殿喕鍗冲铏规嫚閳ュ磭浠у┑鐐存綑濞差厽淇婇悽绋跨疀闁哄娉曢濠囨⒑鐟欏嫬绀冩繛澶嬬洴閻涱噣宕奸妷锔规嫽婵炶揪绲介幉锛勬嫻閿熺姵鐓曢幖瀛樼☉閳ь剚绻堥悰顕€骞囬悧鍫濇闂侀潧鐗嗗Λ顓㈠磻閵娾晜鈷戦柤娴嬫杹閹凤繝鏌涢幘鏉戝摵鐎规洑鍗抽獮鍥偋閸垹骞愬┑鐘灱濞夋盯鏁冮敂鐣岊浄闁靛繈鍊栭悡鍐喐濠婂牆绀堟繛鍡樻尨閳ь剨绠戦悾锟犳焽閿曗偓濞堛劌顪冮妶鍡楀Ё閻庨潧鐭傚顐も偓锝庡枟閻撳啰鎲稿鍫濈婵炲棙鎸婚崑鈺冣偓鐟板閸嬪﹤顭囬妸鈺傜厓鐟滄粓宕滈悢鐓幬ュ〒姘ｅ亾鐎殿噮鍣ｅ畷鐓庘攽閸℃瑧宕哄┑锛勫亼閸婃牠鎮уΔ鍐ㄥ灊鐎光偓閸曨剙鈧嘲鈹戦悩鍙夊闁抽攱鍨块弻銈嗘叏閹邦兘鍋撻弴銏犲嚑闁瑰濮风壕鍏笺亜閺冨倸甯舵い鎺嬪灲閺岋繝宕ㄩ悧鍫€愰柧缁樼墵閺屽秷顧侀柛鎾寸洴瀹曪綁宕ㄧ€涙ǚ鎷洪梺鑽ゅ枛閸嬪﹪宕甸悢灏佹斀妞ゆ洍鍋撴い銉︽尵閸掓帗绻濆顒傜潉闂佸壊鍋嗛崰鎾诲储閸楃偐鏀介柣鎰綑閻忥附銇勯鐐村枠妤犵偞顨婇幃鈺冪磼濡厧骞?yinglong\...
    wchar_t override_path[MAX_PATH * 2]{};
    size_t override_length = 0;
    if (_wgetenv_s(&override_length, override_path, MAX_PATH * 2, L"YINGLONG_ENGINE_DIR") == 0 &&
        override_length > 0) {
        return override_path;
    }

    wchar_t buffer[MAX_PATH * 2]{};
    size_t length = 0;
    if (_wgetenv_s(&length, buffer, MAX_PATH * 2, L"APPDATA") != 0 || length == 0) {
        return {};
    }
    return std::wstring(buffer) + L"\\eden";
}

// Reject names that are not valid UTF-8 (for example mojibake directories
// created by tools using the system code page); they break the wide-path
// conversion used by the rest of the host.
bool IsValidUtf8(const std::string& text) {
    size_t i = 0;
    while (i < text.size()) {
        const unsigned char ch = static_cast<unsigned char>(text[i]);
        size_t extra = 0;
        if (ch < 0x80) {
            extra = 0;
        } else if ((ch & 0xE0) == 0xC0) {
            extra = 1;
        } else if ((ch & 0xF0) == 0xE0) {
            extra = 2;
        } else if ((ch & 0xF8) == 0xF0) {
            extra = 3;
        } else {
            return false;
        }
        if (i + extra >= text.size()) {
            return false;
        }
        for (size_t k = 1; k <= extra; ++k) {
            if ((static_cast<unsigned char>(text[i + k]) & 0xC0) != 0x80) {
                return false;
            }
        }
        i += extra + 1;
    }
    return true;
}
std::string LowerAscii(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(),
                   [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
    return text;
}

// ------------------------------------------------------------ window lookup

struct WindowSearch {
    DWORD pid;
    HWND found;
};

BOOL CALLBACK FindEngineWindowProc(HWND hwnd, LPARAM lparam) {
    auto* search = reinterpret_cast<WindowSearch*>(lparam);

    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != search->pid || !IsWindowVisible(hwnd)) {
        return TRUE;
    }
    if (GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) {
        return TRUE;
    }

    RECT rect{};
    if (!GetClientRect(hwnd, &rect) || rect.right <= 0 || rect.bottom <= 0) {
        return TRUE;
    }

    search->found = hwnd;
    return FALSE;
}

BOOL CALLBACK FindChildWindowProc(HWND hwnd, LPARAM lparam) {
    auto* search = reinterpret_cast<WindowSearch*>(lparam);
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != search->pid || !IsWindowVisible(hwnd)) {
        return TRUE;
    }
    RECT rect{};
    if (!GetClientRect(hwnd, &rect) || rect.right <= 0 || rect.bottom <= 0) {
        return TRUE;
    }
    search->found = hwnd;
    return FALSE;
}

HWND FindEngineChildWindow(DWORD pid) {
    WindowSearch search{pid, nullptr};
    if (g_parent != nullptr) {
        EnumChildWindows(g_parent, FindChildWindowProc, reinterpret_cast<LPARAM>(&search));
    }
    return search.found;
}

HWND WaitForEngineWindow(DWORD pid, int timeout_ms) {
    const ULONGLONG deadline = GetTickCount64() + static_cast<ULONGLONG>(timeout_ms);
    for (;;) {
        WindowSearch search{pid, nullptr};
        EnumWindows(FindEngineWindowProc, reinterpret_cast<LPARAM>(&search));
        if (search.found == nullptr) {
            search.found = FindEngineChildWindow(pid);
        }
        if (search.found != nullptr) {
            return search.found;
        }
        if (g_process != nullptr && WaitForSingleObject(g_process, 0) == WAIT_OBJECT_0) {
            return nullptr;
        }
        if (GetTickCount64() >= deadline) {
            return nullptr;
        }
        Sleep(50);
    }
}

struct OwnWindowSearch {
    DWORD pid;
    DWORD best_area;
    HWND found;
};

BOOL CALLBACK FindOwnWindowProc(HWND hwnd, LPARAM lparam) {
    auto* search = reinterpret_cast<OwnWindowSearch*>(lparam);
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != search->pid || !IsWindowVisible(hwnd) || GetParent(hwnd) != nullptr) {
        return TRUE;
    }
    if (GetWindowLongPtrW(hwnd, GWL_EXSTYLE) & WS_EX_TOOLWINDOW) {
        return TRUE;
    }
    RECT rect{};
    if (!GetWindowRect(hwnd, &rect)) {
        return TRUE;
    }
    const DWORD area = static_cast<DWORD>(std::max<LONG>(0, rect.right - rect.left) *
                                          std::max<LONG>(0, rect.bottom - rect.top));
    if (area > search->best_area) {
        search->best_area = area;
        search->found = hwnd;
    }
    return TRUE;
}

// The top-level window of the process that loaded this DLL (our Flutter window).
EDEN_EXPORT uint64_t eden_own_window(void) {
    OwnWindowSearch search{GetCurrentProcessId(), 0, nullptr};
    EnumWindows(FindOwnWindowProc, reinterpret_cast<LPARAM>(&search));
    return static_cast<uint64_t>(reinterpret_cast<uintptr_t>(search.found));
}

bool EmbedWindow(HWND hwnd) {
    if (g_parent == nullptr || !IsWindow(g_parent)) {
        return false;
    }
    if (GetParent(hwnd) != g_parent) {
        ShowWindow(hwnd, SW_HIDE);

        LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
        style &= ~static_cast<LONG_PTR>(WS_POPUP | WS_CAPTION | WS_THICKFRAME | WS_SYSMENU |
                                         WS_MINIMIZEBOX | WS_MAXIMIZEBOX);
        style |= WS_CHILD | WS_VISIBLE;
        SetWindowLongPtrW(hwnd, GWL_STYLE, style);

        SetParent(hwnd, g_parent);
        if (GetParent(hwnd) != g_parent) {
            return false;
        }
    }

    const int width = std::max<int>(1, g_rect.right - g_rect.left);
    const int height = std::max<int>(1, g_rect.bottom - g_rect.top);
    SetWindowPos(hwnd, nullptr, g_rect.left, g_rect.top, width, height,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED | SWP_SHOWWINDOW);

    SetFocus(hwnd);
    g_child = hwnd;
    g_embedded = true;
    return true;
}

// --------------------------------------------------------------- processes

void ReleaseChild() {
    g_child = nullptr;
    g_embedded = false;
}

void ReleaseProcess() {
    if (g_process != nullptr) {
        CloseHandle(g_process);
        g_process = nullptr;
    }
    g_paused = false;
    g_pause_native = false;
    g_pid = 0;
    ReleaseKeyboardBridge();
}

using NtProcessControlFn = LONG(NTAPI*)(HANDLE);

NtProcessControlFn ResolveNtProcessControl(const char* name) {
    static HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
    if (ntdll == nullptr) {
        return nullptr;
    }
    return reinterpret_cast<NtProcessControlFn>(GetProcAddress(ntdll, name));
}

std::string ProcessControlError(const char* name, LONG status) {
    char code[16]{};
    std::snprintf(code, sizeof(code), "%08lX", static_cast<unsigned long>(status));
    return std::string{name} + " failed: 0x" + code;
}

bool SetEnginePaused(bool paused) {
    if (g_process == nullptr) {
        HostFail("game is not running");
        return false;
    }
    if (g_paused == paused) {
        return true;
    }

    auto* shared = g_keyboard_view != nullptr
                       ? static_cast<Yinglong::SwkbdIpc::Shared*>(g_keyboard_view)
                       : nullptr;

    // Prefer the engine's native pause over suspending the whole process; OS
    // suspension can leave timing and device threads unable to resume after a
    // long pause.
    if (paused) {
        if (shared != nullptr &&
            InterlockedCompareExchange(&shared->pause_supported, 0, 0) != 0) {
            InterlockedExchange(&shared->pause_request, 1);
            g_paused = true;
            g_pause_native = true;
            return true;
        }
    } else if (g_pause_native) {
        if (shared == nullptr) {
            HostFail("native pause bridge is unavailable");
            return false;
        }
        InterlockedExchange(&shared->pause_request, 0);
        g_paused = false;
        g_pause_native = false;
        return true;
    }

    const char* name = paused ? "NtSuspendProcess" : "NtResumeProcess";
    const auto control = ResolveNtProcessControl(name);
    if (control == nullptr) {
        HostFail(std::string{name} + " is unavailable");
        return false;
    }
    const LONG status = control(g_process);
    if (status < 0) {
        HostFail(ProcessControlError(name, status));
        return false;
    }
    g_paused = paused;
    g_pause_native = false;
    return true;
}

void ResumeEngineForShutdown() {
    if (g_process == nullptr || !g_paused) {
        return;
    }
    if (g_pause_native) {
        if (g_keyboard_view != nullptr) {
            auto* shared = static_cast<Yinglong::SwkbdIpc::Shared*>(g_keyboard_view);
            InterlockedExchange(&shared->pause_request, 0);
            for (int i = 0; i < 250; ++i) {
                MemoryBarrier();
                if (InterlockedCompareExchange(&shared->pause_ack, 0, 0) == 0) {
                    break;
                }
                Sleep(2);
            }
        }
    } else if (const auto resume = ResolveNtProcessControl("NtResumeProcess")) {
        (void)resume(g_process);
    }
    g_paused = false;
    g_pause_native = false;
}

void RunHiddenCommand(const std::wstring& command) {
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    startup.dwFlags = STARTF_USESHOWWINDOW;
    startup.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION info{};
    std::vector<wchar_t> buffer(command.begin(), command.end());
    buffer.push_back(L'\0');
    if (CreateProcessW(nullptr, buffer.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr,
                       nullptr, &startup, &info)) {
        WaitForSingleObject(info.hProcess, 5000);
        CloseHandle(info.hThread);
        CloseHandle(info.hProcess);
    }
}

// Each frontend profile gets its own save tree. The engine always writes to
// nand/user/save, so that path is a junction pointing at profiles/<id>/save.
void SwitchSaveProfile() {
    if (g_profile.empty()) {
        return;
    }
    std::error_code ec;
    const fs::path data = fs::path(EdenDataDir());
    if (data.empty()) {
        return;
    }
    const fs::path save_root = data / L"nand" / L"user" / L"save";
    const fs::path profile_save = data / L"profiles" / g_profile / L"save";
    fs::create_directories(profile_save, ec);

    std::error_code probe;
    if (fs::exists(save_root, probe)) {
        const DWORD attrs = GetFileAttributesW(save_root.c_str());
        const bool is_link =
            attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
        if (!is_link) {
            // Real save directory: adopt its contents into this profile first.
            std::error_code move_error;
            fs::create_directories(profile_save, move_error);
            for (fs::directory_iterator it(save_root, move_error), end;
                 !move_error && it != end; it.increment(move_error)) {
                const fs::path dest = profile_save / it->path().filename();
                std::error_code dest_error;
                if (fs::exists(dest, dest_error)) {
                    continue;
                }
                std::error_code rename_error;
                fs::rename(it->path(), dest, rename_error);
                if (rename_error) {
                    std::error_code copy_error;
                    fs::copy(it->path(), dest,
                             fs::copy_options::recursive | fs::copy_options::overwrite_existing,
                             copy_error);
                    fs::remove_all(it->path(), copy_error);
                }
            }
            std::error_code remove_error;
            fs::remove(save_root, remove_error);
        } else {
            std::error_code remove_error;
            fs::remove(save_root, remove_error);
        }
    }
    std::error_code parent_error;
    fs::create_directories(save_root.parent_path(), parent_error);
    RunHiddenCommand(L"cmd /c mklink /J \"" + save_root.wstring() + L"\" \"" +
                     profile_save.wstring() + L"\"");
}
bool SpawnEngine(const std::wstring& game) {
    {
        std::error_code layout_error;
        const fs::path user = fs::path(EdenDataDir());
        for (const wchar_t* name : {L"cache\\shader", L"config", L"keys", L"load", L"log",
                                    L"nand", L"sdmc", L"tas", L"dump", L"play_time",
                                    L"post_preset", L"post_shader", L"screenshots", L"icons",
                                    L"lossless", L"amiibo", L"crash_dumps"}) {
            fs::create_directories(user / name, layout_error);
        }
    }
    if (g_engine.empty()) {
        HostFail("engine executable is not configured");
        return false;
    }

    std::wstring command = L"\"" + g_engine + L"\"";
    if (!g_config.empty()) {
        command += L" -c \"" + g_config + L"\"";
    }
    if (!game.empty()) {
        command += L" -g \"" + game + L"\"";
    }
    for (const auto& update : g_updates) {
        command += L" --update \"" + update + L"\"";
    }
    for (const auto& dlc : g_dlcs) {
        command += L" --dlc \"" + dlc + L"\"";
    }

    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION info{};

    SwitchSaveProfile();

    std::vector<wchar_t> mutable_command(command.begin(), command.end());
    mutable_command.push_back(L'\0');

    if (g_parent != nullptr) {
        wchar_t parent_text[32]{};
        std::swprintf(parent_text, 32, L"%llX",
                      static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(g_parent)));
        SetEnvironmentVariableW(L"YINGLONG_PARENT_HWND", parent_text);
        const fs::path cheat_dir = fs::path(EdenDataDir()) / L"cheat_state";
        std::error_code cheat_ec;
        if (!cheat_dir.empty()) {
            fs::create_directories(cheat_dir, cheat_ec);
            const std::wstring stem = g_launch_title.empty() ? L"default" : g_launch_title;
            SetEnvironmentVariableW(L"YINGLONG_CHEAT_CTRL",
                                    (cheat_dir / (stem + L".ctrl")).c_str());
        }
    }

    if (!CreateKeyboardBridge()) {
        return false;
    }

    const std::wstring working_dir = fs::path(g_engine).parent_path().wstring();
    const BOOL created = CreateProcessW(
        nullptr, mutable_command.data(), nullptr, nullptr, FALSE, CREATE_UNICODE_ENVIRONMENT,
        nullptr, working_dir.empty() ? nullptr : working_dir.c_str(), &startup, &info);
    const std::string spawn_error = created ? std::string{} : LastSystemError();
    SetEnvironmentVariableW(Yinglong::SwkbdIpc::kMapEnvironment, nullptr);
    SetEnvironmentVariableW(Yinglong::SwkbdIpc::kResponseEventEnvironment, nullptr);
    if (!created) {
        HostFail("CreateProcess failed: " + spawn_error);
        ReleaseKeyboardBridge();
        return false;
    }

    CloseHandle(info.hThread);
    g_process = info.hProcess;
    g_pid = info.dwProcessId;
    return true;
}

void KillEngine() {
    ResumeEngineForShutdown();
    if (g_process != nullptr) {
        if (WaitForSingleObject(g_process, 5000) == WAIT_TIMEOUT) {
            TerminateProcess(g_process, 0);
            WaitForSingleObject(g_process, 2000);
        }
    }
    ReleaseProcess();
    ReleaseChild();
}

bool ProcessAlive() {
    if (g_process == nullptr) {
        return false;
    }
    DWORD code = 0;
    if (!GetExitCodeProcess(g_process, &code)) {
        return false;
    }
    if (code != STILL_ACTIVE) {
        ReleaseProcess();
        ReleaseChild();
        return false;
    }
    return true;
}

// ---------------------------------------------------------------- metadata

const std::regex& TitleIdRegex() {
    static const std::regex pattern(R"((0100[0-9A-Fa-f]{12}))");
    return pattern;
}

std::string CleanDisplayName(const std::string& stem) {
    std::string name = stem;
    for (;;) {
        const size_t open = name.find('[');
        if (open == std::string::npos) {
            break;
        }
        const size_t close = name.find(']', open);
        if (close == std::string::npos) {
            break;
        }
        name.erase(open, close - open + 1);
    }
    while (!name.empty() && (name.back() == ' ' || name.back() == '-' || name.back() == '_')) {
        name.pop_back();
    }
    return name.empty() ? stem : name;
}

std::string PseudoTitleId(const std::string& stem) {
    uint32_t hash = 2166136261u;
    for (const unsigned char ch : stem) {
        hash ^= ch;
        hash *= 16777619u;
    }
    char buffer[16];
    std::snprintf(buffer, sizeof(buffer), "U%08X", hash);
    return buffer;
}

std::string DetectKind(const std::string& stem, const std::string& parent) {
    const std::string lower = LowerAscii(stem);
    const std::string folder = LowerAscii(parent);
    const auto has = [](const std::string& text, const char* needle) {
        return text.find(needle) != std::string::npos;
    };
    if (has(lower, "update") || has(lower, "upd") || has(lower, "\xE6\x9B\xB4\xE6\x96\xB0") || has(folder, "upd-") ||
        has(folder, "update")) {
        return "update";
    }
    if (has(lower, "dlc") || has(folder, "dlc-")) {
        return "dlc";
    }
    return "base";
}

uint32_t ParseVersion(const std::string& stem) {
    uint32_t result = 0;
    size_t search = 0;
    for (;;) {
        const size_t marker = stem.find("[v", search);
        if (marker == std::string::npos) {
            break;
        }
        size_t index = marker + 2;
        uint64_t value = 0;
        bool valid = true;
        while (index < stem.size() && stem[index] != ']') {
            const char ch = stem[index];
            if (ch < '0' || ch > '9') {
                valid = false;
                break;
            }
            value = value * 10 + static_cast<uint64_t>(ch - '0');
            if (value > 0xFFFFFFFFull) {
                valid = false;
                break;
            }
            ++index;
        }
        if (valid && index < stem.size() && stem[index] == ']' && index > marker + 2) {
            result = static_cast<uint32_t>(value);
        }
        search = marker + 2;
    }
    return result;
}

// Update = base + 0x800, DLC = base + 0x1000; mask the low 13 bits.
std::string BaseTitleId(std::string title_id) {
    if (title_id.size() != 16) {
        return title_id;
    }
    const unsigned long long value = std::strtoull(title_id.c_str(), nullptr, 16) & ~0x1FFFull;
    char buffer[17];
    std::snprintf(buffer, sizeof(buffer), "%016llX", value);
    return buffer;
}

std::string TypeToString(VkPhysicalDeviceType type) {
    switch (type) {
    case VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU:
        return "DISCRETE";
    case VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU:
        return "INTEGRATED";
    case VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU:
        return "VIRTUAL";
    case VK_PHYSICAL_DEVICE_TYPE_CPU:
        return "CPU";
    default:
        return "OTHER";
    }
}
// ------------------------------------------------------------- file import

void CollectByExtension(const fs::path& root, const std::vector<std::string>& extensions,
                        int depth, std::vector<fs::path>& out) {
    std::error_code ec;
    for (fs::directory_iterator it(root, ec), end; it != end; it.increment(ec)) {
        if (ec) {
            ec.clear();
            continue;
        }
        if (it->is_directory(ec)) {
            if (depth > 0) {
                CollectByExtension(it->path(), extensions, depth - 1, out);
            }
            continue;
        }
        if (!it->is_regular_file(ec)) {
            continue;
        }
        std::string extension = it->path().extension().string();
        std::transform(extension.begin(), extension.end(), extension.begin(),
                       [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
        for (const auto& candidate : extensions) {
            if (extension == candidate) {
                out.push_back(it->path());
                break;
            }
        }
    }
}

bool IsSameFile(const fs::path& left, const fs::path& right) {
    std::error_code ec;
    return fs::equivalent(left, right, ec) && !ec;
}

// ------------------------------------------------------------------ XInput

struct XInputState {
    uint32_t packet;
    uint16_t buttons;
    uint8_t left_trigger;
    uint8_t right_trigger;
    int16_t thumb_lx;
    int16_t thumb_ly;
    int16_t thumb_rx;
    int16_t thumb_ry;
};

using XInputGetStateFn = uint32_t(__stdcall*)(uint32_t, XInputState*);

XInputGetStateFn ResolveXInput() {
    static const XInputGetStateFn resolved = []() -> XInputGetStateFn {
        for (const wchar_t* name : {L"xinput1_4.dll", L"xinput1_3.dll", L"xinput9_1_0.dll"}) {
            const HMODULE module = LoadLibraryW(name);
            if (module == nullptr) {
                continue;
            }
            const auto proc =
                reinterpret_cast<XInputGetStateFn>(GetProcAddress(module, "XInputGetState"));
            if (proc != nullptr) {
                return proc;
            }
        }
        return nullptr;
    }();
    return resolved;
}

} // namespace

// ------------------------------------------------------------------- ABI

EDEN_EXPORT const char* eden_ffi_version(void) {
    return EDEN_HOST_VERSION;
}

EDEN_EXPORT int32_t eden_set_parent(uint64_t hwnd) {
    std::lock_guard lock{g_mutex};
    g_parent = reinterpret_cast<HWND>(static_cast<uintptr_t>(hwnd));
    return 0;
}

EDEN_EXPORT int32_t eden_set_launch_title(const char* title_id) {
    std::lock_guard lock{g_mutex};
    g_launch_title = Utf8ToWide(title_id == nullptr ? "" : title_id);
    return 0;
}

EDEN_EXPORT char* eden_read_cheat_state(const char* title_id) {
    std::lock_guard lock{g_mutex};
    const fs::path path = fs::path(EdenDataDir()) / L"cheat_state" /
                          (Utf8ToWide(title_id == nullptr ? "" : title_id) + L".ctrl");
    std::ifstream input(path, std::ios::binary);
    if (!input) {
        return Duplicate("");
    }
    std::string content((std::istreambuf_iterator<char>(input)),
                        std::istreambuf_iterator<char>());
    return Duplicate(content);
}

EDEN_EXPORT int32_t eden_write_cheat_state(const char* title_id, const char* content) {
    std::lock_guard lock{g_mutex};
    const fs::path dir = fs::path(EdenDataDir()) / L"cheat_state";
    std::error_code ec;
    fs::create_directories(dir, ec);
    const std::wstring name = Utf8ToWide(title_id == nullptr ? "" : title_id) + L".ctrl";
    std::ofstream out(dir / name, std::ios::binary | std::ios::trunc);
    if (!out) return -1;
    out << (content == nullptr ? "" : content);
    return 0;
}

EDEN_EXPORT int32_t eden_set_profile(const char* profile_id) {
    std::lock_guard lock{g_mutex};
    g_profile = Utf8ToWide(profile_id);
    return 0;
}

EDEN_EXPORT int32_t eden_set_launch_title(const char* title_id);
EDEN_EXPORT int32_t eden_write_cheat_state(const char* title_id, const char* content);

EDEN_EXPORT int32_t eden_set_engine(const char* exe_path, const char* config_path) {
    std::lock_guard lock{g_mutex};
    g_engine = Utf8ToWide(exe_path);
    g_config = Utf8ToWide(config_path);

    if (!g_engine.empty() && !fs::exists(fs::path(g_engine))) {
        HostFail("engine executable not found: " + WideToUtf8(g_engine));
        return -1;
    }
    if (!g_config.empty() && !fs::exists(fs::path(g_config))) {
        g_config.clear();
    }
    return 0;
}

// Dump NACP metadata into a JSON file for the frontend.
// Install a LayeredFS patch: copy `source` into sdmc/atmosphere/contents/<title_id>.
// Cheats currently registered inside the running emulator (JSON array).
EDEN_EXPORT char* eden_runtime_cheats(void) {
    std::lock_guard lock{g_mutex};
    const std::wstring stem = g_launch_title.empty() ? L"default" : g_launch_title;
    const fs::path path = fs::path(EdenDataDir()) / L"cheat_state" / (stem + L".json");
    std::ifstream input(path, std::ios::binary);
    if (!input) {
        return Duplicate("[]");
    }
    std::string content((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>());
    if (content.empty()) {
        content = "[]";
    }
    return Duplicate(content);
}

// Toggle one runtime cheat: writes "id=0/1" into the engine control file.
EDEN_EXPORT int32_t eden_set_runtime_cheat(uint32_t id, int32_t enabled) {
    std::lock_guard lock{g_mutex};
    const fs::path path = fs::path(EdenDataDir()) / L"cheat_control.txt";
    std::map<uint32_t, bool> states;
    {
        std::ifstream input(path);
        std::string line;
        while (std::getline(input, line)) {
            const auto eq = line.find('=');
            if (eq == std::string::npos) {
                continue;
            }
            try {
                states[static_cast<uint32_t>(std::stoul(line.substr(0, eq)))] =
                    line.substr(eq + 1).find('1') != std::string::npos;
            } catch (...) {
            }
        }
    }
    states[id] = enabled != 0;
    std::ofstream output(path, std::ios::trunc);
    if (!output) {
        return -1;
    }
    for (const auto& [cheat_id, value] : states) {
        output << cheat_id << '=' << (value ? 1 : 0) << '\n';
    }
    return 0;
}
// List installed LayeredFS/cheat packages for one title.
EDEN_EXPORT char* eden_list_mods(const char* title_id) {
    std::lock_guard lock{g_mutex};
    const fs::path root = fs::path(EdenDataDir()) / L"sdmc" / L"atmosphere" / L"contents" /
                          Utf8ToWide(title_id == nullptr ? "" : title_id);
    std::string out = "{\"mods\":[";
    size_t count = 0;

    std::error_code dir_error;
    fs::directory_iterator it(root, dir_error);
    const fs::directory_iterator dir_end;
    for (; !dir_error && it != dir_end; it.increment(dir_error)) {
        std::error_code entry_error;
        const bool is_dir = it->is_directory(entry_error);
        if (!is_dir) {
            continue;
        }
        std::string name;
        try {
            name = WideToUtf8(it->path().filename().wstring());
        } catch (...) {
            continue;
        }
        if (!IsValidUtf8(name)) {
            continue;
        }
        const bool is_cheat_dir = LowerAscii(name) == "cheats";
        std::error_code probe_error;
        const bool romfs = fs::is_directory(it->path() / L"romfs", probe_error);
        probe_error.clear();
        const bool exefs = fs::is_directory(it->path() / L"exefs", probe_error);
        probe_error.clear();
        const bool cheats = is_cheat_dir || fs::is_directory(it->path() / L"cheats", probe_error);

        size_t files = 0;
        std::error_code count_error;
        for (fs::recursive_directory_iterator fit(it->path(), count_error), fend; !count_error &&
             fit != fend; fit.increment(count_error)) {
            std::error_code file_error;
            if (fit->is_regular_file(file_error)) {
                ++files;
            }
        }

        std::string cheat_files;
        size_t cheat_file_count = 0;
        std::string cheat_dir_text;
        if (cheats) {
            const fs::path cheat_dir = is_cheat_dir ? it->path() : it->path() / L"cheats";
            cheat_dir_text = WideToUtf8(cheat_dir.wstring());
            std::error_code cheat_error;
            fs::directory_iterator cit(cheat_dir, cheat_error);
            const fs::directory_iterator cend;
            for (; !cheat_error && cit != cend; cit.increment(cheat_error)) {
                std::error_code file_error;
                if (!cit->is_regular_file(file_error)) {
                    continue;
                }
                const std::string file_name = cit->path().filename().string();
                if (!IsValidUtf8(file_name)) {
                    continue;
                }
                if (file_name.size() <= 4 ||
                    file_name.compare(file_name.size() - 4, 4, ".txt") != 0) {
                    continue;
                }
                if (cheat_file_count++ > 0) {
                    cheat_files += ',';
                }
                cheat_files += "\"" + JsonEscape(file_name) + "\"";
            }
        }
        if (count++ > 0) {
            out += ',';
        }
        out += "{\"name\":\"" + JsonEscape(name) + "\",\"files\":" + std::to_string(files) +
               ",\"romfs\":" + (romfs ? "true" : "false") +
               ",\"exefs\":" + (exefs ? "true" : "false") +
               ",\"cheats\":" + (cheats ? "true" : "false") + ",\"cheat_dir\":\"" +
                   JsonEscape(cheat_dir_text) + "\",\"cheat_files\":[" + cheat_files + "]}";
    }

    out += "]}";
    return Duplicate(out);
}
EDEN_EXPORT int32_t eden_apply_cheats(const char* title_id, const char* disabled) {
    std::lock_guard lock{g_mutex};
    if (title_id == nullptr) {
        return -1;
    }
    std::set<std::pair<std::string, size_t>> skip;
    if (disabled != nullptr) {
        std::string text = disabled;
        size_t start = 0;
        while (start <= text.size()) {
            const size_t end = text.find('\n', start);
            std::string line = text.substr(start, end == std::string::npos ? std::string::npos
                                                                           : end - start);
            if (!line.empty()) {
                const size_t bar = line.rfind('|');
                if (bar != std::string::npos) {
                    try {
                        std::string entry_file = line.substr(0, bar);
                        if (entry_file.size() > 4 &&
                            entry_file.compare(entry_file.size() - 4, 4, ".txt") == 0) {
                            entry_file = entry_file.substr(0, entry_file.size() - 4);
                        }
                        skip.emplace(entry_file, std::stoul(line.substr(bar + 1)));
                    } catch (...) {
                    }
                }
            }
            if (end == std::string::npos) {
                break;
            }
            start = end + 1;
        }
    }

    const fs::path cheat_dir = fs::path(EdenDataDir()) / L"sdmc" / L"atmosphere" / L"contents" /
                               Utf8ToWide(title_id) / L"cheats";
    std::error_code ec;
    if (!fs::is_directory(cheat_dir, ec)) {
        return 0;
    }
    int rewritten = 0;
    for (fs::directory_iterator it(cheat_dir, ec), end; it != end; it.increment(ec)) {
        if (ec) {
            break;
        }
        if (!it->is_regular_file(ec)) {
            continue;
        }
        std::string file_name = it->path().filename().string();
        if (file_name.size() <= 4 || file_name.compare(file_name.size() - 4, 4, ".txt") != 0) {
            continue;
        }
        file_name = file_name.substr(0, file_name.size() - 4);
        const fs::path backup = fs::path(it->path().wstring() + L".orig");
        if (!fs::exists(backup, ec)) {
            std::error_code backup_error;
            fs::copy_file(it->path(), backup, fs::copy_options::overwrite_existing, backup_error);
        }
        std::ifstream input(fs::exists(backup, ec) ? backup : it->path());
        std::ofstream output(cheat_dir / (file_name + ".txt"), std::ios::binary);
        if (!output) {
            continue;
        }
        std::string line;
        size_t index = 0;
        int current = -1;  // -1: header lines before the first block
        while (std::getline(input, line)) {
            const auto first = line.find_first_not_of(" \t\r\n");
            const bool is_block = first != std::string::npos && line[first] == '[' &&
                                  line[line.find_last_not_of(" \t\r\n")] == ']';
            if (is_block) {
                current = static_cast<int>(index++);
            }
            const bool keep = current < 0 || skip.find({file_name, size_t(current)}) == skip.end();
            if (keep) {
                output << line << '\n';
            }
        }
        ++rewritten;
    }
    return rewritten;
}


EDEN_EXPORT int32_t eden_remove_mod(const char* title_id, const char* name) {
    std::lock_guard lock{g_mutex};
    if (title_id == nullptr || name == nullptr) {
        return -1;
    }
    const fs::path target = fs::path(EdenDataDir()) / L"sdmc" / L"atmosphere" / L"contents" /
                            Utf8ToWide(title_id) / Utf8ToWide(name);
    std::error_code ec;
    if (!fs::is_directory(target, ec)) {
        return 0;
    }
    fs::remove_all(target, ec);
    return ec ? -1 : 1;
}
uint64_t HashDirectory(const fs::path& root) {
    std::vector<fs::path> files;
    std::error_code ec;
    for (fs::recursive_directory_iterator it(root, ec), end; !ec && it != end;
         it.increment(ec)) {
        if (it->is_regular_file(ec)) {
            const std::string file_name = it->path().filename().string();
            if (file_name.size() > 5 &&
                file_name.compare(file_name.size() - 5, 5, ".orig") == 0) {
                continue;
            }
            files.push_back(it->path());
        }
    }
    std::sort(files.begin(), files.end());
    uint64_t hash = 1469598103934665603ull;
    for (const auto& file : files) {
        std::error_code rel_error;
        const std::string relative = WideToUtf8(fs::relative(file, root, rel_error).wstring());
        for (const char ch : relative) {
            hash ^= static_cast<unsigned char>(ch);
            hash *= 1099511628211ull;
        }
        std::ifstream input(file, std::ios::binary);
        std::error_code size_error;
        const auto size = fs::file_size(file, size_error);
        hash ^= size_error ? 0 : static_cast<uint64_t>(size);
        hash *= 1099511628211ull;
        if (!size_error && size <= 8 * 1024 * 1024) {
            char buffer[8192];
            while (input) {
                input.read(buffer, sizeof(buffer));
                const std::streamsize read = input.gcount();
                for (std::streamsize i = 0; i < read; ++i) {
                    hash ^= static_cast<unsigned char>(buffer[i]);
                    hash *= 1099511628211ull;
                }
            }
        }
    }
    return hash;
}
uint64_t FnvMix(uint64_t hash, const std::string& text) {
    for (const char ch : text) {
        hash ^= static_cast<unsigned char>(ch);
        hash *= 1099511628211ull;
    }
    return hash;
}

// Cheat-only packages are compared by their .txt contents, ignoring how the
// files are nested and ignoring the .orig backup copies.
uint64_t PackageKey(const fs::path& dir) {
    std::error_code ec;
    const bool has_mod = fs::is_directory(dir / L"romfs", ec) ||
                         fs::is_directory(dir / L"exefs", ec);
    if (has_mod) {
        return HashDirectory(dir);
    }
    std::vector<std::string> contents;
    std::error_code walk_error;
    for (fs::recursive_directory_iterator it(dir, walk_error), end;
         !walk_error && it != end; it.increment(walk_error)) {
        std::error_code file_error;
        if (!it->is_regular_file(file_error)) {
            continue;
        }
        const std::string file_name = it->path().filename().string();
        if (file_name.size() <= 4 ||
            file_name.compare(file_name.size() - 4, 4, ".txt") != 0) {
            continue;
        }
        std::ifstream input(it->path(), std::ios::binary);
        std::string blob((std::istreambuf_iterator<char>(input)),
                         std::istreambuf_iterator<char>());
        contents.push_back(std::move(blob));
    }
    if (contents.empty()) {
        return HashDirectory(dir);
    }
    std::sort(contents.begin(), contents.end());
    uint64_t hash = 1469598103934665603ull;
    for (const auto& blob : contents) {
        hash = FnvMix(hash, blob);
        hash *= 1099511628211ull;
    }
    return hash;
}
EDEN_EXPORT int32_t eden_install_mod(const char* title_id, const char* source) {
    std::lock_guard lock{g_mutex};
    if (title_id == nullptr || source == nullptr) {
        HostFail("empty argument");
        return -1;
    }
    const fs::path from = fs::path(Utf8ToWide(source));
    std::error_code ec;
    if (!fs::is_directory(from, ec)) {
        HostFail("mod source is not a directory");
        return -1;
    }
    // Each package gets its own subdirectory so several mods/cheat packs can
    // coexist and the engine scans them as separate LayeredFS entries.
    std::string pack_name;
    try {
        pack_name = WideToUtf8(from.filename().wstring());
    } catch (...) {
        pack_name.clear();
    }
    for (auto& ch : pack_name) {
        if (ch == '"' || ch == '\\' || ch == '/' || ch == ':' || ch == '*' || ch == '?' ||
            ch == '<' || ch == '>' || ch == '|') {
            ch = '_';
        }
    }
    if (pack_name.empty()) {
        pack_name = "pack";
    }
    const fs::path target = fs::path(EdenDataDir()) / L"sdmc" / L"atmosphere" / L"contents" /
                            Utf8ToWide(title_id) / Utf8ToWide(pack_name.c_str());
    fs::create_directories(target, ec);

    // Atmosphere-style cheat packs nest the title id: <pack>/<title_id>/cheats/*.txt
    fs::path copy_from = from;
    const auto direct = [&](const wchar_t* name) {
        return fs::is_directory(from / name, ec);
    };
    if (!direct(L"romfs") && !direct(L"exefs") && !direct(L"cheats")) {
        for (fs::directory_iterator it(from, ec), end; it != end; it.increment(ec)) {
            if (ec) {
                break;
            }
            if (!it->is_directory(ec)) {
                continue;
            }
            std::string name;
        try {
            name = WideToUtf8(it->path().filename().wstring());
        } catch (...) {
            continue;
        }
            if (name.size() == 16 && fs::is_directory(it->path() / L"cheats", ec)) {
                copy_from = it->path();
                break;
            }
        }
    }

    // Same package content can only be imported once: skip when an identical
    // package (by content hash) is already installed under any folder name.
    const fs::path contents_root = fs::path(EdenDataDir()) / L"sdmc" / L"atmosphere" / L"contents" /
                                   Utf8ToWide(title_id);
    const uint64_t source_hash = PackageKey(copy_from);
    std::error_code existing_error;
    std::vector<fs::path> existing_dirs;
    if (fs::is_directory(contents_root, existing_error)) {
        for (fs::directory_iterator existing(contents_root, existing_error), eend;
             !existing_error && existing != eend; existing.increment(existing_error)) {
            std::error_code dir_error;
            if (existing->is_directory(dir_error)) {
                existing_dirs.push_back(existing->path());
            }
        }
    }
    std::sort(existing_dirs.begin(), existing_dirs.end());
    std::map<uint64_t, fs::path> seen;
    std::vector<fs::path> duplicates;
    for (const auto& dir : existing_dirs) {
        const uint64_t hash = PackageKey(dir);
        if (seen.emplace(hash, dir).second) {
            continue;
        }
        duplicates.push_back(dir);
    }
    const bool already_installed = seen.find(source_hash) != seen.end();
    for (const auto& duplicate : duplicates) {
        std::error_code remove_error;
        fs::remove_all(duplicate, remove_error);
    }
    if (already_installed) {
        std::error_code cleanup_error;
        fs::remove(target, cleanup_error);
        return 0;
    }

    int copied = 0;
    for (const auto& entry : fs::recursive_directory_iterator(copy_from, ec)) {
        if (ec) {
            break;
        }
        const auto relative = fs::relative(entry.path(), copy_from, ec);
        if (ec) {
            break;
        }
        const fs::path destination = target / relative;
        if (entry.is_directory()) {
            fs::create_directories(destination, ec);
            continue;
        }
        fs::create_directories(destination.parent_path(), ec);
        std::error_code copy_error;
        fs::copy_file(entry.path(), destination, fs::copy_options::overwrite_existing, copy_error);
        if (!copy_error) {
            ++copied;
        }
    }

    // Keep a pristine copy of every cheat file so toggles can rebuild it.
    // Cheats start disabled: the installed .txt is rewritten to hold only the
    // header blocks (the group title and its shared codes) until the player
    // enables individual entries from the frontend.
    const fs::path cheat_dir = target / L"cheats";
    if (fs::is_directory(cheat_dir, ec)) {
        for (fs::directory_iterator it(cheat_dir, ec), end; it != end; it.increment(ec)) {
            if (ec) {
                break;
            }
            if (!it->is_regular_file(ec)) {
                continue;
            }
            const auto path = it->path();
            if (path.extension() == L".txt") {
                const fs::path backup = path.wstring() + L".orig";
                if (!fs::exists(backup, ec)) {
                    std::error_code backup_error;
                    fs::copy_file(path, backup, fs::copy_options::overwrite_existing, backup_error);
                }
                // Keep the full cheat file: the engine loads every entry as
                // disabled thanks to enable_cheats_by_default=false, so the
                // in-game panel can toggle them live.
            }
        }
    }
    return copied;
}
EDEN_EXPORT int32_t eden_dump_meta(const char* game_path, const char* output_path) {
    std::lock_guard lock{g_mutex};

    if (g_engine.empty()) {
        HostFail("engine not set");
        return -1;
    }
    const std::wstring game = Utf8ToWide(game_path);
    const std::wstring output = Utf8ToWide(output_path);
    if (game.empty() || output.empty()) {
        HostFail("empty path");
        return -1;
    }

    std::error_code remove_error;
    fs::remove(fs::path(output), remove_error);

    const std::wstring command = L"\"" + g_engine + L"\" --dump-meta \"" + game + L"\" --out \"" +
                                 output + L"\"";

    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    startup.dwFlags = STARTF_USESHOWWINDOW;
    startup.wShowWindow = SW_HIDE;

    PROCESS_INFORMATION info{};
    std::vector<wchar_t> buffer(command.begin(), command.end());
    buffer.push_back(L'\0');

    const std::wstring work_dir = fs::path(g_engine).parent_path().wstring();
    const BOOL created = CreateProcessW(nullptr, buffer.data(), nullptr, nullptr, FALSE,
                                        CREATE_NEW_CONSOLE, nullptr,
                                        work_dir.empty() ? nullptr : work_dir.c_str(), &startup,
                                        &info);
    if (created == FALSE) {
        HostFail("CreateProcess failed " + std::to_string(GetLastError()));
        return -2;
    }

    const DWORD wait = WaitForSingleObject(info.hProcess, 20000);
    if (wait == WAIT_TIMEOUT) {
        TerminateProcess(info.hProcess, 1);
        CloseHandle(info.hThread);
        CloseHandle(info.hProcess);
        HostFail("metadata dump timed out");
        return -3;
    }
    CloseHandle(info.hThread);
    CloseHandle(info.hProcess);

    std::error_code exists_error;
    if (!fs::exists(fs::path(output), exists_error)) {
        HostFail("metadata output missing");
        return -4;
    }
    return 0;
}
EDEN_EXPORT int32_t eden_set_addons(const char* update_path, const char* dlc_paths) {
    std::lock_guard lock{g_mutex};
    g_updates.clear();
    g_dlcs.clear();

    if (update_path != nullptr && update_path[0] != '\0') {
        g_updates.push_back(Utf8ToWide(update_path));
    }

    if (dlc_paths != nullptr) {
        std::string text = dlc_paths;
        size_t start = 0;
        while (start <= text.size()) {
            const size_t end = text.find('\n', start);
            const std::string line =
                text.substr(start, end == std::string::npos ? std::string::npos : end - start);
            if (!line.empty()) {
                g_dlcs.push_back(Utf8ToWide(line.c_str()));
            }
            if (end == std::string::npos) {
                break;
            }
            start = end + 1;
        }
    }
    return 0;
}
static bool RunAsShellUser(const std::wstring& command_line, std::wstring& error) {
    DWORD explorer_pid = 0;
    const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot != INVALID_HANDLE_VALUE) {
        PROCESSENTRY32W entry{};
        entry.dwSize = sizeof(entry);
        if (Process32FirstW(snapshot, &entry) != FALSE) {
            do {
                if (_wcsicmp(entry.szExeFile, L"explorer.exe") == 0) {
                    explorer_pid = entry.th32ProcessID;
                    break;
                }
            } while (Process32NextW(snapshot, &entry) != FALSE);
        }
        CloseHandle(snapshot);
    }
    if (explorer_pid == 0) {
        error = L"explorer.exe not found";
        return false;
    }

    const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, explorer_pid);
    if (process == nullptr) {
        error = L"cannot open explorer process";
        return false;
    }
    HANDLE token = nullptr;
    if (OpenProcessToken(process, TOKEN_DUPLICATE | TOKEN_ASSIGN_PRIMARY | TOKEN_QUERY, &token) ==
        FALSE) {
        CloseHandle(process);
        error = L"cannot open explorer token";
        return false;
    }
    CloseHandle(process);

    HANDLE primary = nullptr;
    const BOOL duplicated = DuplicateTokenEx(token, TOKEN_ALL_ACCESS, nullptr,
                                             SecurityImpersonation, TokenPrimary, &primary);
    CloseHandle(token);
    if (duplicated == FALSE) {
        error = L"cannot duplicate explorer token";
        return false;
    }

    void* environment = nullptr;
    CreateEnvironmentBlock(&environment, primary, FALSE);

    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    startup.lpDesktop = const_cast<LPWSTR>(L"winsta0\\default");
    PROCESS_INFORMATION info{};
    std::wstring command = command_line;
    const BOOL created = CreateProcessWithTokenW(
        primary, LOGON_WITH_PROFILE, nullptr, command.data(), CREATE_UNICODE_ENVIRONMENT,
        environment, nullptr, &startup, &info);
    if (environment != nullptr) {
        DestroyEnvironmentBlock(environment);
    }
    CloseHandle(primary);
    if (created == FALSE) {
        error = L"start with user token failed (" + std::to_wstring(GetLastError()) + L")";
        return false;
    }
    CloseHandle(info.hThread);
    CloseHandle(info.hProcess);
    return true;
}
// Open a folder (or reveal a file) through the shell.
EDEN_EXPORT int32_t eden_open_path(const char* path, int32_t select_file) {
    std::lock_guard lock{g_mutex};
    const std::wstring target = Utf8ToWide(path);
    if (target.empty()) {
        HostFail("path is empty");
        return -1;
    }

    std::wstring error;

    if (select_file != 0) {
        PIDLIST_ABSOLUTE pidl = ILCreateFromPathW(target.c_str());
        if (pidl != nullptr) {
            const HRESULT result = SHOpenFolderAndSelectItems(pidl, 0, nullptr, 0);
            ILFree(pidl);
            if (SUCCEEDED(result)) {
                return 0;
            }
        }
        if (RunAsShellUser(L"explorer.exe /select,\"" + target + L"\"", error)) {
            return 0;
        }
        HostFail(WideToUtf8(error.empty() ? std::wstring(L"reveal failed") : error));
        return -4;
    }

    const HINSTANCE result =
        ShellExecuteW(nullptr, L"open", target.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    const auto code = reinterpret_cast<INT_PTR>(result);
    if (code > 32) {
        return 0;
    }

    // Elevated processes cannot call the shell directly (error 5).
    if (RunAsShellUser(L"explorer.exe \"" + target + L"\"", error)) {
        return 0;
    }

    std::string message = "open failed (" + std::to_string(static_cast<long long>(code)) + ")";
    if (!error.empty()) {
    message += ": " + WideToUtf8(error);
    }
    HostFail(message);
    return -2;
}
EDEN_EXPORT int32_t eden_launch(const char* game_path) {
    std::lock_guard lock{g_mutex};
    if (ProcessAlive()) {
        HostFail("engine already running");
        return -1;
    }
    if (!SpawnEngine(Utf8ToWide(game_path))) {
        return -1;
    }
    return 0;
}

void LogLaunchLine(const std::string& text) {
    try {
        std::error_code ec;
        const fs::path dir = fs::path(EdenDataDir());
        if (dir.empty()) {
            return;
        }
        fs::create_directories(dir, ec);
        std::ofstream out(dir / "launch.log", std::ios::app);
        out << text << '\n';
    } catch (...) {
    }
}

std::string WindowClassOf(HWND hwnd) {
    wchar_t name[128]{};
    if (hwnd == nullptr || GetClassNameW(hwnd, name, 128) <= 0) {
        return "?";
    }
    return WideToUtf8(name);
}

void FocusEngineWindow() {
    if (g_child == nullptr || !IsWindow(g_child)) {
        return;
    }
    const DWORD target_thread = GetWindowThreadProcessId(g_child, nullptr);
    const DWORD current_thread = GetCurrentThreadId();
    const bool attached = target_thread != 0 && target_thread != current_thread &&
                          AttachThreadInput(current_thread, target_thread, TRUE) != FALSE;
    SetFocus(g_child);
    if (attached) {
        AttachThreadInput(current_thread, target_thread, FALSE);
    }
}

EDEN_EXPORT int32_t eden_launch_embedded(const char* game_path) {
    std::lock_guard lock{g_mutex};
    if (g_parent == nullptr) {
        HostFail("parent window is not set");
        return -1;
    }
    if (ProcessAlive()) {
        HostFail("engine already running");
        return -1;
    }

    if (!SpawnEngine(Utf8ToWide(game_path))) {
        return -1;
    }

    HWND engine_window = WaitForEngineWindow(g_pid, 30000);
    if (engine_window == nullptr) {
        const bool exited = !ProcessAlive();
        HostFail(exited ? "engine exited before creating a window"
                        : "timed out waiting for the engine window");
        KillEngine();
        return -1;
    }

    if (!EmbedWindow(engine_window)) {
        LogLaunchLine("launch: embed failed class=" + WindowClassOf(engine_window) +
                      " parent=" + std::to_string(reinterpret_cast<uintptr_t>(g_parent)));
        HostFail("failed to embed the engine window into the frontend");
        KillEngine();
        return -1;
    }
    LogLaunchLine("launch: embedded class=" + WindowClassOf(engine_window) + " parent=" +
                  WindowClassOf(g_parent));
    // Stay hidden until the frontend has shown its launch page and the first
    // real frame is ready; eden_show_game reveals it.
    ShowWindow(engine_window, SW_HIDE);
    return 0;
}

EDEN_EXPORT int32_t eden_hide_game(void) {
    std::lock_guard lock{g_mutex};
    if (g_child != nullptr && IsWindow(g_child)) {
        ShowWindow(g_child, SW_HIDE);
    }
    return 0;
}

EDEN_EXPORT int32_t eden_show_game(void) {
    std::lock_guard lock{g_mutex};
    if (g_child != nullptr && IsWindow(g_child)) {
        ShowWindow(g_child, SW_SHOW);
        FocusEngineWindow();
    }
    return 0;
}

EDEN_EXPORT int32_t eden_game_rect(int32_t x, int32_t y, int32_t width, int32_t height) {
    std::lock_guard lock{g_mutex};
    g_rect = RECT{x, y, x + std::max<int32_t>(1, width), y + std::max<int32_t>(1, height)};

    if (g_paused) {
        return 0;
    }
    if (g_child == nullptr || !IsWindow(g_child)) {
        return 0;
    }
    const int w = std::max<int32_t>(1, width);
    const int h = std::max<int32_t>(1, height);
    SetWindowPos(g_child, nullptr, x, y, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
    return 0;
}

EDEN_EXPORT int32_t eden_game_running(void) {
    std::lock_guard lock{g_mutex};
    return ProcessAlive() ? 1 : 0;
}

// Current emulator FPS, parsed from the engine window title ("FPS: 30 (100%)").
EDEN_EXPORT int32_t eden_get_fps(void) {
    std::lock_guard lock{g_mutex};
    if (!ProcessAlive()) {
        return 0;
    }
    if (g_paused) {
        return 0;
    }
    HWND hwnd = IsWindow(g_child) ? g_child : nullptr;
    if (hwnd == nullptr && g_process != nullptr) {
        const DWORD pid = GetProcessId(g_process);
        WindowSearch search{pid, nullptr};
        EnumWindows(FindEngineWindowProc, reinterpret_cast<LPARAM>(&search));
        hwnd = search.found;
    }
    if (hwnd == nullptr) {
        return 0;
    }
    wchar_t title[512]{};
    if (GetWindowTextW(hwnd, title, 512) <= 0) {
        return 0;
    }
    const std::wstring text = title;
    const auto pos = text.find(L"FPS:");
    if (pos == std::wstring::npos) {
        return 0;
    }
    return static_cast<int32_t>(std::wcstol(text.c_str() + pos + 4, nullptr, 10));
}

EDEN_EXPORT int32_t eden_stop_game(void) {
    std::lock_guard lock{g_mutex};
    ResumeEngineForShutdown();
    if (g_child != nullptr && IsWindow(g_child)) {
        PostMessageW(g_child, WM_CLOSE, 0, 0);
    }
    KillEngine();
    return 0;
}

EDEN_EXPORT int32_t eden_pause_game(void) {
    std::lock_guard lock{g_mutex};
    if (!ProcessAlive()) {
        HostFail("game is not running");
        LogLaunchLine("pause: game is not running");
        return -1;
    }
    if (!SetEnginePaused(true)) {
        LogLaunchLine("pause: failed: " + g_error);
        return -1;
    }
    LogLaunchLine("pause: engine pause requested");
    return 0;
}

EDEN_EXPORT int32_t eden_resume_game(void) {
    std::lock_guard lock{g_mutex};
    if (!ProcessAlive()) {
        HostFail("game is not running");
        LogLaunchLine("resume: game is not running");
        return -1;
    }
    if (!SetEnginePaused(false)) {
        LogLaunchLine("resume: failed: " + g_error);
        return -1;
    }
    LogLaunchLine("resume: engine resume requested");
    return 0;
}

EDEN_EXPORT int32_t eden_game_paused(void) {
    std::lock_guard lock{g_mutex};
    if (!ProcessAlive()) {
        return 0;
    }
    return g_paused ? 1 : 0;
}

EDEN_EXPORT char* eden_keyboard_poll(void) {
    std::lock_guard lock{g_mutex};
    if (!ProcessAlive() || g_keyboard_view == nullptr) {
        return nullptr;
    }
    auto* shared = static_cast<Yinglong::SwkbdIpc::Shared*>(g_keyboard_view);
    const LONG request_id = InterlockedCompareExchange(&shared->request_id, 0, 0);
    const LONG response_id = InterlockedCompareExchange(&shared->response_id, 0, 0);
    if (request_id == 0 || request_id <= response_id) {
        return nullptr;
    }

    MemoryBarrier();
    const auto field_text = [](const wchar_t* text, std::size_t capacity) {
        std::size_t length = 0;
        while (length < capacity && text[length] != L'\0') {
            ++length;
        }
        return WideToUtf8(std::wstring(text, length));
    };

    std::string out;
    out.reserve(1024);
    out += "{\"id\":";
    out += std::to_string(request_id);
    out += ",\"kind\":";
    out += std::to_string(shared->kind);
    out += ",\"maxLength\":";
    out += std::to_string(shared->max_length);
    out += ",\"minLength\":";
    out += std::to_string(shared->min_length);
    out += ",\"type\":";
    out += std::to_string(shared->swkbd_type);
    out += ",\"password\":";
    out += shared->password != 0 ? "true" : "false";
    out += ",\"disableCancel\":";
    out += shared->disable_cancel != 0 ? "true" : "false";
    out += ",\"initial\":\"";
    out += JsonEscape(field_text(shared->initial_text,
                                 sizeof(shared->initial_text) / sizeof(wchar_t)));
    out += "\",\"title\":\"";
    out += JsonEscape(field_text(shared->title, sizeof(shared->title) / sizeof(wchar_t)));
    out += "\",\"guide\":\"";
    out += JsonEscape(field_text(shared->guide, sizeof(shared->guide) / sizeof(wchar_t)));
    out += "\"}";
    return Duplicate(out);
}

EDEN_EXPORT int32_t eden_keyboard_submit(uint32_t request_id, const char* text,
                                         int32_t result) {
    std::lock_guard lock{g_mutex};
    if (!ProcessAlive()) {
        HostFail("game is not running");
        return -1;
    }
    if (g_keyboard_view == nullptr || g_keyboard_event == nullptr) {
        HostFail("software keyboard bridge is unavailable");
        return -1;
    }
    auto* shared = static_cast<Yinglong::SwkbdIpc::Shared*>(g_keyboard_view);
    const LONG pending_id = InterlockedCompareExchange(&shared->request_id, 0, 0);
    const LONG answered_id = InterlockedCompareExchange(&shared->response_id, 0, 0);
    if (pending_id <= 0 || pending_id != static_cast<LONG>(request_id) ||
        answered_id >= pending_id) {
        HostFail("software keyboard request is no longer pending");
        return -1;
    }

    const std::wstring wide_text = text != nullptr ? Utf8ToWide(text) : std::wstring{};
    const std::size_t count =
        std::min(wide_text.size(), std::size(shared->result_text) - 1);
    std::copy_n(wide_text.data(), count, shared->result_text);
    shared->result_text[count] = L'\0';
    shared->result = result == 0 ? 0U : 1U;
    MemoryBarrier();
    InterlockedExchange(&shared->response_id, static_cast<LONG>(request_id));
    if (!SetEvent(g_keyboard_event)) {
        HostFail("SetEvent failed: " + LastSystemError());
        return -1;
    }
    return 0;
}

EDEN_EXPORT char* eden_scan_dir(const char* path) {
    std::lock_guard lock{g_mutex};

    const fs::path root = fs::path(Utf8ToWide(path));
    std::error_code ec;
    if (path == nullptr || !fs::is_directory(root, ec)) {
        HostFail("not a directory: " + std::string(path == nullptr ? "" : path));
        return nullptr;
    }

    std::string contents;
    size_t found = 0;

    fs::recursive_directory_iterator iterator{root, fs::directory_options::skip_permission_denied,
                                              ec};
    const fs::recursive_directory_iterator end;
    for (; iterator != end; iterator.increment(ec)) {
        if (ec) {
            ec.clear();
            continue;
        }
        const fs::directory_entry& entry = *iterator;
        if (!entry.is_regular_file(ec)) {
            continue;
        }

        std::string extension = entry.path().extension().string();
        std::transform(extension.begin(), extension.end(), extension.begin(),
                       [](unsigned char ch) { return static_cast<char>(std::tolower(ch)); });
        if (extension != ".nsp" && extension != ".xci" && extension != ".nro" &&
            extension != ".nsz" && extension != ".xcz") {
            continue;
        }

        const std::string stem = WideToUtf8(entry.path().stem().wstring());
        std::smatch match;
        std::string title_id;
        if (std::regex_search(stem, match, TitleIdRegex())) {
            title_id = match.str(1);
        }

        std::string name = CleanDisplayName(stem);
        if (name.empty()) {
            name = stem;
        }
        if (title_id.empty()) {
            title_id = PseudoTitleId(stem);
        }

        const std::string kind =
            DetectKind(stem, WideToUtf8(entry.path().parent_path().filename().wstring()));
        if (kind != "base" && !title_id.empty() && title_id.front() != 'U') {
            title_id = BaseTitleId(title_id);
        }

        if (found++ > 0) {
            contents += ',';
        }
        contents += "{\"title_id\":\"" + JsonEscape(title_id) + "\",\"name\":\"" +
                    JsonEscape(name) + "\",\"path\":\"" +
                    JsonEscape(WideToUtf8(entry.path().wstring())) + "\",\"kind\":\"" + kind +
                    "\",\"version\":" + std::to_string(ParseVersion(stem)) + "}";
    }

    if (found == 0) {
        HostFail("no playable content under: " + WideToUtf8(root.wstring()));
    }
    return Duplicate("{\"contents\":[" + contents + "]}");
}

#ifdef YINGLONG_WITH_CORE
#include "common/logging.h"
#include "common/fs/path_util.h"
#include "core/core.h"
#include "core/crypto/key_manager.h"
#include "core/file_sys/content_archive.h"
#include "core/file_sys/vfs/vfs_real.h"
#include "core/hle/service/filesystem/filesystem.h"
#include "core/hle/service/set/system_settings_server.h"
#include "core/file_sys/common_funcs.h"
#include "core/file_sys/control_metadata.h"
#include "core/file_sys/registered_cache.h"
#include "core/loader/loader.h"

namespace {

std::string MetaBase64(const std::vector<u8>& data) {
    static constexpr char alphabet[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    out.reserve(((data.size() + 2) / 3) * 4);
    size_t index = 0;
    while (index + 2 < data.size()) {
        const u32 triple = (u32(data[index]) << 16) | (u32(data[index + 1]) << 8) | data[index + 2];
        out.push_back(alphabet[(triple >> 18) & 0x3F]);
        out.push_back(alphabet[(triple >> 12) & 0x3F]);
        out.push_back(alphabet[(triple >> 6) & 0x3F]);
        out.push_back(alphabet[triple & 0x3F]);
        index += 3;
    }
    const size_t rest = data.size() - index;
    if (rest == 1) {
        const u32 triple = u32(data[index]) << 16;
        out.push_back(alphabet[(triple >> 18) & 0x3F]);
        out.push_back(alphabet[(triple >> 12) & 0x3F]);
        out += "==";
    } else if (rest == 2) {
        const u32 triple = (u32(data[index]) << 16) | (u32(data[index + 1]) << 8);
        out.push_back(alphabet[(triple >> 18) & 0x3F]);
        out.push_back(alphabet[(triple >> 12) & 0x3F]);
        out.push_back(alphabet[(triple >> 6) & 0x3F]);
        out.push_back('=');
    }
    return out;
}

std::string MetaEscape(const std::string& text) {
    std::string out;
    for (const char ch : text) {
        if (ch == '"' || ch == '\\') {
            out.push_back('\\');
            out.push_back(ch);
        } else if (static_cast<unsigned char>(ch) < 0x20) {
            out.push_back(' ');
        } else {
            out.push_back(ch);
        }
    }
    return out;
}

void SetCorePath(Common::FS::EdenPath path, const fs::path& target) {
    std::error_code ec;
    fs::create_directories(target, ec);
    Common::FS::SetEdenPath(path, target);
}

void ConfigureCorePaths() {
    const fs::path base = fs::path(EdenDataDir());
    if (base.empty()) {
        return;
    }
    std::error_code ec;
    fs::create_directories(base, ec);
    SetCorePath(Common::FS::EdenPath::EdenDir, base);
    SetCorePath(Common::FS::EdenPath::ConfigDir, base / L"config");
    SetCorePath(Common::FS::EdenPath::KeysDir, base / L"keys");
    SetCorePath(Common::FS::EdenPath::NANDDir, base / L"nand");
    SetCorePath(Common::FS::EdenPath::SaveDir, base / L"nand");
    SetCorePath(Common::FS::EdenPath::SDMCDir, base / L"sdmc");
    SetCorePath(Common::FS::EdenPath::LoadDir, base / L"load");
    SetCorePath(Common::FS::EdenPath::DumpDir, base / L"dump");
    SetCorePath(Common::FS::EdenPath::CacheDir, base / L"cache");
    SetCorePath(Common::FS::EdenPath::ShaderDir, base / L"cache" / L"shader");
    SetCorePath(Common::FS::EdenPath::LogDir, base / L"log");
    SetCorePath(Common::FS::EdenPath::PlayTimeDir, base / L"play_time");
}

Core::System& CoreSystem() {
    static std::unique_ptr<Core::System> system = [] {
        ConfigureCorePaths();
        auto instance = std::make_unique<Core::System>();
        instance->Initialize();
        instance->SetFilesystem(std::make_shared<FileSys::RealVfsFilesystem>());
        instance->GetFileSystemController().CreateFactories(*instance->GetFilesystem());
        return instance;
    }();
    return *system;
}

std::string InstalledFirmwareVersion() {
    auto& system = CoreSystem();
    Core::Crypto::KeyManager::Instance().ReloadKeys();
    auto* nand = system.GetFileSystemController().GetSystemNANDContents();
    if (nand == nullptr) {
        return {};
    }
    nand->Refresh();

    constexpr u64 FirmwareVersionSystemDataId = 0x0100000000000809;
    if (!nand->GetEntry(FirmwareVersionSystemDataId, FileSys::ContentRecordType::Data)) {
        return {};
    }
    const auto [firmware, result] = Service::Set::GetInstalledFirmwareVersion(system);
    if (result.IsError()) {
        return {};
    }
    return std::string(firmware.display_version.data());
}

int MasterKeyGeneration() {
    static const std::regex pattern(R"(^\s*master_key_([0-9A-Fa-f]{2})\s*=)");
    int max_generation = -1;
    const fs::path directory = fs::path(EdenDataDir()) / L"keys";
    for (const wchar_t* name : {L"prod.keys", L"prod.keys_autogenerated"}) {
        std::ifstream stream(directory / name);
        std::string line;
        while (std::getline(stream, line)) {
            std::smatch match;
            if (!std::regex_search(line, match, pattern)) {
                continue;
            }
            max_generation = std::max(max_generation, std::stoi(match[1].str(), nullptr, 16));
        }
    }
    return max_generation;
}

} // namespace

// Prefer the Simplified/Traditional Chinese NACP name (14 = zh-Hans, 13 = zh-Hant).
int ConfiguredNacpLanguage() {
    static const int map[20] = {2, 0, 3, 4, 7, 6, 14, 12, 8, 10, 11, 13, 1, 9, 5, 14, 13, 15, 0, 0};
    int language = 6; // Chinese by default
    try {
        const auto path = fs::path(EdenDataDir()) / L"config" / L"sdl2-config.ini";
        std::ifstream stream(path);
        std::string line;
        while (std::getline(stream, line)) {
            if (line.rfind("language_index=", 0) == 0) {
                language = std::atoi(line.c_str() + 15);
                break;
            }
        }
    } catch (...) {
    }
    if (language < 0 || language >= 20) {
        language = 6;
    }
    return map[language];
}

std::string PickChineseName(const FileSys::NACP& nacp) {
    const int preferred = ConfiguredNacpLanguage();
    const int fallback[] = {preferred, 0, 2, 14, 13};
    for (const int index : fallback) {
        if (index >= 0 && index < static_cast<int>(nacp.language_entries.size())) {
            const auto name = nacp.language_entries[index].GetApplicationName();
            if (!name.empty()) {
                return name;
            }
        }
    }
    return nacp.GetApplicationName();
}
// Enumerate the programs inside one container (multi-game bundles expose several).
EDEN_EXPORT char* eden_scan_programs(const char* path) {
    std::lock_guard lock{g_mutex};
    auto& system = CoreSystem();
    const auto file = system.GetFilesystem()->OpenFile(path, FileSys::OpenMode::Read);
    if (!file) {
        HostFail("open failed");
        return nullptr;
    }
    auto loader = Loader::GetLoader(system, file);
    if (!loader) {
        HostFail("no loader");
        return nullptr;
    }

    std::vector<u64> ids;
    if (loader->ReadProgramIds(ids) != Loader::ResultStatus::Success || ids.empty()) {
        HostFail("no program ids");
        return nullptr;
    }

    FileSys::ManualContentProvider embedded_content;
    embedded_content.AddEntriesFromContainer(file, true);

    std::set<u64> embedded_dlc_ids;
    for (const auto& entry : embedded_content.ListEntriesFilter(
             FileSys::TitleType::AOC, std::nullopt, std::nullopt)) {
        embedded_dlc_ids.insert(entry.title_id);
    }

    std::string json = "{\"programs\":[";
    for (size_t index = 0; index < ids.size(); ++index) {
        std::string title;
        std::string version;
        std::vector<u8> icon;
        if (auto sub = Loader::GetLoader(system, file, ids[index])) {
            FileSys::NACP nacp{};
            if (sub->ReadControlData(nacp) == Loader::ResultStatus::Success) {
                title = PickChineseName(nacp);
                version = nacp.GetVersionString();
            }
            if (title.empty()) {
                sub->ReadTitle(title);
            }
            if (ids.size() > 1) {
                sub->ReadIcon(icon);
            }
        }
        if (index != 0) {
            json += ',';
        }
        const u64 base_id = FileSys::GetBaseTitleID(ids[index]);
        const u64 update_id = FileSys::GetUpdateTitleID(base_id);
        const u32 embedded_update_raw =
            embedded_content.GetEntryVersion(update_id).value_or(0);
        const std::string embedded_update_version =
            embedded_content.GetEntryVersionString(update_id);
        std::string embedded_dlc_json;
        for (const u64 dlc_id : embedded_dlc_ids) {
            if (FileSys::GetBaseTitleID(dlc_id) != base_id) {
                continue;
            }
            char dlc_buffer[32]{};
            std::snprintf(dlc_buffer, sizeof(dlc_buffer), "%016llX",
                          static_cast<unsigned long long>(dlc_id));
            if (!embedded_dlc_json.empty()) {
                embedded_dlc_json += ',';
            }
            embedded_dlc_json += std::string("\"") + dlc_buffer + "\"";
        }
        char id_buffer[32]{};
        std::snprintf(id_buffer, sizeof(id_buffer), "%016llX",
                      static_cast<unsigned long long>(ids[index]));
        json += std::string("{\"index\":") + std::to_string(index) + ",\"title_id\":\"" +
                id_buffer + "\",\"title\":\"" + MetaEscape(title) + "\",\"version\":\"" +
                MetaEscape(version) + "\",\"icon\":\"" + MetaBase64(icon) +
                "\",\"embedded_update_version\":\"" + MetaEscape(embedded_update_version) +
                "\",\"embedded_update_raw_version\":" +
                std::to_string(embedded_update_raw) + ",\"embedded_dlc_ids\":[" +
                embedded_dlc_json + "]}";
    }
    json += "]}";
    return Duplicate(json);
}

EDEN_EXPORT char* eden_game_meta(const char* path) {
    std::lock_guard lock{g_mutex};
    auto& system = CoreSystem();
    const auto file = system.GetFilesystem()->OpenFile(path, FileSys::OpenMode::Read);
    if (!file) {
        HostFail("open failed");
        return nullptr;
    }
    auto loader = Loader::GetLoader(system, file);
    if (!loader) {
        HostFail("no loader");
        return nullptr;
    }
    u64 program_id = 0;
    if (loader->ReadProgramId(program_id) != Loader::ResultStatus::Success) {
        HostFail("no program id");
        return nullptr;
    }
    std::string title;
    std::vector<u8> icon;
    loader->ReadTitle(title);
    loader->ReadIcon(icon);


    FileSys::NACP nacp{};
    std::string version;
    if (loader->ReadControlData(nacp) == Loader::ResultStatus::Success) {
        version = nacp.GetVersionString();
    }
    if (loader->ReadControlData(nacp) == Loader::ResultStatus::Success) {
        const auto localized = PickChineseName(nacp);
        if (!localized.empty()) {
            title = localized;
        }
    }
    char id_buffer[32]{};
    std::snprintf(id_buffer, sizeof(id_buffer), "%016llX",
                  static_cast<unsigned long long>(program_id));
    const std::string json = std::string("{\"title_id\":\"") + id_buffer + "\",\"version\":\"" +
                             MetaEscape(version) + "\",\"title\":\"" + MetaEscape(title) +
                             "\",\"icon\":\"" + MetaBase64(icon) + "\"}";
    return Duplicate(json);
}

EDEN_EXPORT char* eden_version_info(void) {
    std::lock_guard lock{g_mutex};
    const std::string firmware = InstalledFirmwareVersion();
    const int keygen = MasterKeyGeneration();
    char keygen_hex[8]{};
    if (keygen >= 0) {
        std::snprintf(keygen_hex, sizeof(keygen_hex), "%02X", keygen);
    }
    const std::string json = std::string("{\"firmware\":\"") + JsonEscape(firmware) +
                             "\",\"keygen\":" + std::to_string(keygen) +
                             ",\"keygen_hex\":\"" + keygen_hex + "\"}";
    return Duplicate(json);
}
#else
EDEN_EXPORT char* eden_scan_programs(const char* path) { (void)path; HostFail("no core"); return nullptr; }

EDEN_EXPORT char* eden_game_meta(const char* path) {
    std::lock_guard lock{g_mutex};
    (void)path;
    HostFail("metadata requires the in-process engine host (not available in sidecar mode)");
    return nullptr;
}

EDEN_EXPORT char* eden_version_info(void) {
    std::lock_guard lock{g_mutex};
    return Duplicate("{\"firmware\":\"\",\"keygen\":-1,\"keygen_hex\":\"\"}");
}
#endif

EDEN_EXPORT int32_t eden_import_keys(const char* path) {
    std::lock_guard lock{g_mutex};

    const fs::path source = fs::path(Utf8ToWide(path));
    std::error_code ec;
    if (path == nullptr || !fs::exists(source, ec)) {
        HostFail("keys path does not exist");
        return -1;
    }

    const fs::path destination = fs::path(EdenDataDir()) / L"keys";
    fs::create_directories(destination, ec);

    std::vector<fs::path> files;
    if (fs::is_regular_file(source, ec)) {
        files.push_back(source);
    } else {
        CollectByExtension(source, {".keys", ".txt", ".ini"}, 2, files);
    }

    int32_t imported = 0;
    for (const auto& file : files) {
        const fs::path target = destination / file.filename();
        if (IsSameFile(file, target)) {
            ++imported;
            continue;
        }
        std::error_code copy_error;
        fs::copy_file(file, target, fs::copy_options::overwrite_existing, copy_error);
        if (!copy_error) {
            ++imported;
        }
    }

    if (imported == 0) {
        HostFail("no key files found under: " + WideToUtf8(source.wstring()));
        return -1;
    }
    return imported;
}

EDEN_EXPORT int32_t eden_import_firmware(const char* path) {
    std::lock_guard lock{g_mutex};

    const fs::path source = fs::path(Utf8ToWide(path));
    std::error_code ec;
    if (path == nullptr || !fs::is_directory(source, ec)) {
        HostFail("firmware path is not a directory");
        return -1;
    }

    fs::path resolved = source;
    for (const fs::path& candidate :
         {source / L"registered", source / L"system" / L"Contents" / L"registered"}) {
        if (fs::is_directory(candidate, ec)) {
            resolved = candidate;
            break;
        }
    }

    const fs::path destination =
        fs::path(EdenDataDir()) / L"nand" / L"system" / L"Contents" / L"registered";
    fs::create_directories(destination, ec);

    std::vector<fs::path> files;
    CollectByExtension(resolved, {".nca", ".cert", ".tik", ".txt"}, 0, files);
    if (files.empty()) {
        HostFail("firmware directory is missing nca files: " + WideToUtf8(resolved.wstring()));
        return -1;
    }

    int32_t imported = 0;
    for (const auto& file : files) {
        const fs::path target = destination / file.filename();
        if (IsSameFile(file, target)) {
            ++imported;
            continue;
        }
        std::error_code copy_error;
        fs::copy_file(file, target, fs::copy_options::overwrite_existing, copy_error);
        if (!copy_error) {
            ++imported;
        }
    }

    if (imported == 0) {
        HostFail("firmware import failed: " + WideToUtf8(resolved.wstring()));
        return -1;
    }
    return imported;
}


EDEN_EXPORT char* eden_list_vulkan_devices(void) {
    std::lock_guard lock{g_mutex};

    std::string devices;
    const HMODULE vulkan = LoadLibraryW(L"vulkan-1.dll");
    if (vulkan == nullptr) {
        return Duplicate("{\"devices\":[]}");
    }

    const auto get_instance_proc = reinterpret_cast<PFN_vkGetInstanceProcAddr>(
        GetProcAddress(vulkan, "vkGetInstanceProcAddr"));

    VkApplicationInfo app_info{};
    app_info.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app_info.pApplicationName = "Yinglong";
    app_info.apiVersion = VK_API_VERSION_1_1;

    VkInstanceCreateInfo create_info{};
    create_info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    create_info.pApplicationInfo = &app_info;

    VkInstance instance = VK_NULL_HANDLE;
    const auto create_instance = reinterpret_cast<PFN_vkCreateInstance>(
        GetProcAddress(vulkan, "vkCreateInstance"));
    if (create_instance == nullptr || get_instance_proc == nullptr ||
        create_instance(&create_info, nullptr, &instance) != VK_SUCCESS) {
        FreeLibrary(vulkan);
        return Duplicate("{\"devices\":[]}");
    }

    const auto destroy_instance = reinterpret_cast<PFN_vkDestroyInstance>(
        get_instance_proc(instance, "vkDestroyInstance"));
    const auto enumerate = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(
        get_instance_proc(instance, "vkEnumeratePhysicalDevices"));
    const auto get_properties = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(
        get_instance_proc(instance, "vkGetPhysicalDeviceProperties"));

    uint32_t count = 0;
    if (enumerate != nullptr && get_properties != nullptr &&
        enumerate(instance, &count, nullptr) == VK_SUCCESS && count > 0) {
        std::vector<VkPhysicalDevice> physical(count);
        if (enumerate(instance, &count, physical.data()) == VK_SUCCESS) {
            for (uint32_t index = 0; index < count; ++index) {
                VkPhysicalDeviceProperties properties{};
                get_properties(physical[index], &properties);
                if (index != 0) {
                    devices += ',';
                }
                devices += "{\"index\":" + std::to_string(index) + ",\"name\":\"" +
                           JsonEscape(properties.deviceName) + "\",\"type\":\"" +
                           TypeToString(properties.deviceType) + "\"}";
            }
        }
    }

    if (destroy_instance != nullptr) {
        destroy_instance(instance, nullptr);
    }
    FreeLibrary(vulkan);
    return Duplicate("{\"devices\":[" + devices + "]}");
}
EDEN_EXPORT char* eden_config_path(void) {
    std::lock_guard lock{g_mutex};
    const fs::path config = fs::path(EdenDataDir()) / L"config" / L"sdl2-config.ini";
    return Duplicate(WideToUtf8(config.wstring()));
}

EDEN_EXPORT char* eden_data_dirs(void) {
    std::lock_guard lock{g_mutex};
    const fs::path base = fs::path(EdenDataDir());
    const auto join = [&](const wchar_t* tail) { return WideToUtf8((base / tail).wstring()); };

    std::string json = "{";
    json += "\"config\":\"" + JsonEscape(join(L"config")) + "\",";
    json += "\"keys\":\"" + JsonEscape(join(L"keys")) + "\",";
    json += "\"nand\":\"" + JsonEscape(join(L"nand")) + "\",";
    json += "\"save\":\"" +
            JsonEscape(WideToUtf8((base / L"nand" / L"user" / L"save").wstring())) + "\",";
    json += "\"log\":\"" + JsonEscape(join(L"log")) + "\"";
    json += "}";
    return Duplicate(json);
}

EDEN_EXPORT char* eden_last_error(void) {
    std::lock_guard lock{g_mutex};
    std::string message = std::move(g_error);
    g_error.clear();
    if (message.empty()) {
        return nullptr;
    }
    return Duplicate(message);
}

EDEN_EXPORT void eden_free_string(char* text) {
    std::free(text);
}

// ------------------------------------------------- ruzu_ffi compatible names

EDEN_EXPORT char* ruzu_scan_dir(const char* path) {
    return eden_scan_dir(path);
}
EDEN_EXPORT char* ruzu_game_meta(const char* path) {
    return eden_game_meta(path);
}
EDEN_EXPORT int32_t ruzu_launch(const char* path) {
    return eden_launch(path);
}
EDEN_EXPORT int32_t ruzu_launch_embedded(const char* path) {
    return eden_launch_embedded(path);
}
EDEN_EXPORT int32_t ruzu_game_rect(int32_t x, int32_t y, int32_t width, int32_t height) {
    return eden_game_rect(x, y, width, height);
}
EDEN_EXPORT int32_t ruzu_game_running(void) {
    return eden_game_running();
}
EDEN_EXPORT int32_t ruzu_stop_game(void) {
    return eden_stop_game();
}
EDEN_EXPORT int32_t ruzu_import_keys(const char* path) {
    return eden_import_keys(path);
}
EDEN_EXPORT int32_t ruzu_import_firmware(const char* path) {
    return eden_import_firmware(path);
}
EDEN_EXPORT char* ruzu_list_vulkan_devices(void) {
    return eden_list_vulkan_devices();
}
EDEN_EXPORT char* ruzu_config_path(void) {
    return eden_config_path();
}
EDEN_EXPORT char* ruzu_data_dirs(void) {
    return eden_data_dirs();
}
EDEN_EXPORT char* ruzu_last_error(void) {
    return eden_last_error();
}
EDEN_EXPORT void ruzu_free_string(char* text) {
    eden_free_string(text);
}
EDEN_EXPORT const char* ruzu_ffi_version(void) {
    return eden_ffi_version();
}
