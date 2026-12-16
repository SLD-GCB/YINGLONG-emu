// SPDX-License-Identifier: GPL-3.0-or-later
//
// 应龙启动器（入口程序）。
//
//   Yinglong.exe              读取同目录 Yinglong.pak，校验后解包到
//                             runtime/<版本>/，再拉起前端
//   Yinglong.exe --verify     只校验 pak
//   Yinglong.exe --extract    只解包，不启动
//   Yinglong.exe --version    打印版本

#include "../tools/pak_format.h"

#include <windows.h>
#include <shellapi.h>

#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

std::wstring utf8_to_wide(const std::string& text) {
    if (text.empty()) {
        return {};
    }
    const int size = MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, nullptr, 0);
    if (size <= 1) {
        return {};
    }
    std::wstring out(static_cast<size_t>(size - 1), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.c_str(), -1, out.data(), size);
    return out;
}

constexpr wchar_t kPakName[] = L"Yinglong.pak";
constexpr wchar_t kFrontendExe[] = L"yinglong.exe";
constexpr wchar_t kEngineExe[] = L"eden-cli.exe";
constexpr wchar_t kMarkerName[] = L".complete";

void ShowError(const std::wstring& message) {
    MessageBoxW(nullptr, message.c_str(), L"应龙", MB_OK | MB_ICONERROR);
}

std::wstring ExeDirectory() {
    wchar_t buffer[MAX_PATH * 2]{};
    GetModuleFileNameW(nullptr, buffer, MAX_PATH * 2);
    return fs::path(buffer).parent_path().wstring();
}

bool ReadAll(const fs::path& path, std::vector<char>& data) {
    std::ifstream stream(path, std::ios::binary | std::ios::ate);
    if (!stream) {
        return false;
    }
    const std::streamoff size = stream.tellg();
    if (size < 0) {
        return false;
    }
    stream.seekg(0, std::ios::beg);
    data.resize(static_cast<size_t>(size));
    if (size > 0) {
        stream.read(data.data(), size);
    }
    return true;
}

struct LoadedPak {
    std::vector<char> bytes;
    pak::Manifest manifest;
    std::string sha256;
    size_t data_start = 0;
};

bool LoadPak(const fs::path& path, LoadedPak& out_pak, std::wstring& error) {
    if (!ReadAll(path, out_pak.bytes)) {
        error = L"读不到运行时包：\n" + path.wstring();
        return false;
    }
    const auto& file = out_pak.bytes;
    if (file.size() < pak::kHeaderFixed + pak::kFooterLen) {
        error = L"运行时包不完整";
        return false;
    }
    if (std::memcmp(file.data(), pak::kMagic, 8) != 0) {
        error = L"运行时包格式不对（magic）";
        return false;
    }
    uint32_t format_version = 0;
    std::memcpy(&format_version, file.data() + 8, sizeof(format_version));
    if (format_version != pak::kFormatVersion) {
        error = L"运行时包版本不受支持";
        return false;
    }

    uint64_t manifest_len = 0;
    std::memcpy(&manifest_len, file.data() + 12, sizeof(manifest_len));
    const size_t footer_start = file.size() - pak::kFooterLen;
    const size_t data_start = pak::kHeaderFixed + static_cast<size_t>(manifest_len);
    if (data_start > footer_start) {
        error = L"运行时包索引越界";
        return false;
    }

    const char* footer = file.data() + footer_start;
    if (std::memcmp(footer, pak::kFooterMagic, 8) != 0) {
        error = L"运行时包末尾标记缺失";
        return false;
    }
    uint64_t total_len = 0;
    std::memcpy(&total_len, footer + 8, sizeof(total_len));
    if (total_len != footer_start) {
        error = L"运行时包长度不一致";
        return false;
    }

    out_pak.sha256 = pak::Sha256Hex(file.data(), static_cast<size_t>(total_len));
    const std::string expected = pak::ToHex(reinterpret_cast<const uint8_t*>(footer + 16), 32);
    if (out_pak.sha256 != expected) {
        error = L"运行时包校验失败（可能下载不完整）";
        return false;
    }

    pak::JsonReader reader{std::string(file.data() + pak::kHeaderFixed, manifest_len)};
    std::string parse_error;
    out_pak.manifest = reader.ParseManifest(parse_error);
    if (!parse_error.empty()) {
        error = L"运行时包索引解析失败";
        return false;
    }
    out_pak.data_start = data_start;
    return true;
}
bool ReadMarker(const fs::path& path, std::string& value) {
    std::ifstream stream(path, std::ios::binary);
    if (!stream) {
        return false;
    }
    std::getline(stream, value);
    return true;
}

} // namespace

