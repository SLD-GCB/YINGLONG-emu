// Eden engine-side input service.
//
// The engine is the only owner/writer of controller mappings. The frontend only
// displays what this service returns and asks it to start/stop a capture.
//
// Protocol: one command per stdin line, one response per stdout line. Responses
// are prefixed with "@@YINGLONG_INPUT@@" so engine log lines can be ignored.

#include <algorithm>
#include <array>
#include <chrono>
#include <cstddef>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <optional>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

#include <SDL3/SDL_init.h>

#include "common/param_package.h"
#include "common/settings.h"
#include "common/settings_enums.h"
#include "common/settings_input.h"
#include "core/core.h"
#include "hid_core/frontend/emulated_controller.h"
#include "hid_core/hid_core.h"
#include "input_common/main.h"
#include "yuzu_cmd/sdl_config.h"

namespace {

constexpr const char* kProtocolPrefix = "@@YINGLONG_INPUT@@";
constexpr int kPlayerCount = 8;
constexpr auto kCaptureTimeout = std::chrono::milliseconds(4000);

struct CaptureState {
    bool active{};
    bool stick{};
    int player{};
    std::size_t index{};
    std::chrono::steady_clock::time_point started{};
};

void WriteResponse(const std::string& json) {
    std::cout << kProtocolPrefix << json << '\n' << std::flush;
}

std::string Quote(const std::string& text) {
    std::string out;
    out.reserve(text.size() + 2);
    out.push_back('"');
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
                out.push_back(ch);
            }
            break;
        }
    }
    out.push_back('"');
    return out;
}

std::string ErrorResponse(const std::string& message) {
    return "{\"ok\":false,\"error\":" + Quote(message) + "}";
}

std::string BuildStatusJson() {
    const auto& players = Settings::values.players.GetValue();

    std::string out;
    out.reserve(16384);
    out += "{\"ok\":true,\"buttons\":[";
    for (int i = 0; i < Settings::NativeButton::NumButtons; ++i) {
        if (i > 0) {
            out.push_back(',');
        }
        out += Quote(Settings::NativeButton::mapping[i]);
    }
    out += "],\"sticks\":[";
    for (int i = 0; i < Settings::NativeAnalog::NumAnalogs; ++i) {
        if (i > 0) {
            out.push_back(',');
        }
        out += Quote(Settings::NativeAnalog::mapping[i]);
    }
    out += "],\"multiplayer\":";
    out += Settings::values.yinglong_multiplayer_input.GetValue() ? "true" : "false";
    out += ",\"players\":[";
    for (int player = 0; player < kPlayerCount; ++player) {
        if (player > 0) {
            out.push_back(',');
        }
        const auto& input = players[player];
        out += "{\"index\":";
        out += std::to_string(player);
        out += ",\"connected\":";
        out += input.connected ? "true" : "false";
        out += ",\"buttons\":[";
        for (int i = 0; i < Settings::NativeButton::NumButtons; ++i) {
            if (i > 0) {
                out.push_back(',');
            }
            out += Quote(i < static_cast<int>(input.buttons.size()) ? input.buttons[i] : "");
        }
        out += "],\"sticks\":[";
        for (int i = 0; i < Settings::NativeAnalog::NumAnalogs; ++i) {
            if (i > 0) {
                out.push_back(',');
            }
            out += Quote(i < static_cast<int>(input.analogs.size()) ? input.analogs[i] : "");
        }
        out += "]}";
    }
    out += "]}";
    return out;
}

Core::HID::EmulatedController* GetPlayerController(Core::System& system, int player) {
    if (player < 0 || player >= kPlayerCount) {
        return nullptr;
    }
    return system.HIDCore().GetEmulatedControllerByIndex(static_cast<std::size_t>(player));
}

Common::ParamPackage MakeUnboundParam() {
    // "null" is the engine's built-in no-input device; unlike an empty mapping it survives
    // SdlConfig's keyboard fallback on reload.
    Common::ParamPackage param;
    param.Set("engine", "null");
    return param;
}

