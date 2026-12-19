// SPDX-FileCopyrightText: Copyright 2026 Eden Emulator Project
// SPDX-License-Identifier: GPL-3.0-or-later

// SPDX-FileCopyrightText: 2014 Citra Emulator Project
// SPDX-License-Identifier: GPL-2.0-or-later

#include <atomic>
#include <cstddef>
#include <fstream>
#include <iostream>
#include <vector>
#include <memory>
#include <mutex>
#include <optional>
#include <regex>
#include <string>
#include <thread>
#include <chrono>
#include <sstream>
#include <cstring>
#include <utility>
#include "common/settings_enums.h"
#include "core/launch_params.h"
#ifdef __EMSCRIPTEN__
#include <emscripten.h>
#endif
#define SDL_MAIN_USE_CALLBACKS 1
#include <SDL3/SDL_main.h>

#include <format>

#include "common/logging.h"
#include "common/param_package.h"
#include "common/scm_rev.h"
#include "common/settings.h"
#include "common/string_util.h"
#include "core/core.h"
#include "core/memory/cheat_parser.h"
#include "core/memory/dmnt_cheat_types.h"
#include "core/core_timing.h"
#include "core/cpu_manager.h"
#include "core/crypto/key_manager.h"
#include "core/file_sys/common_funcs.h"
#include "core/file_sys/registered_cache.h"
#include "core/file_sys/vfs/vfs_real.h"
#include "core/hle/service/am/applet_manager.h"
#include "core/hle/service/filesystem/filesystem.h"
#include "core/loader/loader.h"
#include "frontend_common/config.h"
#include "hid_core/hid_core.h"
#include "input_common/main.h"
#include "network/network.h"
#include "sdl_config.h"
#include "video_core/gpu.h"
#include "video_core/rasterizer_interface.h"
#include "video_core/renderer_base.h"
#include "yuzu_cmd/emu_window/emu_window_sdl3.h"
#ifdef HAS_OPENGL
#include "yuzu_cmd/emu_window/emu_window_sdl3_gl.h"
#endif
#include "yuzu_cmd/emu_window/emu_window_sdl3_null.h"
#include "yuzu_cmd/emu_window/emu_window_sdl3_vk.h"

#ifdef _WIN32
// windows.h needs to be included before shellapi.h
#include <windows.h>
#include <shellapi.h>
#include "common/windows/timer_resolution.h"
#include "yinglong_software_keyboard.h"
#endif

#ifdef _WIN32
extern "C" {
// tells Nvidia and AMD drivers to use the dedicated GPU by default on laptops with switchable
// graphics
__declspec(dllexport) unsigned long NvOptimusEnablement = 0x00000001;
__declspec(dllexport) int AmdPowerXpressRequestHighPerformance = 1;
}
#endif

static void OnStateChanged(const Network::RoomMember::State& state) {
    switch (state) {
    case Network::RoomMember::State::Idle:
        LOG_DEBUG(Network, "Network is idle");
        break;
    case Network::RoomMember::State::Joining:
        LOG_DEBUG(Network, "Connection sequence to room started");
        break;
    case Network::RoomMember::State::Joined:
        LOG_DEBUG(Network, "Successfully joined to the room");
        break;
    case Network::RoomMember::State::Moderator:
        LOG_DEBUG(Network, "Successfully joined the room as a moderator");
        break;
    default:
        break;
    }
}

