cmake_minimum_required(VERSION 3.20)

project(quay VERSION 0.2.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_INCLUDE_CURRENT_DIR ON)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)

find_package(ECM 6.0 REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH ${ECM_MODULE_PATH})

# Two kinds of build:
#  - dev (QUAY_DEV=ON, build/): QML is read from the source tree and reloads when saved.
#    Uses its own settings file (quay-devrc) and D-Bus name, so it can run next to the
#    real dock without touching it.
#  - release (QUAY_DEV=OFF, build-release/): QML is compiled into the binary. This is the
#    one dev/deploy.sh installs to ~/.local/bin and runs as your dock.
option(QUAY_DEV "Load QML from the source tree and reload it live" ON)

find_package(Qt6 6.6 REQUIRED COMPONENTS Gui Quick QuickControls2 Widgets DBus)
find_package(KF6 6.8 REQUIRED COMPONENTS Config WindowSystem I18n GlobalAccel)
find_package(LayerShellQt 6.0 REQUIRED)

add_executable(quay
    src/dock/main.cpp
    src/dock/surfaces.cpp
    src/dock/bridge.cpp
    src/dock/support.cpp
    src/dock/globalmenu.cpp
    src/dock/tray.cpp
    src/dock/bluetooth.cpp
    src/dock/controls.cpp
    src/dock/kwineffects.cpp
    src/dock/corners.cpp
    src/dock/zones.cpp)
kconfig_add_kcfg_files(quay GENERATE_MOC src/dock/quaysettings.kcfgc)
target_include_directories(quay PRIVATE src/dock)
target_link_libraries(quay
    Qt6::Gui Qt6::Quick Qt6::QuickControls2 Qt6::Widgets Qt6::DBus
    KF6::ConfigCore KF6::ConfigGui KF6::WindowSystem KF6::I18n KF6::I18nQml KF6::GlobalAccel
    LayerShellQt::Interface)

file(GLOB QUAY_DOCK_QML CONFIGURE_DEPENDS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/src
     ${CMAKE_CURRENT_SOURCE_DIR}/src/dock/qml/*.qml ${CMAKE_CURRENT_SOURCE_DIR}/src/dock/qml/*.js)
file(GLOB QUAY_SETTINGS_QML CONFIGURE_DEPENDS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}/src
     ${CMAKE_CURRENT_SOURCE_DIR}/src/settings/qml/*.qml ${CMAKE_CURRENT_SOURCE_DIR}/src/settings/qml/*.js)
file(GLOB QUAY_PRESETS CONFIGURE_DEPENDS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR}
     ${CMAKE_CURRENT_SOURCE_DIR}/data/presets/*.json)

# Presets and the icon are always built in (qrc:/quay/presets/…, qrc:/quay/icons/quay.svg).
qt_add_resources(quay "quay_data" PREFIX "/quay" BASE data
    FILES ${QUAY_PRESETS} data/icons/quay.svg)

if(QUAY_DEV)
    target_compile_definitions(quay PRIVATE
        QUAY_DEV_BUILD=1
        QUAY_QML_URL="file://${CMAKE_CURRENT_SOURCE_DIR}/src/dock/qml"
        QUAY_QML_DIR="${CMAKE_CURRENT_SOURCE_DIR}/src/dock/qml"
        QUAY_SETTINGS_QML_URL="file://${CMAKE_CURRENT_SOURCE_DIR}/src/settings/qml"
        QUAY_DESKTOP_FILE_NAME="quay-dev")
else()
    list(TRANSFORM QUAY_DOCK_QML PREPEND "src/")
    list(TRANSFORM QUAY_SETTINGS_QML PREPEND "src/")
    qt_add_resources(quay "quay_qml" PREFIX "/quay" BASE src
        FILES ${QUAY_DOCK_QML} ${QUAY_SETTINGS_QML})
    target_compile_definitions(quay PRIVATE
        QUAY_DEV_BUILD=0
        QUAY_QML_URL="qrc:/quay/dock/qml"
        QUAY_QML_DIR=""
        QUAY_SETTINGS_QML_URL="qrc:/quay/settings/qml"
        QUAY_DESKTOP_FILE_NAME="quay")
endif()

include(GNUInstallDirs)
install(TARGETS quay RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES data/icons/quay.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