bool IsKeyboardOrMouseMapping(const std::string& serialized) {
    if (serialized.empty()) {
        // SdlConfig fills empty mappings with keyboard defaults on reload.
        return true;
    }
    return serialized.find("keyboard") != std::string::npos ||
           serialized.find("mouse") != std::string::npos;
}

void DisableKeyboardMouseInput(Core::System& system) {
    // Auto-mapping only covers the eight player slots. The remaining slots and all motion
    // mappings otherwise keep SdlConfig's keyboard defaults.
    auto& players = Settings::values.players.GetValue();
    for (std::size_t player_index = 0; player_index < players.size(); ++player_index) {
        auto* controller = system.HIDCore().GetEmulatedControllerByIndex(player_index);
        if (controller == nullptr) {
            continue;
        }
        auto& player = players[player_index];
        bool changed = false;
        for (std::size_t i = 0; i < player.buttons.size(); ++i) {
            if (IsKeyboardOrMouseMapping(player.buttons[i])) {
                controller->SetButtonParam(i, MakeUnboundParam());
                changed = true;
            }
        }
        for (std::size_t i = 0; i < player.analogs.size(); ++i) {
            if (IsKeyboardOrMouseMapping(player.analogs[i])) {
                controller->SetStickParam(i, MakeUnboundParam());
                changed = true;
            }
        }
        for (std::size_t i = 0; i < player.motions.size(); ++i) {
            if (IsKeyboardOrMouseMapping(player.motions[i])) {
                controller->SetMotionParam(i, MakeUnboundParam());
                changed = true;
            }
        }
        if (changed) {
            controller->SaveCurrentConfig();
        }
    }

    for (auto& mapping : Settings::values.debug_pad_buttons) {
        if (IsKeyboardOrMouseMapping(mapping)) {
            mapping = MakeUnboundParam().Serialize();
        }
    }
    for (auto& mapping : Settings::values.debug_pad_analogs) {
        if (IsKeyboardOrMouseMapping(mapping)) {
            mapping = MakeUnboundParam().Serialize();
        }
    }
    if (IsKeyboardOrMouseMapping(Settings::values.ringcon_analogs)) {
        Settings::values.ringcon_analogs = MakeUnboundParam().Serialize();
    }

    Settings::values.mouse_panning.SetValue(false);
    Settings::values.mouse_enabled.SetValue(false);
    Settings::values.emulate_analog_keyboard.SetValue(false);
    Settings::values.keyboard_enabled.SetValue(false);
    Settings::values.debug_pad_enabled.SetValue(false);
}

struct SdlControllerInfo {
    Common::ParamPackage device;
    std::string guid;
    int port{};
    std::string display;
};

bool IsSdlMappingForDevice(const std::string& serialized, const std::string& guid, int port) {
    if (serialized.empty()) {
        return false;
    }
    const Common::ParamPackage param{serialized};
    return param.Get("engine", "") == "sdl" && param.Get("guid", "") == guid &&
           param.Get("port", -1) == port;
}

std::optional<std::pair<std::string, int>> FindPlayerPreferredDevice(
    const Settings::PlayerInput& player) {
    struct DeviceUse {
        std::string guid;
        int port{};
        int count{};
    };
    std::vector<DeviceUse> uses;

    const auto consider = [&](const std::string& serialized) {
        if (serialized.empty()) {
            return;
        }
        const Common::ParamPackage param{serialized};
        if (param.Get("engine", "") != "sdl") {
            return;
        }
        const std::string guid = param.Get("guid", "");
        if (guid.empty()) {
            return;
        }
        const int port = param.Get("port", 0);
        for (auto& use : uses) {
            if (use.guid == guid && use.port == port) {
                ++use.count;
                return;
            }
        }
        uses.push_back({guid, port, 1});
    };
    for (const auto& button : player.buttons) {
        consider(button);
    }
    for (const auto& analog : player.analogs) {
        consider(analog);
    }
    if (uses.empty()) {
        return std::nullopt;
    }

    auto best = uses.begin();
    for (auto it = uses.begin() + 1; it != uses.end(); ++it) {
        if (it->count > best->count) {
            best = it;
        }
    }
    return std::make_pair(best->guid, best->port);
}

