#include <windows.h>
#include <cstdint>
#include <cstdio>
using SetEngineFn = int32_t (*)(const char*, const char*);
using DumpFn = int32_t (*)(const char*, const char*);
using ErrorFn = char* (*)();
using FreeFn = void (*)(char*);
int main(int argc, char** argv) {
    HMODULE lib = LoadLibraryW(L"eden_host.dll");
    if (!lib) { std::printf("no dll\n"); return 1; }
    auto set_engine = reinterpret_cast<SetEngineFn>(GetProcAddress(lib, "eden_set_engine"));
    auto dump = reinterpret_cast<DumpFn>(GetProcAddress(lib, "eden_dump_meta"));
    auto last_error = reinterpret_cast<ErrorFn>(GetProcAddress(lib, "eden_last_error"));
    auto free_string = reinterpret_cast<FreeFn>(GetProcAddress(lib, "eden_free_string"));
    if (!set_engine || !dump) { std::printf("no export\n"); return 1; }
    set_engine(argv[1], "");
    const int code = dump(argv[2], argv[3]);
    std::printf("code=%d\n", code);
    if (code != 0 && last_error) {
        char* text = last_error();
        std::printf("error=%s\n", text ? text : "");
        if (text) free_string(text);
    }
    return 0;
}