int wmain(int argc, wchar_t** argv) {
    std::wstring mode = L"run";
    for (int i = 1; i < argc; ++i) {
        const std::wstring argument = argv[i];
        if (argument == L"--verify") {
            mode = L"verify";
        } else if (argument == L"--extract") {
            mode = L"extract";
        } else if (argument == L"--version") {
            std::wcout << L"Yinglong launcher 0.1.0\n";
            return 0;
        }
    }

    const fs::path base = ExeDirectory();
    const fs::path pak_path = base / kPakName;

    LoadedPak pak;
    std::wstring error;
    if (!LoadPak(pak_path, pak, error)) {
        ShowError(error);
        return 1;
    }

    if (mode == L"verify") {
        std::wcout << L"ok: " << utf8_to_wide(pak.manifest.product) << L" "
                   << utf8_to_wide(pak.manifest.version) << L", " << pak.manifest.entries.size()
                   << L" files\n";
        return 0;
    }

    const fs::path runtime_root = base / L"yinglong" / L"runtime";
    const fs::path destination = runtime_root / utf8_to_wide(pak.manifest.version);
    const fs::path marker = destination / kMarkerName;

    std::string current_marker;
    const bool up_to_date = ReadMarker(marker, current_marker) && current_marker == pak.sha256;

    if (!up_to_date) {
        std::error_code ec;
        fs::remove_all(destination, ec);
        fs::create_directories(destination, ec);
        if (ec) {
            ShowError(L"无法创建运行时目录：\n" + destination.wstring());
            return 1;
        }

        const char* data = pak.bytes.data() + pak.data_start;
        for (const auto& entry : pak.manifest.entries) {
            if (entry.compression != "store") {
                ShowError(L"不支持的压缩方式：" + utf8_to_wide(entry.compression));
                return 1;
            }
            if (entry.offset + entry.stored_size > pak.bytes.size()) {
                ShowError(L"运行时包条目越界：" + utf8_to_wide(entry.path));
                return 1;
            }
            if (pak::Sha256Hex(data + entry.offset, static_cast<size_t>(entry.stored_size)) !=
                entry.sha256) {
                ShowError(L"文件校验失败：" + utf8_to_wide(entry.path) + L"\n请重新下载。");
                return 1;
            }

            const fs::path target = destination / utf8_to_wide(entry.path);
            fs::create_directories(target.parent_path(), ec);
            std::ofstream stream(target, std::ios::binary | std::ios::trunc);
            if (!stream) {
                ShowError(L"写入失败：\n" + target.wstring());
                return 1;
            }
            stream.write(data + entry.offset, static_cast<std::streamsize>(entry.stored_size));
            if (!stream.good()) {
                ShowError(L"写入失败：\n" + target.wstring());
                return 1;
            }
        }

        std::ofstream marker_stream(marker, std::ios::binary | std::ios::trunc);
        marker_stream << pak.sha256 << "\n";
    }

    if (mode == L"extract") {
        std::wcout << L"extracted to " << destination.wstring() << L"\n";
        return 0;
    }

    const fs::path frontend = destination / kFrontendExe;
    if (!fs::exists(frontend)) {
        ShowError(L"运行时包里没有前端程序：\n" + frontend.wstring());
        return 1;
    }

    // Engine lives in a stable directory so engine data survives pak updates.
    const fs::path engine_dir = base / L"yinglong" / L"engine";
    const fs::path engine_data = engine_dir / L"user";
    std::error_code dir_error;
    fs::create_directories(engine_data, dir_error);
    for (const wchar_t* name : {L"cache\\shader", L"config", L"keys", L"load", L"log",
                                L"nand", L"sdmc", L"tas", L"dump", L"play_time",
                                L"post_preset", L"post_shader", L"screenshots", L"icons",
                                L"lossless", L"amiibo", L"crash_dumps"}) {
        fs::create_directories(engine_data / name, dir_error);
    }
    fs::create_directories(base / L"yinglong" / L"frontend", dir_error);

    for (const auto& entry : fs::directory_iterator(destination, dir_error)) {
        if (dir_error || !entry.is_regular_file()) {
            continue;
        }
        const std::wstring name = entry.path().filename().wstring();
        if (name == L"yinglong.exe" || name == L"eden_host.dll" || name == L".complete") {
            continue;
        }
        std::error_code copy_error;
        fs::copy_file(entry.path(), engine_dir / name, fs::copy_options::overwrite_existing,
                      copy_error);
    }

    SetEnvironmentVariableW(L"EDEN_ENGINE", (engine_dir / kEngineExe).wstring().c_str());
    SetEnvironmentVariableW(L"YINGLONG_ENGINE_DIR", engine_data.wstring().c_str());

    // First run: bring over the small key files so games can boot. Firmware is
    // left to the frontend's import flow (it can be several GB).
    wchar_t appdata[MAX_PATH * 2]{};
    if (GetEnvironmentVariableW(L"APPDATA", appdata, MAX_PATH * 2) > 0) {
        const fs::path legacy_keys = fs::path(appdata) / L"eden" / L"keys";
        const fs::path portable_keys = engine_data / L"keys";
        std::error_code key_error;
        if (fs::is_directory(legacy_keys, key_error)) {
            fs::create_directories(portable_keys, key_error);
            key_error.clear();
            for (const auto& entry : fs::directory_iterator(legacy_keys, key_error)) {
                if (key_error || !entry.is_regular_file()) {
                    continue;
                }
                const fs::path target = portable_keys / entry.path().filename();
                if (fs::exists(target)) {
                    continue;
                }
                std::error_code copy_error;
                fs::copy_file(entry.path(), target, copy_error);
            }
        }
    }
    SetEnvironmentVariableW(L"YINGLONG_DATA_DIR", (base / L"yinglong" / L"frontend").wstring().c_str());

    std::wstring command = L"\"" + frontend.wstring() + L"\"";
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION info{};
    if (!CreateProcessW(nullptr, command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        destination.wstring().c_str(), &startup, &info)) {
        ShowError(L"启动前端失败（" + std::to_wstring(GetLastError()) + L"）");
        return 1;
    }
    CloseHandle(info.hThread);
    CloseHandle(info.hProcess);
    return 0;
}

// GUI subsystem entry point: reuse the wide-main implementation.
int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR, int) {
    int argc = 0;
    wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    int result = 1;
    if (argv != nullptr) {
        result = wmain(argc, argv);
        LocalFree(argv);
    }
    return result;
}