std::vector<SdlControllerInfo> EnumerateSdlControllers(
    InputCommon::InputSubsystem& input_subsystem) {
    input_subsystem.PumpEvents();
    std::vector<SdlControllerInfo> controllers;
    for (const auto& device : input_subsystem.GetInputDevices()) {
        if (device.Get("engine", "") != "sdl" || device.Has("guid2") ||
            !device.Has("guid") || !input_subsystem.IsController(device)) {
            continue;
        }
        const std::string guid = device.Get("guid", "");
        const int port = device.Get("port", 0);
        if (guid.empty()) {
            continue;
        }
        const bool duplicate = std::any_of(
            controllers.begin(), controllers.end(),
            [&](const SdlControllerInfo& info) { return info.guid == guid && info.port == port; });
        if (!duplicate) {
            controllers.push_back(
                {device, guid, port, device.Get("display", "")});
        }
    }

    std::sort(controllers.begin(), controllers.end(),
              [](const SdlControllerInfo& lhs, const SdlControllerInfo& rhs) {
                  if (lhs.port != rhs.port) {
                      return lhs.port < rhs.port;
                  }
                  if (lhs.guid != rhs.guid) {
                      return lhs.guid < rhs.guid;
                  }
                  return lhs.display < rhs.display;
              });
    return controllers;
}

bool IsSlSrMappingAlias(const InputCommon::ButtonMapping& mapping,
                        Settings::NativeButton::Values target) {
    using Settings::NativeButton::Values;
    Values shoulder;
    switch (target) {
    case Values::SLLeft:
    case Values::SRLeft:
        shoulder = Values::L;
        break;
    case Values::SLRight:
    case Values::SRRight:
        shoulder = Values::R;
        break;
    default:
        return false;
    }

    const auto target_it = mapping.find(target);
    if (target_it == mapping.end() || !target_it->second.Has("engine")) {
        return true;
    }
    const auto shoulder_it = mapping.find(shoulder);
    return shoulder_it != mapping.end() && shoulder_it->second.Has("engine") &&
           target_it->second.Serialize() == shoulder_it->second.Serialize();
}

