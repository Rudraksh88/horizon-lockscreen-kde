find_package(ECM 6.0 REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
find_package(Qt6 REQUIRED COMPONENTS Widgets DBus Concurrent)
find_package(KWin 6.7 REQUIRED)
find_package(KScreenLocker 6.7 REQUIRED)
find_package(KF6CoreAddons REQUIRED)
file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/horizon-build.json"
    CONTENT "{\"kwin\":\"${KWin_VERSION}\",\"qt\":\"${Qt6_VERSION}\",\"version\":\"${PROJECT_VERSION}\"}\n")
set(BUILD_SHARED_LIBS ON)
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/plugins")

kcoreaddons_add_plugin(horizonlock
    SOURCES horizon.cpp horizon.h
    INSTALL_NAMESPACE "kwin/effects/plugins"
)
target_compile_features(horizonlock PRIVATE cxx_std_20)
target_link_libraries(horizonlock PRIVATE KWin::kwin PW::KScreenLocker KF6::ConfigCore KF6::CoreAddons Qt6::Concurrent)
set_target_properties(horizonlock PROPERTIES
    PREFIX ""
    LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/plugins/kwin/effects/plugins"
)
set_property(TARGET horizonlock APPEND PROPERTY AUTOMOC_MACRO_NAMES KWIN_EFFECT_FACTORY_SUPPORTED)
qt_add_resources(horizonlock horizon-native-shaders
    PREFIX /horizon-native
    FILES shaders/quad.vert shaders/blur.frag shaders/downsample.frag shaders/composite.frag
)

# Test client for scripts/verify-native.py: a window with KWin blur behind it.
find_package(KF6WindowSystem REQUIRED)
add_executable(horizon-blur-probe ../tests/native/blurprobe.cpp)
target_link_libraries(horizon-blur-probe PRIVATE Qt6::Gui KF6::WindowSystem)
set_target_properties(horizon-blur-probe PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
