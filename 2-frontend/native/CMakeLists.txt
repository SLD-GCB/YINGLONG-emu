# Targets that reuse Eden's core (in-process metadata, pak tool, launcher).
# Added from Eden's CMake via YINGLONG_NATIVE_DIR.

add_library(eden_host SHARED
    ${CMAKE_CURRENT_SOURCE_DIR}/../host/eden_host.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/vma_impl.cpp
)
target_include_directories(eden_host PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../host ${CMAKE_SOURCE_DIR}/src)
target_include_directories(eden_host PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../engine)
target_compile_definitions(eden_host PRIVATE YINGLONG_WITH_CORE=1 UNICODE _UNICODE NOMINMAX)
target_link_libraries(eden_host PRIVATE core common)
target_link_libraries(eden_host PRIVATE Vulkan::Headers GPUOpen::VulkanMemoryAllocator)
target_link_libraries(eden_host PRIVATE ${PLATFORM_LIBRARIES} Threads::Threads)
target_link_libraries(eden_host PRIVATE OpenSSL::SSL OpenSSL::Crypto)
if (WIN32)
    target_link_libraries(eden_host PRIVATE user32 shell32 ole32 advapi32 userenv)
endif()

add_executable(eden_pack ${CMAKE_CURRENT_SOURCE_DIR}/../tools/eden_pack.cpp)
target_include_directories(eden_pack PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../tools)
if (WIN32)
    target_link_libraries(eden_pack PRIVATE shell32)
endif()

add_executable(yinglong_launcher WIN32
    ${CMAKE_CURRENT_SOURCE_DIR}/../launcher/launcher.cpp
    ${CMAKE_CURRENT_SOURCE_DIR}/../launcher/yinglong.rc)

if (WIN32)
    target_link_libraries(yinglong_launcher PRIVATE user32 shell32)
endif()

if (MSVC)
    target_compile_options(eden_host PRIVATE /utf-8)
    target_compile_options(eden_pack PRIVATE /utf-8)
    target_compile_options(yinglong_launcher PRIVATE /utf-8)
endif()

# 引擎侧唯一的输入服务：前端只读它的状态并发送捕获命令。
if (TARGET yuzu-cmd)
    target_sources(yuzu-cmd PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/../engine/input_service.cpp)
    target_include_directories(yuzu-cmd PRIVATE
        ${CMAKE_SOURCE_DIR}/src
        ${CMAKE_CURRENT_SOURCE_DIR}/../engine)
    if (WIN32)
        target_sources(yuzu-cmd PRIVATE
            ${CMAKE_CURRENT_SOURCE_DIR}/../engine/yinglong_software_keyboard.cpp)
    endif()
endif()

