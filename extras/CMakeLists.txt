cmake_minimum_required(VERSION 3.21)

find_package(Qt6 REQUIRED COMPONENTS Quick)

qt_add_library(MahinaExtras STATIC)

# Same reasoning as in ../CMakeLists.txt: defer to the consumer's
# QT_QML_OUTPUT_DIRECTORY, and only fall back to a target-path-suffixed
# directory of our own when they have not set one.
if(QT_QML_OUTPUT_DIRECTORY)
    set(_mahina_extras_output_dir "")
else()
    set(_mahina_extras_output_dir
        OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/MahinaExtras")
endif()

qt_add_qml_module(MahinaExtras
    URI MahinaExtras
    VERSION 1.0
    ${_mahina_extras_output_dir}
    SOURCES
        src/syntaxhighlighter.h
        src/syntaxhighlighter.cpp
)

target_include_directories(MahinaExtras PUBLIC
    "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/src>"
    "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}/MahinaExtras>")
target_link_libraries(MahinaExtras PUBLIC Qt6::Quick)

# Installed with Mahina (MAHINA_INSTALL), static as it is built: the library
# and its QML plugin, the Q_IMPORT_PLUGIN shim, the headers, and qmldir and
# .qmltypes for tools. MahinaConfig.cmake turns them into Mahina::Extras.
if(MAHINA_INSTALL)
    include(GNUInstallDirs)
    install(TARGETS MahinaExtras MahinaExtrasplugin
        ARCHIVE DESTINATION "${CMAKE_INSTALL_LIBDIR}"
    )
    install(FILES src/syntaxhighlighter.h
        DESTINATION "${CMAKE_INSTALL_INCLUDEDIR}/MahinaExtras"
    )
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/MahinaExtrasplugin_init.cpp"
        DESTINATION "${CMAKE_INSTALL_DATADIR}/Mahina"
    )
    get_target_property(_mahina_extras_qml_dir MahinaExtras QT_QML_MODULE_OUTPUT_DIRECTORY)
    install(
        DIRECTORY   "${_mahina_extras_qml_dir}/"
        DESTINATION "${CMAKE_INSTALL_LIBDIR}/qt6/qml/MahinaExtras"
        FILES_MATCHING
            PATTERN "qmldir"
            PATTERN "*.qmltypes"
    )
endif()