std::string ApplyGlobalMapping(Core::System& system,
                               InputCommon::InputSubsystem& input_subsystem,
                               SdlConfig& config) {
    input_subsystem.PumpEvents();
    const auto old_players = Settings::values.players.GetValue();
    const auto controllers = EnumerateSdlControllers(input_subsystem);
    const bool multiplayer = Settings::values.yinglong_multiplayer_input.GetValue();

    std::vector<std::size_t> assigned;
    if (!controllers.empty()) {
        std::size_t primary = 0;
        if (const auto preferred = FindPlayerPreferredDevice(old_players[0])) {
            for (std::size_t i = 0; i < controllers.size(); ++i) {
                if (controllers[i].guid == preferred->first &&
                    controllers[i].port == preferred->second) {
                    primary = i;
                    break;
                }
            }
        }
        assigned.push_back(primary);
        if (multiplayer) {
            for (std::size_t i = 0; i < controllers.size() && assigned.size() < kPlayerCount;
                 ++i) {
                if (i != primary) {
                    assigned.push_back(i);
                }
            }
        }
    }

    // Manual supplements live on the primary pad's model; share them with other pads of the
    // same model, adapting only the device port.
    std::array<std::string, Settings::NativeButton::NumButtons> model_supplements{};
    if (!assigned.empty()) {
        const auto& primary_info = controllers[assigned[0]];
        for (int i = 0; i < Settings::NativeButton::NumButtons; ++i) {
            if (IsSdlMappingForDevice(old_players[0].buttons[i], primary_info.guid,
                                      primary_info.port)) {
                model_supplements[i] = old_players[0].buttons[i];
            }
        }
    }

    for (int player = 0; player < kPlayerCount; ++player) {
        auto* controller = GetPlayerController(system, player);
        if (controller == nullptr) {
            continue;
        }
        if (player == 0 && assigned.empty()) {
            // Leave the existing single-player mapping alone when no controller is attached.
            continue;
        }
        const auto slot = static_cast<std::size_t>(player);
        if (slot < assigned.size()) {
            const auto& info = controllers[assigned[slot]];
            const auto& old = old_players[slot];
            const auto button_mapping = input_subsystem.GetButtonMappingForDevice(info.device);
            const auto analog_mapping = input_subsystem.GetAnalogMappingForDevice(info.device);

            for (int i = 0; i < Settings::NativeButton::NumButtons; ++i) {
                const auto target = static_cast<Settings::NativeButton::Values>(i);
                Common::ParamPackage chosen = MakeUnboundParam();
                const auto it = button_mapping.find(target);
                const bool auto_available = it != button_mapping.end() &&
                                            it->second.Has("engine") &&
                                            !IsSlSrMappingAlias(button_mapping, target);
                if (auto_available) {
                    chosen = it->second;
                } else if (IsSdlMappingForDevice(old.buttons[i], info.guid, info.port)) {
                    chosen = Common::ParamPackage{old.buttons[i]};
                } else if (info.guid == controllers[assigned[0]].guid &&
                           !model_supplements[i].empty()) {
                    Common::ParamPackage adapted{model_supplements[i]};
                    adapted.Set("port", info.port);
                    chosen = adapted;
                }
                controller->SetButtonParam(static_cast<std::size_t>(i), chosen);
            }
            for (int i = 0; i < Settings::NativeAnalog::NumAnalogs; ++i) {
                const auto target = static_cast<Settings::NativeAnalog::Values>(i);
                Common::ParamPackage chosen = MakeUnboundParam();
                const auto it = analog_mapping.find(target);
                if (it != analog_mapping.end() && it->second.Has("engine")) {
                    chosen = it->second;
                } else if (IsSdlMappingForDevice(old.analogs[i], info.guid, info.port)) {
                    chosen = Common::ParamPackage{old.analogs[i]};
                }
                controller->SetStickParam(static_cast<std::size_t>(i), chosen);
            }
            controller->Connect();
            controller->SaveCurrentConfig();
        } else {
            for (int i = 0; i < Settings::NativeButton::NumButtons; ++i) {
                controller->SetButtonParam(static_cast<std::size_t>(i), MakeUnboundParam());
            }
            for (int i = 0; i < Settings::NativeAnalog::NumAnalogs; ++i) {
                controller->SetStickParam(static_cast<std::size_t>(i), MakeUnboundParam());
            }
            controller->Disconnect();
            controller->SaveCurrentConfig();
        }
    }
    DisableKeyboardMouseInput(system);
    config.SaveAllValues();

    std::string out = "{\"ok\":true,\"multiplayer\":";
    out += multiplayer ? "true" : "false";
    out += ",\"controllers\":[";
    for (std::size_t i = 0; i < assigned.size(); ++i) {
        if (i > 0) {
            out.push_back(',');
        }
        const auto& info = controllers[assigned[i]];
        out += "{\"player\":";
        out += std::to_string(i);
        out += ",\"display\":";
        out += Quote(info.display);
        out += ",\"guid\":";
        out += Quote(info.guid);
        out += ",\"port\":";
        out += std::to_string(info.port);
        out += "}";
    }
    out += "]}";
    return out;
}