static void OnNetworkError(const Network::RoomMember::Error& error) {
    switch (error) {
    case Network::RoomMember::Error::LostConnection:
        LOG_DEBUG(Network, "Lost connection to the room");
        break;
    case Network::RoomMember::Error::CouldNotConnect:
        LOG_ERROR(Network, "Error: Could not connect");
        exit(1);
    case Network::RoomMember::Error::NameCollision:
        LOG_ERROR(
            Network,
            "You tried to use the same nickname as another user that is connected to the Room");
        exit(1);
    case Network::RoomMember::Error::IpCollision:
        LOG_ERROR(Network, "You tried to use the same fake IP-Address as another user that is "
                           "connected to the Room");
        exit(1);
    case Network::RoomMember::Error::WrongPassword:
        LOG_ERROR(Network, "Room replied with: Wrong password");
        exit(1);
    case Network::RoomMember::Error::WrongVersion:
        LOG_ERROR(Network,
                  "You are using a different version than the room you are trying to connect to");
        exit(1);
    case Network::RoomMember::Error::RoomIsFull:
        LOG_ERROR(Network, "The room is full");
        exit(1);
    case Network::RoomMember::Error::HostKicked:
        LOG_ERROR(Network, "You have been kicked by the host");
        break;
    case Network::RoomMember::Error::HostBanned:
        LOG_ERROR(Network, "You have been banned by the host");
        break;
    case Network::RoomMember::Error::UnknownError:
        LOG_ERROR(Network, "UnknownError");
        break;
    case Network::RoomMember::Error::PermissionDenied:
        LOG_ERROR(Network, "PermissionDenied");
        break;
    case Network::RoomMember::Error::NoSuchUser:
        LOG_ERROR(Network, "NoSuchUser");
        break;
    }
}

static void OnMessageReceived(const Network::ChatEntry& msg) {
    std::cout << std::endl << msg.nickname << ": " << msg.message << std::endl << std::endl;
}

static void OnStatusMessageReceived(const Network::StatusMessageEntry& msg) {
    std::string message = [&]() {
        switch (msg.type) {
        case Network::IdMemberJoin:
            return std::format("{} has joined", msg.nickname);
        case Network::IdMemberLeave:
            return std::format("{} has left", msg.nickname);
        case Network::IdMemberKicked:
            return std::format("{} has been kicked", msg.nickname);
        case Network::IdMemberBanned:
            return std::format("{} has been banned", msg.nickname);
        case Network::IdAddressUnbanned:
            return std::format("{} has been unbanned", msg.nickname);
        default:
            return std::string{};
        }
    }();
    if (!message.empty())
        std::cout << std::endl << "* " << message << std::endl << std::endl;
}

namespace {

std::string Base64Encode(const std::vector<u8>& data) {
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

std::string JsonEscapeSimple(const std::string& text) {
    std::string out;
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
                out += ' ';
            } else {
                out += ch;
            }
        }
    }
    return out;
}

/// 读取游戏元数据（NACP 标题 + 封面），只依赖 Eden 自己的 loader。
SDL_AppResult DumpMeta(const std::string& path, const std::string& output_path) {
    Core::System system;
    system.Initialize();
    system.SetFilesystem(std::make_shared<FileSys::RealVfsFilesystem>());
    system.GetFileSystemController().CreateFactories(*system.GetFilesystem());

    const auto file = system.GetFilesystem()->OpenFile(path, FileSys::OpenMode::Read);
    if (!file) {
        std::ofstream(output_path) << "{\"error\":\"open failed\"}";
        std::exit(0);
    }

    auto loader = Loader::GetLoader(system, file);
    if (!loader) {
        std::ofstream(output_path) << "{\"error\":\"no loader\"}";
        std::exit(0);
    }

    u64 program_id = 0;
    if (loader->ReadProgramId(program_id) != Loader::ResultStatus::Success) {
        std::ofstream(output_path) << "{\"error\":\"no program id\"}";
        std::exit(0);
    }

    std::string title;
    std::vector<u8> icon;
    loader->ReadTitle(title);
    loader->ReadIcon(icon);

    std::ofstream output(output_path, std::ios::binary);
    output << "{\"title_id\":\"" << std::format("{:016X}", program_id) << "\",\"title\":\""
           << JsonEscapeSimple(title) << "\",\"icon\":\"" << Base64Encode(icon) << "\"}";
    output.close();
    std::exit(0);
}

} // namespace
struct SdlState {
    static constexpr std::size_t kNoPendingProgram = static_cast<std::size_t>(-1);

    std::unique_ptr<FileSys::ManualContentProvider> manual_provider;
    Core::System system{};
    InputCommon::InputSubsystem input_subsystem{};
    std::unique_ptr<EmuWindow_SDL3> emu_window;

