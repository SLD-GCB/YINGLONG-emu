#include <windows.h>
#include <cstdio>
using ListFn = char* (*)();
using FreeFn = void (*)(char*);
int main() {
    HMODULE lib = LoadLibraryW(L"eden_host.dll");
    if (!lib) { std::printf("no dll\n"); return 1; }
    auto list = reinterpret_cast<ListFn>(GetProcAddress(lib, "eden_list_vulkan_devices"));
    auto free_string = reinterpret_cast<FreeFn>(GetProcAddress(lib, "eden_free_string"));
    if (!list) { std::printf("no export\n"); return 1; }
    char* json = list();
    std::printf("%s\n", json ? json : "(null)");
    if (json) free_string(json);
    return 0;
}
