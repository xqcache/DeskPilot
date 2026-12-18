set(mic "${out}/DeskPilotMic.driver")
set(bin "${mic}/Contents/MacOS/DeskPilotMic")
set(compiler xcrun --sdk macosx clang++ -std=c++17 -mmacosx-version-min=14.0 -Wall -Wextra)
set(frameworks -framework CoreAudio -framework CoreFoundation)
set(arch)
if(config STREQUAL "release")
    set(arch -arch arm64 -arch x86_64)
endif()
add_custom_command(OUTPUT "${bin}" "${mic}/Contents/Info.plist"
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${mic}/Contents/MacOS"
    COMMAND "${CMAKE_COMMAND}" -E copy Info.plist "${mic}/Contents/Info.plist"
    COMMAND ${compiler} ${arch} -O2 -fvisibility=hidden -bundle Driver.cpp ${frameworks} -o "${bin}"
    COMMAND /bin/bash "${src}/cmake/SignMic.sh" "${mic}"
    DEPENDS Driver.cpp Info.plist "${src}/cmake/SignMic.sh" ${signing_files}
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" VERBATIM)
add_custom_target(DeskPilotMic DEPENDS "${bin}" "${mic}/Contents/Info.plist" SOURCES Driver.cpp Info.plist)
set_property(DIRECTORY APPEND PROPERTY ADDITIONAL_CLEAN_FILES "${mic}")
add_custom_command(OUTPUT "${out}/check-mic"
    COMMAND ${compiler} Check.cpp ${frameworks} -o "${out}/check-mic"
    DEPENDS Check.cpp WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}" VERBATIM)
add_custom_target(testMic DEPENDS "${out}/check-mic")
add_dependencies(testMic DeskPilotMic)
add_test(NAME MicLoopback COMMAND "${out}/check-mic" "${mic}")
add_dependencies(check testMic)
if(config STREQUAL "release")
    add_custom_target(pkg
        COMMAND /bin/bash "${CMAKE_CURRENT_SOURCE_DIR}/package.sh" "${out}"
        DEPENDS DeskPilotMic SOURCES package.sh postinstall VERBATIM)
endif()
