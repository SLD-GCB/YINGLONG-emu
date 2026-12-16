#include <windows.h>
#include <cstdint>
#include <cstdio>
using OpenFn = int32_t (*)(const char*, int32_t);
using ErrorFn = char* (*)();
using FreeFn = void (*)(char*);
int main(int argc, char** argv) {
    HMODULE lib = LoadLibraryW(L"eden_host.dll");
    if (!lib) { std::printf("no dll\n"); return 1; }
    auto open = reinterpret_cast<OpenFn>(GetProcAddress(lib, "eden_open_path"));
    auto last_error = reinterpret_cast<ErrorFn>(GetProcAddress(lib, "eden_last_error"));
    auto free_string = reinterpret_cast<FreeFn>(GetProcAddress(lib, "eden_free_string"));
    if (!open) { std::printf("no export\n"); return 1; }
    const char* target = argc > 1 ? argv[1] : "C:\\Windows";
    const int code = open(target, 0);
    std::printf("code=%d\n", code);
    if (code != 0 && last_error) {
        char* text = last_error();
        std::printf("error=%s\n", text ? text : "");
        if (text) free_string(text);
    }
    return 0;
}