std::string ApplyCapture(Core::System& system, InputCommon::InputSubsystem& input_subsystem,
                         SdlConfig& config, const CaptureState& state,
                         const Common::ParamPackage& param) {
    auto* controller = GetPlayerController(system, state.player);
    if (controller == nullptr) {
        return ErrorResponse("player controller not found");
    }

    // Manual mapping implies that this player is intended to be used.
    controller->Connect();

    if (state.stick) {
        Common::ParamPackage adjusted = param;
        if (input_subsystem.IsStickInverted(adjusted)) {
            switch (state.index) {
            case Settings::NativeAnalog::LStick: {
                const bool inverted = adjusted.Get("invert_x", "+") == "-";
                adjusted.Set("invert_x", inverted ? "+" : "-");
                break;
            }
            case Settings::NativeAnalog::RStick: {
                const bool inverted = adjusted.Get("invert_y", "+") == "-";
                adjusted.Set("invert_y", inverted ? "+" : "-");
                break;
            }
            default:
                break;
            }
        }
        controller->SetStickParam(state.index, adjusted);
    } else {
        controller->SetButtonParam(state.index, param);
    }

    controller->SaveCurrentConfig();
    config.SaveAllValues();
    return "{\"ok\":true,\"state\":\"captured\",\"param\":" + Quote(param.Serialize()) + "}";
}

std::string ClearBinding(Core::System& system, SdlConfig& config, int player, bool stick,
                         std::size_t index) {
    auto* controller = GetPlayerController(system, player);
    if (controller == nullptr) {
        return ErrorResponse("player controller not found");
    }
    if (stick) {
        if (index >= Settings::NativeAnalog::NumAnalogs) {
            return ErrorResponse("stick index out of range");
        }
        controller->SetStickParam(index, MakeUnboundParam());
    } else {
        if (index >= Settings::NativeButton::NumButtons) {
            return ErrorResponse("button index out of range");
        }
        controller->SetButtonParam(index, MakeUnboundParam());
    }
    controller->SaveCurrentConfig();
    config.SaveAllValues();
    return "{\"ok\":true}";
}

bool ReadPlayerKindIndex(std::istringstream& iss, int& player, bool& stick, std::size_t& index) {
    std::string kind;
    int parsed_index = -1;
    if (!(iss >> player >> kind >> parsed_index) || parsed_index < 0) {
        return false;
    }
    if (kind == "button") {
        stick = false;
        if (parsed_index >= Settings::NativeButton::NumButtons) {
            return false;
        }
    } else if (kind == "stick") {
        stick = true;
        if (parsed_index >= Settings::NativeAnalog::NumAnalogs) {
            return false;
        }
    } else {
        return false;
    }
    if (player < 0 || player >= kPlayerCount) {
        return false;
    }
    index = static_cast<std::size_t>(parsed_index);
    return true;
}

} // namespace

// Engine-owned config store. The frontend never writes the engine INI itself;
// it sends the file path (first line, UTF-8) followed by the full INI content.
SDL_AppResult RunEngineConfigStore() {
    std::string path_line;
    if (!std::getline(std::cin, path_line)) {
        return SDL_APP_FAILURE;
    }
    if (!path_line.empty() && path_line.back() == '\r') {
        path_line.pop_back();
    }
    const std::string content((std::istreambuf_iterator<char>(std::cin)),
                              std::istreambuf_iterator<char>());

    std::error_code ec;
    const std::filesystem::path target = std::filesystem::u8path(path_line);
    if (target.empty()) {
        return SDL_APP_FAILURE;
    }
    std::filesystem::create_directories(target.parent_path(), ec);
    if (ec) {
        return SDL_APP_FAILURE;
    }
    std::filesystem::path temp = target;
    temp += ".tmp";
    {
        std::ofstream output(temp, std::ios::binary | std::ios::trunc);
        if (!output) {
            return SDL_APP_FAILURE;
        }
        output.write(content.data(), static_cast<std::streamsize>(content.size()));
        if (!output) {
            return SDL_APP_FAILURE;
        }
    }
    std::filesystem::remove(target, ec);
    std::filesystem::rename(temp, target, ec);
    if (ec) {
        std::filesystem::remove(temp, ec);
        return SDL_APP_FAILURE;
    }
    return SDL_APP_SUCCESS;
}