    std::string game_path;
    std::atomic<std::size_t> pending_program_index{kNoPendingProgram};
};

SDL_AppResult RunEngineInputService(Core::System& system,
                                    InputCommon::InputSubsystem& input_subsystem,
                                    SdlConfig& config);
SDL_AppResult RunEngineConfigStore();

extern "C" SDL_AppResult SDL_AppInit(void **appstate, int argc, char **argv) {
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--config-store") == 0) {
            return RunEngineConfigStore();
        }
    }

    SdlState* state = new SdlState();
    *appstate = state;

    bool input_service = false;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--input-service") == 0) {
            input_service = true;
            break;
        }
    }



#ifdef _WIN32
    if (!input_service && AttachConsole(ATTACH_PARENT_PROCESS)) {
        freopen("CONOUT$", "wb", stdout);
        freopen("CONOUT$", "wb", stderr);
    }
#endif

    Common::Log::Initialize();
    Common::Log::SetColorConsoleBackendEnabled(!input_service);
    Common::Log::Start();

    for (int i = 1; i + 1 < argc; ++i) {
        if (std::strcmp(argv[i], "--export-default-config") == 0) {
            SdlConfig config{std::optional<std::string>{argv[i + 1]}};
            config.SaveAllValues();
            return SDL_APP_SUCCESS;
        }
    }

    if (input_service) {
        std::optional<std::string> input_config_path;
        for (int i = 1; i + 1 < argc; ++i) {
            if ((std::strcmp(argv[i], "-c") == 0 ||
                 std::strcmp(argv[i], "--config") == 0) &&
                argv[i + 1][0] != '\0') {
                input_config_path = argv[i + 1];
            }
        }
        SdlConfig config{input_config_path};
        return RunEngineInputService(state->system, state->input_subsystem, config);
    }

#ifdef _WIN32
    {
        int wide_count = 0;
        LPWSTR* wide_args = CommandLineToArgvW(GetCommandLineW(), &wide_count);
        if (wide_args != nullptr) {
            for (int i = 1; i + 1 < wide_count; ++i) {
                if (_wcsicmp(wide_args[i], L"--dump-meta") == 0) {
                    const std::wstring wide_path = wide_args[i + 1];
                    const int size = WideCharToMultiByte(CP_UTF8, 0, wide_path.c_str(), -1, nullptr,
                                                        0, nullptr, nullptr);
                    std::string utf8(size > 0 ? size - 1 : 0, '\0');
                    if (size > 1) {
                        WideCharToMultiByte(CP_UTF8, 0, wide_path.c_str(), -1, utf8.data(), size,
                                            nullptr, nullptr);
                    }
                    std::string out_path = utf8 + ".json";
                    for (int j = 1; j + 1 < wide_count; ++j) {
                        if (_wcsicmp(wide_args[j], L"--out") == 0) {
                            const std::wstring wide_out = wide_args[j + 1];
                            const int out_size = WideCharToMultiByte(CP_UTF8, 0, wide_out.c_str(),
                                                                     -1, nullptr, 0, nullptr, nullptr);
                            out_path.assign(out_size > 0 ? out_size - 1 : 0, '\0');
                            if (out_size > 1) {
                                WideCharToMultiByte(CP_UTF8, 0, wide_out.c_str(), -1,
                                                    out_path.data(), out_size, nullptr, nullptr);
                            }
                            break;
                        }
                    }
                    LocalFree(wide_args);
                    return DumpMeta(utf8, out_path);
                }
            }
            LocalFree(wide_args);
        }
    }
#else
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::strcmp(argv[i], "--dump-meta") == 0) {
            return DumpMeta(argv[i + 1]);
        }
    }
#endif
    int option_index = 0;
#ifdef _WIN32
    int argc_w;
    auto argv_w = CommandLineToArgvW(GetCommandLineW(), &argc_w);
    if (argv_w == nullptr) {
        LOG_CRITICAL(Frontend, "Failed to get command line arguments");
        return SDL_APP_FAILURE;
    }
