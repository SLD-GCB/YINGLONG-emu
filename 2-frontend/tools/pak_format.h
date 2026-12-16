// SPDX-License-Identifier: GPL-3.0-or-later
//
// 运行时包格式，与蛟龙的 JLPK 保持一致：
//
//   magic[8]        "JLPK0001"
//   u32             format_version = 1
//   u64             manifest_len
//   manifest        UTF-8 JSON
//   data            每个文件的数据首尾相接（本工具写 store，不压缩）
//   footer:
//     magic[8]      "JLPKEND1"
//     u64           total_len（header + manifest + data）
//     u8[32]        sha256(前 total_len 字节)
//
// manifest 条目记录路径、原始大小、原始 SHA-256、压缩方式、相对 data 的偏移
// 和存储大小；启动器先校验整包哈希，再逐文件校验，避免半包和篡改。

#pragma once

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace pak {

constexpr char kMagic[9] = "JLPK0001";
constexpr char kFooterMagic[9] = "JLPKEND1";
constexpr uint32_t kFormatVersion = 1;
constexpr size_t kHeaderFixed = 8 + 4 + 8;
constexpr size_t kFooterLen = 8 + 8 + 32;

// ------------------------------------------------------------------ SHA-256

class Sha256 {
public:
    Sha256() { Reset(); }

    void Reset() {
        length_ = 0;
        buffer_size_ = 0;
        state_[0] = 0x6a09e667u;
        state_[1] = 0xbb67ae85u;
        state_[2] = 0x3c6ef372u;
        state_[3] = 0xa54ff53au;
        state_[4] = 0x510e527fu;
        state_[5] = 0x9b05688cu;
        state_[6] = 0x1f83d9abu;
        state_[7] = 0x5be0cd19u;
    }

    void Update(const void* data, size_t size) {
        const auto* bytes = static_cast<const uint8_t*>(data);
        length_ += size;
        while (size > 0) {
            const size_t take = std::min(size, 64 - buffer_size_);
            std::memcpy(buffer_ + buffer_size_, bytes, take);
            buffer_size_ += take;
            bytes += take;
            size -= take;
            if (buffer_size_ == 64) {
                Transform(buffer_);
                buffer_size_ = 0;
            }
        }
    }

    void Final(uint8_t out[32]) {
        const uint64_t bit_length = length_ * 8;
        uint8_t pad[64] = {0x80};
        const size_t pad_size = buffer_size_ < 56 ? 64 - buffer_size_ : 128 - buffer_size_;
        Update(pad, pad_size - 8);

        uint8_t length_bytes[8];
        for (int i = 0; i < 8; ++i) {
            length_bytes[7 - i] = static_cast<uint8_t>(bit_length >> (i * 8));
        }
        Update(length_bytes, 8);

        for (int i = 0; i < 8; ++i) {
            out[i * 4 + 0] = static_cast<uint8_t>(state_[i] >> 24);
            out[i * 4 + 1] = static_cast<uint8_t>(state_[i] >> 16);
            out[i * 4 + 2] = static_cast<uint8_t>(state_[i] >> 8);
            out[i * 4 + 3] = static_cast<uint8_t>(state_[i]);
        }
    }

private:
    static uint32_t Rotate(uint32_t value, int bits) {
        return (value >> bits) | (value << (32 - bits));
    }

    void Transform(const uint8_t block[64]) {
        static const uint32_t k[64] = {
            0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u, 0x3956c25bu, 0x59f111f1u,
            0x923f82a4u, 0xab1c5ed5u, 0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
            0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u, 0xe49b69c1u, 0xefbe4786u,
            0x0fc19dc6u, 0x240ca1ccu, 0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
            0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u, 0xc6e00bf3u, 0xd5a79147u,
            0x06ca6351u, 0x14292967u, 0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
            0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u, 0xa2bfe8a1u, 0xa81a664bu,
            0xc24b8b70u, 0xc76c51a3u, 0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
            0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u, 0x391c0cb3u, 0x4ed8aa4au,
            0x5b9cca4fu, 0x682e6ff3u, 0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
            0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u,
        };

        uint32_t w[64];
        for (int i = 0; i < 16; ++i) {
            w[i] = (static_cast<uint32_t>(block[i * 4]) << 24) |
                   (static_cast<uint32_t>(block[i * 4 + 1]) << 16) |
                   (static_cast<uint32_t>(block[i * 4 + 2]) << 8) |
                   (static_cast<uint32_t>(block[i * 4 + 3]));
        }
        for (int i = 16; i < 64; ++i) {
            const uint32_t s0 = Rotate(w[i - 15], 7) ^ Rotate(w[i - 15], 18) ^ (w[i - 15] >> 3);
            const uint32_t s1 = Rotate(w[i - 2], 17) ^ Rotate(w[i - 2], 19) ^ (w[i - 2] >> 10);
            w[i] = w[i - 16] + s0 + w[i - 7] + s1;
        }

        uint32_t a = state_[0], b = state_[1], c = state_[2], d = state_[3];
        uint32_t e = state_[4], f = state_[5], g = state_[6], h = state_[7];

        for (int i = 0; i < 64; ++i) {
            const uint32_t s1 = Rotate(e, 6) ^ Rotate(e, 11) ^ Rotate(e, 25);
            const uint32_t ch = (e & f) ^ (~e & g);
            const uint32_t temp1 = h + s1 + ch + k[i] + w[i];
            const uint32_t s0 = Rotate(a, 2) ^ Rotate(a, 13) ^ Rotate(a, 22);
            const uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
            const uint32_t temp2 = s0 + maj;
            h = g;
            g = f;
            f = e;
            e = d + temp1;
            d = c;
            c = b;
            b = a;
            a = temp1 + temp2;
        }

        state_[0] += a;
        state_[1] += b;
        state_[2] += c;
        state_[3] += d;
        state_[4] += e;
        state_[5] += f;
        state_[6] += g;
        state_[7] += h;
    }

    uint32_t state_[8]{};
    uint64_t length_ = 0;
    uint8_t buffer_[64]{};
    size_t buffer_size_ = 0;
};

inline std::string ToHex(const uint8_t* bytes, size_t size) {
    static const char* digits = "0123456789abcdef";
    std::string text;
    text.reserve(size * 2);
    for (size_t i = 0; i < size; ++i) {
        text.push_back(digits[bytes[i] >> 4]);
        text.push_back(digits[bytes[i] & 0x0F]);
    }
    return text;
}

inline std::string Sha256Hex(const void* data, size_t size) {
    Sha256 hasher;
    hasher.Update(data, size);
    uint8_t digest[32];
    hasher.Final(digest);
    return ToHex(digest, 32);
}

// ------------------------------------------------------------------- JSON

inline std::string JsonEscape(const std::string& text) {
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
            out += ch;
        }
    }
    return out;
}

