cmake_minimum_required(VERSION 3.22)
project(RiffToDrums VERSION 2.0.0 LANGUAGES C CXX OBJCXX)
if(NOT APPLE)
  message(FATAL_ERROR "Audio Units require macOS and the macOS SDK.")
endif()
include(FetchContent)
# JUCE 8.0.12. To build offline use -DFETCHCONTENT_SOURCE_DIR_JUCE=/path/to/JUCE
FetchContent_Declare(JUCE URL https://github.com/juce-framework/JUCE/archive/29396c22c93392d6738e021b83196283d6e4d850.tar.gz)
FetchContent_MakeAvailable(JUCE)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  Web/Studio.html Web/Bridge.js Web/KeyMap.js Scripts/assemble.py)
set(page "${CMAKE_CURRENT_BINARY_DIR}/Studio.html")
execute_process(COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/Scripts/assemble.py" "${page}"
                COMMAND_ERROR_IS_FATAL ANY)
juce_add_binary_data(StudioAssets SOURCES "${page}")
juce_add_plugin(RiffToDrums
    COMPANY_NAME "RiffToDrums"
    BUNDLE_ID "com.rifftodrums.studio.au"
    PLUGIN_MANUFACTURER_CODE Rftd
    PLUGIN_CODE Rtds
    FORMATS AU
    AU_MAIN_TYPE kAudioUnitType_Effect
    PRODUCT_NAME "RiffToDrums"
    IS_SYNTH FALSE NEEDS_MIDI_INPUT FALSE NEEDS_MIDI_OUTPUT FALSE
    EDITOR_WANTS_KEYBOARD_FOCUS TRUE COPY_PLUGIN_AFTER_BUILD FALSE)
target_sources(RiffToDrums PRIVATE Source/Plugin.cpp Source/MacView.mm)
set_source_files_properties(Source/MacView.mm PROPERTIES COMPILE_OPTIONS "-fobjc-arc")
target_compile_features(RiffToDrums PRIVATE cxx_std_20)
set_target_properties(RiffToDrums PROPERTIES OBJCXX_STANDARD 20 OBJCXX_STANDARD_REQUIRED YES)
target_compile_definitions(RiffToDrums PUBLIC JUCE_WEB_BROWSER=0 JUCE_USE_CURL=0)
target_link_libraries(RiffToDrums PRIVATE StudioAssets juce::juce_audio_processors
    juce::juce_gui_extra "-framework WebKit" "-framework AppKit" "-framework UniformTypeIdentifiers" "-framework QuartzCore")
