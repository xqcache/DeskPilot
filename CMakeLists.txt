cmake_minimum_required(VERSION 3.24)
project(DeskPilot LANGUAGES NONE)

if(NOT CMAKE_HOST_APPLE OR NOT CMAKE_GENERATOR STREQUAL "Ninja")
    message(FATAL_ERROR "DeskPilot requires macOS and Ninja. Use cmake --preset release or debug.")
endif()
if(NOT CMAKE_BUILD_TYPE MATCHES "^(Debug|Release)$")
    message(FATAL_ERROR "Select the debug or release preset.")
endif()
string(TOLOWER "${CMAKE_BUILD_TYPE}" config)
set(src "${CMAKE_CURRENT_SOURCE_DIR}")
set(out "${CMAKE_CURRENT_BINARY_DIR}")
set(prefix "${src}/install/${config}")
if(NOT out STREQUAL "${src}/build/${config}")
    message(FATAL_ERROR "Use cmake --preset ${config} to keep the two build trees separate.")
endif()
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
    set(CMAKE_INSTALL_PREFIX "${prefix}" CACHE PATH "DeskPilot install directory" FORCE)
endif()

# SwiftPM owns the Swift module graph. Ninja tracks the inputs of the signed bundle.
set(app "${out}/DeskPilot.app")
file(GLOB_RECURSE inputs CONFIGURE_DEPENDS
    "Sources/*.swift" "Resources/*.swift" "Resources/*.metal" "Resources/*.strings" "Resources/*.plist" "Resources/*.entitlements"
    "Resources/Artwork/*.png" "Resources/Artwork/*.svg" "Resources/Notices/*.txt")
file(GLOB signing_files CONFIGURE_DEPENDS ".signing-identity" ".local-signing/DeskPilot.cer")
list(APPEND inputs Package.swift build.sh LICENSE
    Finder/Bridge.swift Finder/Extension.swift Finder/Service.swift Finder/Host.swift)
# Removing an input must also invalidate the previously signed application.
file(GENERATE OUTPUT "${out}/bundle-inputs.txt" CONTENT "${inputs};${signing_files}\n")
add_custom_command(OUTPUT "${app}"
    COMMAND "${CMAKE_COMMAND}" -E env "APP_OUTPUT=${app}" ./build.sh "${config}"
    DEPENDS ${inputs} ${signing_files} "${out}/bundle-inputs.txt"
    COMMENT "Build and sign DeskPilot (${config})"
    WORKING_DIRECTORY "${src}" VERBATIM USES_TERMINAL)
add_custom_target(DeskPilot ALL DEPENDS "${app}" SOURCES ${inputs})
set_property(DIRECTORY APPEND PROPERTY ADDITIONAL_CLEAN_FILES
    "${app}" "${out}/swiftpm" "${out}/symbols" "${out}/universal")

enable_testing()

# Each core is type-checked without the application shell or sibling features.
# Listing the sources explicitly makes any new dependency visible in review.
set(pilot_sources "${src}/Sources/DeskPilot")
file(GLOB shared_sources CONFIGURE_DEPENDS "${pilot_sources}/Shared/*.swift")
function(check_feature name)
    add_test(NAME "Isolation.${name}"
        COMMAND xcrun swiftc -typecheck -whole-module-optimization -parse-as-library
                -target "${CMAKE_HOST_SYSTEM_PROCESSOR}-apple-macosx14.0"
                -module-name "Check${name}" Rule.swift StatisticsDB.swift ${shared_sources} ${ARGN}
        WORKING_DIRECTORY "${pilot_sources}")
endfunction()
check_feature(Shared)
check_feature(Mouse Wheel.swift AppResolver.swift SmoothScroller.swift
    Mouse/MouseConfig.swift Mouse/MouseTarget.swift Mouse/MouseDevices.swift
    Mouse/LogiLink.swift Mouse/MouseUsage.swift)
check_feature(Remote Remote/RemoteAudio.swift Remote/RemoteControl.swift
    Remote/RemoteKeyFilter.swift Remote/RemoteLink.swift Remote/RemoteOutput.swift
    Remote/RemoteRules.swift Remote/RemoteStatistics.swift Remote/RemoteUsage.swift
    Remote/VoicePanel.swift)
check_feature(Energy Status/Energy.swift)
check_feature(FinderRename FinderRename.swift)
check_feature(PinPlacement PinPlacement.swift PinFrame.swift PinBorder.swift)

add_test(NAME SwiftTests
    COMMAND "${CMAKE_COMMAND}" -E env "DESKPILOT_TEST_APP=${app}"
        swift test --configuration "${config}" --scratch-path "${out}/swiftpm"
            --skip QuickWindowSmokeTests
    WORKING_DIRECTORY "${src}")
add_test(NAME SwiftWindows
    COMMAND /bin/bash "${src}/Tools/check-windows.sh" "${config}" "${out}" "${app}"
    WORKING_DIRECTORY "${src}")
set_tests_properties(SwiftWindows PROPERTIES DEPENDS SwiftTests SKIP_RETURN_CODE 77 TIMEOUT 180)
add_test(NAME ReleaseNotes COMMAND python3 "${src}/Tests/ReleaseNotesTests.py")
add_test(NAME FinderXPC
    COMMAND "${CMAKE_COMMAND}" -E env "APP_OUTPUT=${app}" ./test-xpc.sh "${config}"
    WORKING_DIRECTORY "${src}")
add_custom_target(check
    COMMAND "${CMAKE_CTEST_COMMAND}" --output-on-failure
    DEPENDS DeskPilot USES_TERMINAL VERBATIM
    SOURCES test-xpc.sh Finder/Probe.swift)

add_subdirectory(Drivers/DeskPilotMic)
configure_file(cmake/Install.cmake "${out}/InstallDeskPilot.cmake" @ONLY)
install(SCRIPT "${out}/InstallDeskPilot.cmake")

if(config STREQUAL "release")
    add_custom_target(dmg
        COMMAND "${CMAKE_COMMAND}" --install "${out}"
        COMMAND /bin/bash "${src}/cmake/PackageDMG.sh"
        DEPENDS check pkg USES_TERMINAL VERBATIM
        SOURCES cmake/PackageDMG.sh cmake/DMGLayout.dat cmake/Install.cmake)
endif()