struct Entry {
    std::string path;
    uint64_t size = 0;
    std::string sha256;
    std::string compression = "store";
    uint64_t offset = 0;
    uint64_t stored_size = 0;
};

struct Manifest {
    std::string product;
    std::string version;
    uint64_t created_unix = 0;
    std::vector<Entry> entries;
};

inline std::string SerializeManifest(const Manifest& manifest) {
    std::string json = "{\"product\":\"" + JsonEscape(manifest.product) + "\",\"version\":\"" +
                       JsonEscape(manifest.version) +
                       "\",\"created_unix\":" + std::to_string(manifest.created_unix) +
                       ",\"entries\":[";
    for (size_t i = 0; i < manifest.entries.size(); ++i) {
        const Entry& entry = manifest.entries[i];
        if (i != 0) {
            json += ',';
        }
        json += "{\"path\":\"" + JsonEscape(entry.path) + "\",\"size\":" +
                std::to_string(entry.size) + ",\"sha256\":\"" + entry.sha256 +
                "\",\"compression\":\"" + JsonEscape(entry.compression) + "\",\"offset\":" +
                std::to_string(entry.offset) + ",\"stored_size\":" +
                std::to_string(entry.stored_size) + "}";
    }
    json += "]}";
    return json;
}

// 只解析本格式用到的 JSON 子集：对象、数组、字符串、无符号整数。
class JsonReader {
public:
    explicit JsonReader(std::string text) : text_(std::move(text)) {}

