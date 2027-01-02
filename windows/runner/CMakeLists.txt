cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "audio_level_monitor.cpp"
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "window_state.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# The system media controls use C++/WinRT, which needs C++ exceptions. The
# standard settings above switch them off for a smaller binary; remove that
# definition for the runner target only.
get_target_property(_mycadence_definitions ${BINARY_NAME} COMPILE_DEFINITIONS)
if(_mycadence_definitions)
  list(FILTER _mycadence_definitions EXCLUDE REGEX "^_HAS_EXCEPTIONS=")
  set_target_properties(${BINARY_NAME} PROPERTIES COMPILE_DEFINITIONS "${_mycadence_definitions}")
endif()
target_compile_definitions(${BINARY_NAME} PRIVATE "_HAS_EXCEPTIONS=1")

# C++/WinRT projection headers ship with the Windows SDK in the separate
# "cppwinrt" include folder, which is not part of the default include path.
if(CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION)
  set(_mycadence_cppwinrt_candidates
    "$ENV{WindowsSdkDir}Include/${CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION}/cppwinrt"
    "C:/Program Files (x86)/Windows Kits/10/Include/${CMAKE_VS_WINDOWS_TARGET_PLATFORM_VERSION}/cppwinrt"
  )
  foreach(_candidate ${_mycadence_cppwinrt_candidates})
    if(EXISTS "${_candidate}/winrt/windows.media.h")
      target_include_directories(${BINARY_NAME} PRIVATE "${_candidate}")
      break()
    endif()
  endforeach()
endif()

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "ole32.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "windowsapp.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
