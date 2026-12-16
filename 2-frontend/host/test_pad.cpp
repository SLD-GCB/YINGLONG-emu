// 诊断：直接调用 eden_host.dll 的手柄轮询，打印原始 JSON。
#include <windows.h>

#include <cstdio>

using PollFn = char* (*)();
using FreeFn = void (*)(char*);

int main() {
    HMODULE library = LoadLibraryW(L"eden_host.dll");
    if (library == nullptr) {
        std::printf("cannot load eden_host.dll (%lu)\n", GetLastError());
        return 1;
    }
    auto poll = reinterpret_cast<PollFn>(GetProcAddress(library, "eden_gamepad_poll"));
    auto free_string = reinterpret_cast<FreeFn>(GetProcAddress(library, "eden_free_string"));
    if (poll == nullptr || free_string == nullptr) {
        std::printf("missing export\n");
        return 1;
    }

    char* json = poll();
    std::printf("%s\n", json != nullptr ? json : "(null)");
    if (json != nullptr) {
        free_string(json);
    }
    return 0;
}