SDL_AppResult RunEngineInputService(Core::System& system,
                                    InputCommon::InputSubsystem& input_subsystem,
                                    SdlConfig& config) {
    input_subsystem.Initialize();
    system.HIDCore().ReloadInputDevices();

    CaptureState capture{};
    std::string line;
    while (std::getline(std::cin, line)) {
        if (!line.empty() && line.back() == '\r') {
            line.pop_back();
        }
        std::istringstream iss(line);
        std::string command;
        iss >> command;

        if (command == "STATUS") {
            WriteResponse(BuildStatusJson());
        } else if (command == "BEGIN") {
            int player = -1;
            bool stick = false;
            std::size_t index = 0;
            if (!ReadPlayerKindIndex(iss, player, stick, index)) {
                WriteResponse(ErrorResponse("invalid BEGIN"));
                continue;
            }
            if (capture.active) {
                WriteResponse(ErrorResponse("capture already active"));
                continue;
            }
            input_subsystem.BeginMapping(stick ? InputCommon::Polling::InputType::Stick
                                               : InputCommon::Polling::InputType::Button);
            capture = CaptureState{.active = true,
                                   .stick = stick,
                                   .player = player,
                                   .index = index,
                                   .started = std::chrono::steady_clock::now()};
            WriteResponse("{\"ok\":true,\"state\":\"waiting\"}");
        } else if (command == "POLL") {
            if (!capture.active) {
                WriteResponse("{\"ok\":true,\"state\":\"idle\"}");
                continue;
            }
            input_subsystem.PumpEvents();
            const Common::ParamPackage param = input_subsystem.GetNextInput();
            if (param.Has("engine")) {
                input_subsystem.StopMapping();
                const CaptureState finished = capture;
                capture = CaptureState{};
                WriteResponse(ApplyCapture(system, input_subsystem, config, finished, param));
            } else if (std::chrono::steady_clock::now() - capture.started > kCaptureTimeout) {
                input_subsystem.StopMapping();
                capture = CaptureState{};
                WriteResponse("{\"ok\":true,\"state\":\"timeout\"}");
            } else {
                WriteResponse("{\"ok\":true,\"state\":\"waiting\"}");
            }
        } else if (command == "CANCEL") {
            if (capture.active) {
                input_subsystem.StopMapping();
                capture = CaptureState{};
            }
            WriteResponse("{\"ok\":true,\"state\":\"cancelled\"}");
        } else if (command == "CLEAR") {
            int player = -1;
            bool stick = false;
            std::size_t index = 0;
            if (!ReadPlayerKindIndex(iss, player, stick, index)) {
                WriteResponse(ErrorResponse("invalid CLEAR"));
                continue;
            }
            WriteResponse(ClearBinding(system, config, player, stick, index));
        } else if (command == "MULTIPLAYER") {
            std::string value;
            if (!(iss >> value) ||
                (value != "on" && value != "true" && value != "1" && value != "off" &&
                 value != "false" && value != "0")) {
                WriteResponse(ErrorResponse("invalid MULTIPLAYER"));
                continue;
            }
            const bool enabled = value == "on" || value == "true" || value == "1";
            Settings::values.yinglong_multiplayer_input.SetValue(enabled);
            config.SaveAllValues();
            WriteResponse(std::string("{\"ok\":true,\"multiplayer\":") +
                          (enabled ? "true" : "false") + "}");
        } else if (command == "APPLY") {
            WriteResponse(ApplyGlobalMapping(system, input_subsystem, config));
        } else if (command == "PING") {
            WriteResponse("{\"ok\":true,\"state\":\"pong\"}");
        } else if (command == "QUIT") {
            if (capture.active) {
                input_subsystem.StopMapping();
            }
            WriteResponse("{\"ok\":true}");
            break;
        } else if (command.empty()) {
            continue;
        } else {
            WriteResponse(ErrorResponse("unknown command"));
        }
    }

    if (capture.active) {
        input_subsystem.StopMapping();
    }
    return SDL_APP_SUCCESS;
}