#else
    wchar_t **argv_w = nullptr;
#endif
    Core::LaunchParams lp = Core::ParseLaunchParams(state->system, argc, argv, argv_w);
#ifdef _WIN32
    LocalFree(argv_w);
#endif
    SdlConfig config{lp.config_path};
    if (const char* selection_path = std::getenv("YINGLONG_CHEAT_CTRL");
        selection_path != nullptr) {
        // The frontend drives cheat state itself; always start with every cheat off.
        Settings::values.enable_cheats_by_default.SetValue(false);
        std::ifstream selection(selection_path);
        std::vector<std::string> selected_cheats;
        std::string name;
        while (std::getline(selection, name)) {
            if (!name.empty() && name.back() == '\r') {
                name.pop_back();
            }
            const auto first = name.find_first_not_of(" \t");
            if (first == std::string::npos) {
                continue;
            }
            const auto last = name.find_last_not_of(" \t");
            selected_cheats.emplace_back(name.substr(first, last - first + 1));
        }
        Core::Memory::TextCheatParser::SetSelectedCheats(std::move(selected_cheats));
    }

    Core::ApplyLaunchParams(lp);

    if (lp.print_help || lp.print_version) {
        return SDL_APP_SUCCESS;
    }

    if (lp.filepath.empty()) {
        LOG_CRITICAL(Frontend, "Failed to load ROM: No ROM specified");
        return SDL_APP_FAILURE;
    }

    state->game_path = lp.filepath;
    state->system.Initialize();
#ifdef _WIN32
    Yinglong::RegisterSoftwareKeyboard(state->system);
#endif
    state->system.RegisterExecuteProgramCallback([state](std::size_t program_index) {
        state->pending_program_index.store(program_index, std::memory_order_release);
    });

    // Apply the command line arguments
    state->system.ApplySettings();

    switch (Settings::values.renderer_backend.GetValue()) {
#ifdef HAS_OPENGL
    case Settings::RendererBackend::OpenGL_GLSL:
    case Settings::RendererBackend::OpenGL_GLASM:
    case Settings::RendererBackend::OpenGL_SPIRV:
        state->emu_window = std::make_unique<EmuWindow_SDL3_GL>(&state->input_subsystem, state->system, lp.fullscreen);
        break;
#endif
    case Settings::RendererBackend::Vulkan:
        state->emu_window = std::make_unique<EmuWindow_SDL3_VK>(&state->input_subsystem, state->system, lp.fullscreen);
        break;
    case Settings::RendererBackend::Null:
        state->emu_window = std::make_unique<EmuWindow_SDL3_Null>(&state->input_subsystem, state->system, lp.fullscreen);
        break;
    default:
        LOG_CRITICAL(Frontend, "Invalid renderer backend");
        return SDL_APP_FAILURE;
    }

#ifdef _WIN32
    Common::Windows::SetCurrentTimerResolutionToMaximum();
    state->system.CoreTiming().SetTimerResolutionNs(Common::Windows::GetCurrentTimerResolution());
