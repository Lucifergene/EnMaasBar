cmake_minimum_required(VERSION 3.21)

project(EnMaaSCompanion VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Widgets Test)

qt_add_resources(CompanionResources Resources.qrc)

add_executable(enmaas-companion
    main.cpp
    StatusParser.cpp
    StatusPoller.cpp
    SummaryWindow.cpp
    TrayController.cpp
    ${CompanionResources}
)
target_link_libraries(enmaas-companion PRIVATE Qt6::Widgets)
target_include_directories(enmaas-companion PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

install(TARGETS enmaas-companion RUNTIME DESTINATION bin)
install(
    FILES io.enmaas.EnMaaSCompanion.desktop
    DESTINATION share/applications
)
install(
    FILES
        icons/enmaas-companion.svg
        icons/enmaas-companion-ok.svg
        icons/enmaas-companion-stale.svg
        icons/enmaas-companion-error.svg
    DESTINATION share/icons/hicolor/scalable/apps
)
install(
    FILES
        icons/enmaas-companion.png
        icons/enmaas-companion-ok.png
        icons/enmaas-companion-stale.png
        icons/enmaas-companion-error.png
    DESTINATION share/icons/hicolor/16x16/apps
)

add_executable(companion_parser_tests
    tests/StatusParserTests.cpp
    StatusParser.cpp
)
target_link_libraries(companion_parser_tests PRIVATE Qt6::Test)
target_include_directories(companion_parser_tests PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

add_executable(companion_poller_tests
    tests/StatusPollerTests.cpp
    StatusParser.cpp
    StatusPoller.cpp
)
target_link_libraries(companion_poller_tests PRIVATE Qt6::Test)
target_include_directories(companion_poller_tests PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})

enable_testing()
add_test(NAME companion_parser_tests COMMAND companion_parser_tests)
add_test(NAME companion_poller_tests COMMAND companion_poller_tests)
add_test(
    NAME companion_smoke
    COMMAND
        bash
        ${CMAKE_CURRENT_SOURCE_DIR}/tests/companion_smoke.sh
        $<TARGET_FILE:enmaas-companion>
        ${CMAKE_CURRENT_SOURCE_DIR}
)
