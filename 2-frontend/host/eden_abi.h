// SPDX-License-Identifier: GPL-3.0-or-later
//
// eden_host ABI: the C surface the Flutter frontend talks to on Windows.
//
// The names and JSON shapes intentionally match JIAOLONG's ruzu_ffi so the
// existing Dart side can drive either engine. Every `char*` returned by this
// library is allocated with the library's CRT and must be released with
// `eden_free_string`.

#pragma once

#include <stdint.h>

#if defined(_WIN32)
#define EDEN_API __declspec(dllexport)
#else
#define EDEN_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define EDEN_HOST_VERSION "0.1.0-sidecar"

// Identity.
EDEN_API const char* eden_ffi_version(void);

// Embedding. `hwnd` is the top-level window of the Flutter application; the
// engine window becomes its WS_CHILD. Pass 0 to detach the engine window.
EDEN_API uint64_t eden_own_window(void);
EDEN_API int32_t eden_set_parent(uint64_t hwnd);

// Engine process: absolute path to eden-cli.exe (or any windowed engine) and,
// optionally, the ini passed as `-c`. Empty config means `-g <game>` only.
EDEN_API int32_t eden_set_profile(const char* profile_id);
EDEN_API int32_t eden_set_engine(const char* exe_path, const char* config_path);

// Updates / DLC registered into the engine before launch. `dlc_paths` is a
// newline-separated list; both may be NULL or empty.
EDEN_API int32_t eden_set_addons(const char* update_path, const char* dlc_paths);
// Spawn the engine on `game_path`. Embedded mode requires a parent window and
// reparents the engine window once it appears; plain mode leaves it top-level.
EDEN_API int32_t eden_launch(const char* game_path);
EDEN_API int32_t eden_launch_embedded(const char* game_path);

// Move/resize the embedded engine window. `x`/`y` are physical pixels relative
// to the parent client area.
EDEN_API int32_t eden_game_rect(int32_t x, int32_t y, int32_t width, int32_t height);

EDEN_API int32_t eden_hide_game(void);
EDEN_API int32_t eden_show_game(void);
EDEN_API int32_t eden_game_running(void);
EDEN_API int32_t eden_get_fps(void);
// Freeze/unfreeze emulation without closing the game.
EDEN_API int32_t eden_pause_game(void);
EDEN_API int32_t eden_resume_game(void);
// 1 while the engine is paused by eden_pause_game, 0 otherwise.
EDEN_API int32_t eden_game_paused(void);
// Software keyboard bridge used by the engine's swkbd applet.
EDEN_API char* eden_keyboard_poll(void);
EDEN_API int32_t eden_keyboard_submit(uint32_t request_id, const char* text, int32_t result);

// Ask the engine to close, then terminate it if it does not exit in time.
EDEN_API int32_t eden_stop_game(void);

// Library. `eden_scan_dir` walks `path` recursively and groups contents by
// title id. JSON: {"contents":[{"title_id","name","path","kind","version"}]}
EDEN_API char* eden_scan_dir(const char* path);

// JSON: {"title","icon"} with `icon` base64 PNG. Requires engine metadata
// support; returns NULL while unavailable.
EDEN_API char* eden_game_meta(const char* path);

// Import prod.keys / firmware into the engine data directory. Returns the
// number of files copied, or a negative value on failure.
EDEN_API int32_t eden_import_keys(const char* path);
EDEN_API int32_t eden_import_firmware(const char* path);

// JSON: {"firmware":"20.5.0","keygen":22,"keygen_hex":"16"}
// Empty firmware / keygen -1 means not installed.
EDEN_API char* eden_version_info(void);

// JSON: {"devices":[{"index","name","type"}]}
EDEN_API char* eden_list_vulkan_devices(void);

// JSON: {"devices":[{"id","guid","port","name","buttons","axes","hats"}],
//        "error": string|null}
EDEN_API char* eden_gamepad_poll(void);

// JSON: {"config","keys","nand","save","log"}
EDEN_API char* eden_config_path(void);
EDEN_API char* eden_data_dirs(void);

// List / remove installed mod and cheat packages.
EDEN_API char* eden_runtime_cheats(void);
EDEN_API int32_t eden_set_runtime_cheat(uint32_t id, int32_t enabled);
EDEN_API char* eden_list_mods(const char* title_id);
EDEN_API int32_t eden_remove_mod(const char* title_id, const char* name);
EDEN_API int32_t eden_apply_cheats(const char* title_id, const char* disabled);

// Install a LayeredFS patch directory for one title.
EDEN_API int32_t eden_install_mod(const char* title_id, const char* source);

// Real SDL controller GUIDs (one "name|guid" line per controller).
EDEN_API char* eden_list_controllers(void);

// Enumerate the programs inside one container (multi-game bundles).
EDEN_API char* eden_scan_programs(const char* path);
// Dump NACP metadata (title + icon) for `game_path` into `output_path` as JSON.
// Returns 0 on success.
EDEN_API int32_t eden_dump_meta(const char* game_path, const char* output_path);
// Open a folder (or reveal a file) with Explorer. Returns 0 on success.
EDEN_API int32_t eden_open_path(const char* path, int32_t select_file);

// Last failure, take-once: the error is cleared by reading it.
EDEN_API char* eden_last_error(void);

EDEN_API void eden_free_string(char* text);

#ifdef __cplusplus
} // extern "C"
#endif
