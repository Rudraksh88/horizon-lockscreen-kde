cmake_minimum_required(VERSION 3.24)
project(HorizonLock VERSION 0.3.1 LANGUAGES CXX)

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
    COMMAND ${HORIZON_QSB} -o "${HORIZON_SHELL}/contents/lockscreen/vibrant-text.frag.qsb"
        "${CMAKE_SOURCE_DIR}/shaders/vibrant-text.frag"
    VERBATIM
)