    Manifest ParseManifest(std::string& error) {
        Manifest manifest;
        SkipSpace();
        if (!Expect('{')) {
            error = "manifest 不是对象";
            return manifest;
        }
        for (;;) {
            SkipSpace();
            if (Peek() == '}') {
                ++pos_;
                break;
            }
            std::string key;
            if (!ParseString(key)) {
                error = "manifest 键解析失败";
                return manifest;
            }
            SkipSpace();
            if (!Expect(':')) {
                error = "manifest 缺少冒号";
                return manifest;
            }
            SkipSpace();
            if (key == "entries") {
                if (!ParseEntries(manifest, error)) {
                    return manifest;
                }
            } else if (key == "product") {
                ParseString(manifest.product);
            } else if (key == "version") {
                ParseString(manifest.version);
            } else if (key == "created_unix") {
                ParseUint(manifest.created_unix);
            } else {
                SkipValue();
            }
            SkipSpace();
            if (Peek() == ',') {
                ++pos_;
            }
        }
        error.clear();
        return manifest;
    }

private:
    bool ParseEntries(Manifest& manifest, std::string& error) {
        if (!Expect('[')) {
            error = "entries 不是数组";
            return false;
        }
        for (;;) {
            SkipSpace();
            if (Peek() == ']') {
                ++pos_;
                return true;
            }
            if (!Expect('{')) {
                error = "entry 不是对象";
                return false;
            }
            Entry entry;
            for (;;) {
                SkipSpace();
                if (Peek() == '}') {
                    ++pos_;
                    break;
                }
                std::string key;
                if (!ParseString(key)) {
                    error = "entry 键解析失败";
                    return false;
                }
                SkipSpace();
                if (!Expect(':')) {
                    error = "entry 缺少冒号";
                    return false;
                }
                SkipSpace();
                if (key == "path") {
                    ParseString(entry.path);
                } else if (key == "sha256") {
                    ParseString(entry.sha256);
                } else if (key == "compression") {
                    ParseString(entry.compression);
                } else if (key == "size") {
                    ParseUint(entry.size);
                } else if (key == "offset") {
                    ParseUint(entry.offset);
                } else if (key == "stored_size") {
                    ParseUint(entry.stored_size);
                } else {
                    SkipValue();
                }
                SkipSpace();
                if (Peek() == ',') {
                    ++pos_;
                }
            }
            manifest.entries.push_back(std::move(entry));
            SkipSpace();
            if (Peek() == ',') {
                ++pos_;
            }
        }
    }

    char Peek() const { return pos_ < text_.size() ? text_[pos_] : '\0'; }

    void SkipSpace() {
        while (pos_ < text_.size()) {
            const char ch = text_[pos_];
            if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
                ++pos_;
            } else {
                break;
            }
        }
    }

    bool Expect(char expected) {
        if (Peek() != expected) {
            return false;
        }
        ++pos_;
        return true;
    }

    bool ParseString(std::string& out) {
        if (!Expect('"')) {
            return false;
        }
        out.clear();
        while (pos_ < text_.size()) {
            const char ch = text_[pos_++];
            if (ch == '"') {
                return true;
            }
            if (ch == '\\' && pos_ < text_.size()) {
                const char esc = text_[pos_++];
                switch (esc) {
                case 'n':
                    out.push_back('\n');
                    break;
                case 'r':
                    out.push_back('\r');
                    break;
                case 't':
                    out.push_back('\t');
                    break;
                default:
                    out.push_back(esc);
                }
                continue;
            }
            out.push_back(ch);
        }
        return false;
    }

    bool ParseUint(uint64_t& out) {
        out = 0;
        bool any = false;
        while (pos_ < text_.size() && text_[pos_] >= '0' && text_[pos_] <= '9') {
            out = out * 10 + static_cast<uint64_t>(text_[pos_] - '0');
            ++pos_;
            any = true;
        }
        return any;
    }

    void SkipValue() {
        SkipSpace();
        const char ch = Peek();
        if (ch == '"') {
            std::string ignored;
            ParseString(ignored);
        } else if (ch == '{' || ch == '[') {
            const char open = ch;
            const char close = ch == '{' ? '}' : ']';
            int depth = 0;
            while (pos_ < text_.size()) {
                const char current = text_[pos_++];
                if (current == open) {
                    ++depth;
                } else if (current == close) {
                    if (--depth == 0) {
                        return;
                    }
                }
            }
        } else {
            while (pos_ < text_.size() && text_[pos_] != ',' && text_[pos_] != '}' &&
                   text_[pos_] != ']') {
                ++pos_;
            }
        }
    }

    std::string text_;
    size_t pos_ = 0;
};

} // namespace pak
