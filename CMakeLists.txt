cmake_minimum_required(VERSION 3.24)
project(HorizonLock VERSION 0.4.0 LANGUAGES CXX)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick QuickControls2 ShaderTools)
qt_standard_project_setup(REQUIRES 6.5)
if(Qt6_VERSION VERSION_GREATER_EQUAL 6.8)
    qt_policy(SET QTP0004 NEW)
endif()

qt_add_executable(horizon-preview src/main.cpp)
target_link_libraries(horizon-preview PRIVATE Qt6::Quick Qt6::QuickControls2)
qt_add_qml_module(horizon-preview
    URI HorizonLock
    VERSION 1.0
    NO_IMPORT_SCAN
    QML_FILES
        qml/Main.qml
        qml/LockScene.qml
        qml/DesktopScene.qml
        qml/TuningSlider.qml
)
qt_add_shaders(horizon-preview horizon-shaders
    PREFIX /horizon
    FILES shaders/transition.frag
)

option(HORIZON_BUILD_KWIN "Build the native KWin 6.7 effect" ON)
if(HORIZON_BUILD_KWIN)
    add_subdirectory(kwin)
endif()

# SF Symbols are Apple's and are not redistributed here: the build renders the
# greeter's glyphs from a local sfsymbols-svg export
# (https://github.com/brendanballon/sfsymbols-svg), its symbols/ directory.
set(HORIZON_SF_SYMBOLS "$ENV{HOME}/Desktop/sfsymbols-svg-master/symbols" CACHE PATH
    "The symbols/ directory of an sfsymbols-svg export")
if(NOT EXISTS "${HORIZON_SF_SYMBOLS}/power.svg")
    message(FATAL_ERROR "SF Symbols not found in ${HORIZON_SF_SYMBOLS}. Clone "
        "https://github.com/brendanballon/sfsymbols-svg and pass "
        "-DHORIZON_SF_SYMBOLS=/path/to/sfsymbols-svg/symbols")
endif()
find_package(Python3 REQUIRED COMPONENTS Interpreter)

set(HORIZON_SHELL "${CMAKE_BINARY_DIR}/shell")
set(HORIZON_QSB Qt6::qsb --glsl "100 es,120,150" --hlsl 50 --msl 12)
add_custom_target(horizon-shell ALL
    COMMAND ${CMAKE_COMMAND} -E copy_directory "${CMAKE_SOURCE_DIR}/shell" "${HORIZON_SHELL}"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/horizon.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/horizon-background.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-text.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-text.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-field.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-field.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-shadow.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-shadow.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-capsule.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-capsule.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/vibrant-pill.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/vibrant-pill.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-pill.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-pill.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/avatar-photo.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/avatar-photo.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/sleep-veil.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/sleep-veil.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-edge.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-edge.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/line-mask.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/line-mask.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/vibrant-text.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/vibrant-text.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/glass-disc.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/glass-disc.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/squircle-fill.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/squircle-fill.frag"
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/plus-lighter.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/plus-lighter.frag"
    COMMAND Python3::Interpreter -I "${CMAKE_SOURCE_DIR}/scripts/symbols.py"
        "${HORIZON_SF_SYMBOLS}" "${HORIZON_SHELL}/contents/lockscreen/icons"
    VERBATIM
)

# The SDDM login window: the greeter's shared parts and compiled shaders, with
# the theme's own files. `scripts/manage.py sddm` stages it with copies of the
# wallpaper and Kvantum configuration, then installs it as root.
set(HORIZON_SDDM "${CMAKE_BINARY_DIR}/sddm/horizon")
add_custom_target(horizon-sddm ALL
    COMMAND ${CMAKE_COMMAND} -E rm -rf "${HORIZON_SDDM}"
    COMMAND ${CMAKE_COMMAND} -E copy_directory "${HORIZON_SHELL}/contents/lockscreen" "${HORIZON_SDDM}"
    COMMAND ${CMAKE_COMMAND} -E rm -f "${HORIZON_SDDM}/LockScreen.qml" "${HORIZON_SDDM}/LockUsers.qml"
        "${HORIZON_SDDM}/HorizonGreeter.qml"
    COMMAND ${CMAKE_COMMAND} -E copy_directory "${CMAKE_SOURCE_DIR}/sddm" "${HORIZON_SDDM}"
    VERBATIM
)
add_dependencies(horizon-sddm horizon-shell)