#endif

    state->system.SetContentProvider(std::make_unique<FileSys::ContentProviderUnion>());
    state->system.SetFilesystem(std::make_shared<FileSys::RealVfsFilesystem>());
    state->system.GetFileSystemController().CreateFactories(*state->system.GetFilesystem());
    state->system.GetUserChannel().clear();

    // Updates and DLC shipped as separate files are registered into the manual
    // provider so the patch manager can find them when the game boots.
    state->manual_provider = std::make_unique<FileSys::ManualContentProvider>();
    auto* manual_provider_ptr = state->manual_provider.get();
    state->system.RegisterContentProvider(FileSys::ContentProviderUnionSlot::FrontendManual,
                                         manual_provider_ptr);

    // Integrated gamecards/NSPs can carry update and DLC content in the same
    // container as the base application.
    if (const auto base_file =
            state->system.GetFilesystem()->OpenFile(lp.filepath, FileSys::OpenMode::Read)) {
        if (manual_provider_ptr->AddEntriesFromContainer(base_file, true)) {
            // The base entries must also be present for embedded update/DLC
            // content to resolve correctly.
            manual_provider_ptr->ClearAllEntries();
            manual_provider_ptr->AddEntriesFromContainer(base_file);
        }
    }

    const auto register_addon = [&](const std::string& path) {
        const auto file = state->system.GetFilesystem()->OpenFile(path, FileSys::OpenMode::Read);
        if (!file) {
            LOG_ERROR(Frontend, "Failed to open addon {}", path);
            return;
        }
        if (!manual_provider_ptr->AddEntriesFromContainer(file)) {
            LOG_WARNING(Frontend, "Addon has no content entries: {}", path);
        }
    };

    for (const auto& path : lp.update_paths) {
        register_addon(path);
    }
    for (const auto& path : lp.dlc_paths) {
        register_addon(path);
    }

    Service::AM::FrontendAppletParameters load_parameters{
        .applet_id = Service::AM::AppletId::Application,
    };
    const Core::SystemResultStatus load_result = state->system.Load(*state->emu_window, lp.filepath, load_parameters);
    switch (load_result) {
    case Core::SystemResultStatus::Success:
        break; // Expected case
    case Core::SystemResultStatus::ErrorGetLoader:
        LOG_CRITICAL(Frontend, "Failed to obtain loader for {}!", lp.filepath);
        return SDL_APP_FAILURE;
    case Core::SystemResultStatus::ErrorLoader:
        LOG_CRITICAL(Frontend, "Failed to load ROM!");
        return SDL_APP_FAILURE;
    case Core::SystemResultStatus::ErrorNotInitialized:
        LOG_CRITICAL(Frontend, "CPUCore not initialized");
        return SDL_APP_FAILURE;
    case Core::SystemResultStatus::ErrorVideoCore:
        LOG_CRITICAL(Frontend, "Failed to initialize VideoCore!");
        return SDL_APP_FAILURE;
    default:
        const u16 loader_id = u16(Core::SystemResultStatus::ErrorLoader);
        const u16 error_id = u16(load_result) - loader_id;
        LOG_CRITICAL(Frontend,
            "While attempting to load the ROM requested, an error occurred. Please "
            "refer to the Eden wiki for more information or the Eden discord for "
            "additional help.\n\nError Code: {:04X}-{:04X}\nError Description: {}",
            loader_id, error_id, Loader::GetResultStatusString(Loader::ResultStatus(error_id)));
        return SDL_APP_FAILURE;
    }

    if (lp.use_multiplayer) {
        if (auto member = Network::GetRoomMember().lock()) {
            member->BindOnChatMessageReceived(OnMessageReceived);
            member->BindOnStatusMessageReceived(OnStatusMessageReceived);
            member->BindOnStateChanged(OnStateChanged);
            member->BindOnError(OnNetworkError);
            LOG_DEBUG(Network, "Start connection to {}:{} with nickname {}", lp.address, lp.port, lp.nickname);
            member->Join(lp.nickname, lp.address.c_str(), lp.port, 0, Network::NoPreferredIP, lp.password);
        } else {
            LOG_ERROR(Network, "Could not access RoomMember");
            return SDL_APP_FAILURE;
        }
    }

    // Core is loaded, start the GPU (makes the GPU contexts current to this thread)
    state->system.GPU().Start();
    state->system.GetCpuManager().OnGpuReady();

    if (Settings::values.use_disk_shader_cache.GetValue()) {
        state->system.Renderer().ReadRasterizer()->LoadDiskResources(
            state->system.GetApplicationProcessProgramID(), std::stop_token{},
            [](VideoCore::LoadCallbackStage, size_t value, size_t total) {});
    }

    // don't do anything, SDL3 already exists for us :D
    state->system.RegisterExitCallback([] {});

    // QLaunch launched applications (should) now reload shader cache.
    static std::mutex shader_cache_reload_mutex;
    state->system.RegisterApplicationChangedCallback([state](u64 changed_program_id) {
        if (!Settings::values.use_disk_shader_cache.GetValue()) {
            return;
        }

        std::scoped_lock lk{shader_cache_reload_mutex};

        LOG_INFO(Frontend, "Reloading disk shader cache for {:016X}", changed_program_id);

        state->system.Pause();
        state->system.GPU().WaitForIdle();
        state->system.GPU().ObtainContext();

        state->system.Renderer().ReadRasterizer()->LoadDiskResources(
            changed_program_id, std::stop_token{},
            [](VideoCore::LoadCallbackStage, size_t, size_t) {});

        state->system.GPU().ReleaseContext();
        state->system.Run();
    });

    void(state->system.Run());
    if (state->system.DebuggerEnabled())
        state->system.InitializeDebugger();
    return SDL_APP_CONTINUE;
}
namespace {
bool ReloadProgram(SdlState* state, std::size_t program_index) {
    const u64 previous_program_id = state->system.GetApplicationProcessProgramID();

    LOG_INFO(Frontend, "ExecuteProgram requested, program_index={} previous_program_id={:016X}",
             program_index, previous_program_id);

    state->system.Pause();
    state->system.ShutdownMainProcess();

    Service::AM::FrontendAppletParameters params{
        .applet_id = Service::AM::AppletId::Application,
        .applet_type = Service::AM::AppletType::Application,
        .launch_type = Service::AM::LaunchType::ApplicationInitiated,
        .program_index = static_cast<s32>(program_index),
    };
    if (previous_program_id > static_cast<u64>(Service::AM::AppletProgramId::MaxProgramId)) {
        const u64 base_program_id = FileSys::GetBaseTitleID(previous_program_id);
        // program_id is the target title; the loader adds program_index. Keep it at the
        // base title ID so returning from program 1 to program 0 loads the launcher again.
        params.previous_program_index =
            static_cast<s32>(previous_program_id - base_program_id);
        params.program_id = base_program_id;
    }

    state->system.HIDCore().ReloadInputDevices();
    const auto result = state->system.Load(*state->emu_window, state->game_path, params);
    if (result != Core::SystemResultStatus::Success) {
        LOG_CRITICAL(Frontend, "Failed to reload program {} (Error {:#x})", program_index,
                     static_cast<u32>(result));
        return false;
    }

    state->system.SetShuttingDown(false);
    state->system.GPU().Start();
    state->system.GetCpuManager().OnGpuReady();
    if (Settings::values.use_disk_shader_cache.GetValue()) {
        state->system.Renderer().ReadRasterizer()->LoadDiskResources(
            state->system.GetApplicationProcessProgramID(), std::stop_token{},
            [](VideoCore::LoadCallbackStage, size_t, size_t) {});
    }
    state->system.Run();
    return true;
}
} // namespace
extern "C" SDL_AppResult SDL_AppIterate(void *appstate) {
    SdlState *state = (SdlState *)appstate;
    if (!state->emu_window->IsOpen()) {
        return SDL_APP_SUCCESS;
    }
#ifdef _WIN32
    Yinglong::PollHostPause(state->system);
#endif
    const std::size_t program_index = state->pending_program_index.exchange(
        SdlState::kNoPendingProgram, std::memory_order_acq_rel);
    if (program_index != SdlState::kNoPendingProgram && !ReloadProgram(state, program_index)) {
        return SDL_APP_FAILURE;
    }
    return SDL_APP_CONTINUE;
}
extern "C" SDL_AppResult SDL_AppEvent(void *appstate, SDL_Event *event) {
    SdlState *state = (SdlState *)appstate;
    state->emu_window->OnEvent(*event);
    return SDL_APP_CONTINUE;
}
extern "C" void SDL_AppQuit(void *appstate, SDL_AppResult result) {
    SdlState *state = (SdlState *)appstate;
    if (state == nullptr) {
        return;
    }
    state->system.DetachDebugger();
    if (state->system.IsPoweredOn()) {
        state->system.Pause();
        state->system.ShutdownMainProcess();
    }
    delete state;
}

#define VMA_IMPLEMENTATION
#include "video_core/vulkan_common/vma.h"
