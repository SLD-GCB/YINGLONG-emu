// SPDX-License-Identifier: GPL-3.0-or-later
//
// eden_pack：应龙运行时包的打包/校验工具（JLPK 格式）。
//
//   eden_pack pack   --input <目录> --output <pak> [--product 应龙] [--version <版本>]
//   eden_pack list   --input <pak>
//   eden_pack verify --input <pak>
//   eden_pack unpack --input <pak> --output <目录>

#include "pak_format.h"

#include <windows.h>

#include <algorithm>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <string>
#include <vector>

namespace fs = std::filesystem;

namespace {

std::string ToUtf8(const std::wstring& text) {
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

struct Options {
    std::string command;
    fs::path input;
    fs::path output;
    std::string product = "Yinglong";
    std::string version = "0.0.0";
};

bool ReadFile(const fs::path& path, std::vector<char>& data) {
    std::ifstream stream(path, std::ios::binary);
    if (!stream) {
        return false;
    }
    stream.seekg(0, std::ios::end);
    const std::streamoff size = stream.tellg();
    stream.seekg(0, std::ios::beg);
    if (size < 0) {
        return false;
    }
    data.resize(static_cast<size_t>(size));
    if (size > 0) {
        stream.read(data.data(), size);
    }
    return stream.good() || stream.eof();
}

bool WriteFile(const fs::path& path, const void* data, size_t size) {
    std::error_code ec;
    fs::create_directories(path.parent_path(), ec);
    std::ofstream stream(path, std::ios::binary | std::ios::trunc);
    if (!stream) {
        return false;
    }
    if (size > 0) {
        stream.write(static_cast<const char*>(data), static_cast<std::streamsize>(size));
    }
    return stream.good();
}

bool SafeRelativePath(const std::string& text) {
    if (text.empty() || text.find('\\') != std::string::npos) {
        return false;
    }
    if (text.front() == '/' || (text.size() > 1 && text[1] == ':')) {
        return false;
    }
    size_t start = 0;
    while (start <= text.size()) {
        const size_t end = text.find('/', start);
        const std::string part = text.substr(start, end == std::string::npos ? std::string::npos
                                                                            : end - start);
        if (part.empty() || part == "." || part == "..") {
            return false;
        }
        if (end == std::string::npos) {
            break;
        }
        start = end + 1;
    }
    return true;
}

int Pack(const Options& options) {
    if (!fs::is_directory(options.input)) {
        std::cerr << "输入目录不存在: " << options.input.string() << "\n";
        return 1;
    }

    std::vector<std::pair<std::string, fs::path>> files;
    std::error_code ec;
    for (fs::recursive_directory_iterator it(options.input, fs::directory_options::skip_permission_denied, ec), end;
         it != end; it.increment(ec)) {
        if (ec) {
            ec.clear();
            continue;
        }
        if (!it->is_regular_file(ec)) {
            continue;
        }
        const fs::path relative = fs::relative(it->path(), options.input, ec);
        if (ec) {
            ec.clear();
            continue;
        }
        std::string name = relative.generic_string();
        files.emplace_back(std::move(name), it->path());
    }
    std::sort(files.begin(), files.end());

    if (files.empty()) {
        std::cerr << "输入目录为空\n";
        return 1;
    }

    pak::Manifest manifest;
    manifest.product = options.product;
    manifest.version = options.version;
    manifest.created_unix = static_cast<uint64_t>(std::time(nullptr));

    std::vector<std::vector<char>> contents;
    contents.reserve(files.size());
    uint64_t offset = 0;
    for (const auto& [name, path] : files) {
        std::vector<char> data;
        if (!ReadFile(path, data)) {
            std::cerr << "读取失败: " << path.string() << "\n";
            return 1;
        }
        pak::Entry entry;
        entry.path = name;
        entry.size = data.size();
        entry.sha256 = pak::Sha256Hex(data.data(), data.size());
        entry.compression = "store";
        entry.offset = offset;
        entry.stored_size = data.size();
        offset += data.size();
        manifest.entries.push_back(std::move(entry));
        contents.push_back(std::move(data));
    }

    const std::string manifest_text = pak::SerializeManifest(manifest);
    const uint64_t total_len = pak::kHeaderFixed + manifest_text.size() + offset;

    std::error_code dir_error;
    fs::create_directories(options.output.parent_path(), dir_error);
    std::ofstream stream(options.output, std::ios::binary | std::ios::trunc);
    if (!stream) {
        std::cerr << "无法写入: " << options.output.string() << "\n";
        return 1;
    }

    pak::Sha256 hasher;
    const auto emit = [&](const void* data, size_t size) {
        hasher.Update(data, size);
        stream.write(static_cast<const char*>(data), static_cast<std::streamsize>(size));
    };

    emit(pak::kMagic, 8);
    const uint32_t format_version = pak::kFormatVersion;
    emit(&format_version, sizeof(format_version));
    const uint64_t manifest_len = manifest_text.size();
    emit(&manifest_len, sizeof(manifest_len));
    emit(manifest_text.data(), manifest_text.size());
    for (size_t i = 0; i < contents.size(); ++i) {
        emit(contents[i].data(), contents[i].size());
    }

    uint8_t digest[32];
    hasher.Final(digest);

    stream.write(pak::kFooterMagic, 8);
    stream.write(reinterpret_cast<const char*>(&total_len), sizeof(total_len));
    stream.write(reinterpret_cast<const char*>(digest), 32);
    if (!stream.good()) {
        std::cerr << "写入 footer 失败\n";
        return 1;
    }

    std::cout << "packed " << files.size() << " files, " << total_len / (1024 * 1024)
              << " MiB -> " << options.output.string() << "\n";
    return 0;
}

bool LoadPak(const fs::path& path, std::vector<char>& file, pak::Manifest& manifest,
             uint64_t& total_len, std::string& error) {
    if (!ReadFile(path, file)) {
        error = "无法读取 pak";
        return false;
    }
    if (file.size() < pak::kHeaderFixed + pak::kFooterLen) {
        error = "pak 太短";
        return false;
    }
    if (std::memcmp(file.data(), pak::kMagic, 8) != 0) {
        error = "magic 不匹配";
        return false;
    }
    uint32_t format_version = 0;
    std::memcpy(&format_version, file.data() + 8, sizeof(format_version));
    if (format_version != pak::kFormatVersion) {
        error = "不支持的格式版本";
        return false;
    }
    uint64_t manifest_len = 0;
    std::memcpy(&manifest_len, file.data() + 12, sizeof(manifest_len));
    if (manifest_len > file.size()) {
        error = "manifest 长度异常";
        return false;
    }

    const size_t data_start = pak::kHeaderFixed + static_cast<size_t>(manifest_len);
    const size_t footer_start = file.size() - pak::kFooterLen;
    if (data_start > footer_start) {
        error = "manifest 越界";
        return false;
    }

    const char* footer = file.data() + footer_start;
    if (std::memcmp(footer, pak::kFooterMagic, 8) != 0) {
        error = "footer magic 不匹配";
        return false;
    }
    std::memcpy(&total_len, footer + 8, sizeof(total_len));
    if (total_len != footer_start) {
        error = "total_len 与文件大小不一致";
        return false;
    }

    const std::string digest = pak::Sha256Hex(file.data(), static_cast<size_t>(total_len));
    const std::string expected = pak::ToHex(reinterpret_cast<const uint8_t*>(footer + 16), 32);
    if (digest != expected) {
        error = "整包哈希校验失败";
        return false;
    }

    pak::JsonReader reader{std::string(file.data() + pak::kHeaderFixed, manifest_len)};
    manifest = reader.ParseManifest(error);
    return error.empty();
}

int Verify(const Options& options, bool list_only) {
    std::vector<char> file;
    pak::Manifest manifest;
    uint64_t total_len = 0;
    std::string error;
    if (!LoadPak(options.input, file, manifest, total_len, error)) {
        std::cerr << "校验失败: " << error << "\n";
        return 1;
    }

    uint64_t manifest_len = 0;
    std::memcpy(&manifest_len, file.data() + 12, sizeof(manifest_len));
    const char* data = file.data() + pak::kHeaderFixed + manifest_len;

    for (const auto& entry : manifest.entries) {
        if (entry.offset + entry.stored_size > total_len) {
            std::cerr << "条目越界: " << entry.path << "\n";
            return 1;
        }
        const std::string actual = pak::Sha256Hex(data + entry.offset, entry.stored_size);
        if (actual != entry.sha256) {
            std::cerr << "文件哈希不匹配: " << entry.path << "\n";
            return 1;
        }
        if (list_only) {
            std::cout << entry.size << "\t" << entry.path << "\n";
        }
    }

    std::cout << "ok: " << manifest.product << " " << manifest.version << ", "
              << manifest.entries.size() << " files\n";
    return 0;
}

int Unpack(const Options& options) {
    std::vector<char> file;
    pak::Manifest manifest;
    uint64_t total_len = 0;
    std::string error;
    if (!LoadPak(options.input, file, manifest, total_len, error)) {
        std::cerr << "读取失败: " << error << "\n";
        return 1;
    }

    uint64_t manifest_len = 0;
    std::memcpy(&manifest_len, file.data() + 12, sizeof(manifest_len));
    const char* data = file.data() + pak::kHeaderFixed + manifest_len;

    for (const auto& entry : manifest.entries) {
        if (!SafeRelativePath(entry.path)) {
            std::cerr << "非法路径: " << entry.path << "\n";
            return 1;
        }
        if (entry.offset + entry.stored_size > total_len) {
            std::cerr << "条目越界: " << entry.path << "\n";
            return 1;
        }
        if (pak::Sha256Hex(data + entry.offset, entry.stored_size) != entry.sha256) {
            std::cerr << "文件哈希不匹配: " << entry.path << "\n";
            return 1;
        }
        if (!WriteFile(options.output / entry.path, data + entry.offset,
                       static_cast<size_t>(entry.stored_size))) {
            std::cerr << "写入失败: " << entry.path << "\n";
            return 1;
        }
    }

    std::cout << "unpacked " << manifest.entries.size() << " files -> "
              << options.output.string() << "\n";
    return 0;
}

} // namespace

int wmain(int argc, wchar_t** argv) {
    Options options;
    for (int i = 1; i < argc; ++i) {
        const std::wstring argument = argv[i];
        const auto next = [&](const wchar_t* name) -> std::wstring {
            if (i + 1 >= argc) {
                std::wcerr << name << L" 缺少参数\n";
                std::exit(1);
            }
            return argv[++i];
        };

        if (argument == L"pack" || argument == L"list" || argument == L"verify" ||
            argument == L"unpack") {
            options.command = ToUtf8(argument);
        } else if (argument == L"--input" || argument == L"-i") {
            options.input = next(L"--input");
        } else if (argument == L"--output" || argument == L"-o") {
            options.output = next(L"--output");
        } else if (argument == L"--product") {
            const std::wstring value = next(L"--product");
            options.product = ToUtf8(value);
        } else if (argument == L"--version") {
            const std::wstring value = next(L"--version");
            options.version = ToUtf8(value);
        } else {
            std::wcerr << L"未知参数: " << argument << L"\n";
            return 1;
        }
    }

    if (options.command.empty() || options.input.empty()) {
        std::cerr << "用法: eden_pack pack|list|verify|unpack --input <路径> "
                     "[--output <路径>] [--product 应龙] [--version <版本>]\n";
        return 1;
    }

    if (options.command == "pack") {
        if (options.output.empty()) {
            std::cerr << "pack 需要 --output\n";
            return 1;
        }
        return Pack(options);
    }
    if (options.command == "list") {
        return Verify(options, true);
    }
    if (options.command == "verify") {
        return Verify(options, false);
    }
    if (options.output.empty()) {
        std::cerr << "unpack 需要 --output\n";
        return 1;
    }
    return Unpack(options);
}
