#include <windows.h>
#include <cstdio>
using Fn = char* (*)(const char*);
using FreeFn = void (*)(char*);
int main(int argc, char** argv) {
    HMODULE lib = LoadLibraryW(L"D:\\github_code\\code\\cc++\\porject\\YINGLONG\\build-eden-vs2026\\bin\\eden_host.dll");
    if (!lib) { std::printf("no dll\n"); return 1; }
    auto fn = reinterpret_cast<Fn>(GetProcAddress(lib, "eden_scan_programs"));
    auto free_string = reinterpret_cast<FreeFn>(GetProcAddress(lib, "eden_free_string"));
    if (!fn) { std::printf("no export\n"); return 1; }
    char* json = fn(argv[1]);
    std::printf("%s\n", json ? json : "(null)");
    if (json) free_string(json);
    return 0;
}
