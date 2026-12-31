# The dedicated iOS app: SwiftUI screens in app/, connected to the emulator by native/.

set(SWIFT_SOURCES
    app/Core.swift
    app/CrossplayApp.swift
    app/EmulationView.swift
    app/LibraryView.swift
    app/MultiplayerView.swift
    app/NativeCore.swift
    app/PlayGeometry.swift
    app/SettingsView.swift
    app/TouchControls.swift
)
list(TRANSFORM SWIFT_SOURCES PREPEND "${CMAKE_CURRENT_SOURCE_DIR}/")

# Compiled to a single object with swiftc, because CMake can't mix Swift and C++ in one target.
execute_process(COMMAND xcrun --sdk iphoneos --show-sdk-path
    OUTPUT_VARIABLE IOS_SDK OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
execute_process(COMMAND xcrun --sdk iphoneos --find swiftc
    OUTPUT_VARIABLE SWIFTC OUTPUT_STRIP_TRAILING_WHITESPACE COMMAND_ERROR_IS_FATAL ANY)
get_filename_component(SWIFT_TOOLCHAIN "${SWIFTC}/../.." ABSOLUTE)

set(SWIFT_OBJECT "${CMAKE_CURRENT_BINARY_DIR}/crossplay_ui.o")
add_custom_command(
    OUTPUT "${SWIFT_OBJECT}"
    COMMAND "${SWIFTC}" -sdk "${IOS_SDK}" -target arm64-apple-ios16.0 -swift-version 5 -O
        -whole-module-optimization -parse-as-library -module-name Crossplay
        -import-objc-header "${CMAKE_CURRENT_SOURCE_DIR}/native/AZCore.h"
        -emit-object -o "${SWIFT_OBJECT}" ${SWIFT_SOURCES}
    DEPENDS ${SWIFT_SOURCES} native/AZCore.h
    COMMENT "Compiling the Swift screens"
    VERBATIM
)
set_source_files_properties("${SWIFT_OBJECT}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

add_executable(crossplay
    native/AZCore.h
    native/AZCore.mm
    native/crash_log.h
    native/crash_log.mm
    native/moltenvk_link.c
    native/titles.cpp
    native/titles.h
    ${PROJECT_SOURCE_DIR}/src/citra_libretro/room_client.cpp
    ${PROJECT_SOURCE_DIR}/src/citra_libretro/room_client.h
    "${SWIFT_OBJECT}"
)
set_target_properties(crossplay PROPERTIES OUTPUT_NAME NakGakEMU)
set_source_files_properties(native/AZCore.mm native/crash_log.mm PROPERTIES COMPILE_OPTIONS "-fobjc-arc")

target_link_libraries(crossplay PRIVATE
    citra_common citra_core input_common network audio_core video_core
    Boost::boost cryptopp ${PLATFORM_LIBRARIES} Threads::Threads
    "-framework AVFAudio" "-framework AudioToolbox" "-framework CoreGraphics"
    "-framework Foundation" "-framework IOKit" "-framework Metal" "-framework QuartzCore"
    "-framework SwiftUI" "-framework UIKit"
)
target_link_options(crossplay PRIVATE
    "-L${IOS_SDK}/usr/lib/swift"
    "-L${SWIFT_TOOLCHAIN}/lib/swift/iphoneos"
    "LINKER:-rpath,/usr/lib/swift"
    # dlsym() has to find this in the app.
    "LINKER:-exported_symbol,_main"
    "LINKER:-exported_symbol,_vkGetInstanceProcAddr"
)
