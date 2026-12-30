cmake_minimum_required(VERSION 3.16)
project(cutie-video VERSION 1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_INCLUDE_CURRENT_DIR ON)
set(CMAKE_AUTOMOC ON)

include(GNUInstallDirs)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Quick Qml Multimedia)

qt_standard_project_setup()

set(cutie-video_SOURCES
    src/main.cpp
    src/videolibrary.h
    src/videolibrary.cpp
    src/subtitlemanager.h
    src/subtitlemanager.cpp
)

qt_add_resources(APP_RESOURCES
    ${CMAKE_SOURCE_DIR}/src/qml/qml.qrc
)

qt_add_executable(cutie-video ${cutie-video_SOURCES} ${APP_RESOURCES})

target_include_directories(cutie-video PUBLIC src)

target_link_libraries(cutie-video PUBLIC
    Qt::Core
    Qt::Gui
    Qt::Quick
    Qt::Qml
    Qt::Multimedia
)

install(TARGETS cutie-video RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
install(FILES cutie-video.desktop DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
install(FILES cutie-video.svg DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps")
