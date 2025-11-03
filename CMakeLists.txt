cmake_minimum_required(VERSION 3.10)
project(RNNoise VERSION 0.2.0 LANGUAGES C)

include(GNUInstallDirs)
include(CheckCCompilerFlag)
if (MSVC)
    message(STATUS "$$$ Compilateur MSVC : pas -mavx2 mais /arch:AVX2")
    set(HAS_AVX2 TRUE)
else()
    check_c_compiler_flag(-mavx2 HAS_AVX2)
endif()
option(RNN_ENABLE_X86_RTCD "Activer la détection des instructions x86 à l'exécution (RTCD)" OFF)
if(ANDROID OR IOS)
    set(RNN_ENABLE_X86_RTCD OFF)
endif()
if(RNN_ENABLE_X86_RTCD)
    message(STATUS "$$$ RTCD ON")
else()
    message(STATUS "$$$ RTCD OFF")
endif()
# if(CMAKE_SYSTEM_PROCESSOR MATCHES "x86_64|AMD64|i686|i386")
#     set(RNN_ENABLE_X86_RTCD ON)
#     message(STATUS "$$$ RTCD ON")
# else()
#     set(RNN_ENABLE_X86_RTCD OFF)
#     message(STATUS "$$$ RTCD OFF")
# endif()

# if (MSVC)
#     set(HAS_SSE2 TRUE)
# else()
#     check_c_compiler_flag(-msse2 HAS_SSE2)
# endif()
if(SYSTEM_PROCESSOR MATCHES "arm|aarch64")
    message(STATUS "$$$ Architecture ARM détectée : SSE non supporté.")
    set(HAS_SSE2 FALSE)
    set(HAS_SSE4_1 FALSE)
else()
    # Check for SSE support on non-ARM architectures
	if (MSVC)
        message(STATUS "$$$ Compilateur MSVC : SSE2 supposé supporté.")
		set(HAS_SSE2 TRUE)
        set(HAS_SSE4_1 TRUE)
	else()
        check_c_compiler_flag(-msse2 HAS_SSE2)
        check_c_compiler_flag(-msse4.1 HAS_SSE4_1)
	endif()
endif()

set(PUBLIC_HEADERS include/rnnoise.h)
set(RNNOISE_SOURCES
    src/denoise.c
    src/celt_lpc.c
    src/kiss_fft.c
    src/nnet.c
    src/nnet_default.c
    src/parse_lpcnet_weights.c
    src/pitch.c
    src/rnn.c
    src/rnnoise_tables.c
)

set(RNN_SOURCES_SSE4_1 "${CMAKE_CURRENT_SOURCE_DIR}/src/x86/nnet_sse4_1.c")
set(RNN_SOURCES_AVX2 "${CMAKE_CURRENT_SOURCE_DIR}/src/x86/nnet_avx2.c")
set(RNN_SOURCES_X86_RTCD
        "${CMAKE_CURRENT_SOURCE_DIR}/src/x86/x86_dnn_map.c"
        "${CMAKE_CURRENT_SOURCE_DIR}/src/x86/x86cpu.c"
    )
if(RNN_ENABLE_X86_RTCD)
    list(APPEND RNNOISE_SOURCES
        ${RNN_SOURCES_SSE4_1}
        ${RNN_SOURCES_AVX2}
        ${RNN_SOURCES_X86_RTCD}
    )
    message(STATUS "$$$ Sources sse4, avx2 and x86_rtcd added")
endif()

# Get RNNoise model
# The model is downloaded, checked and extracted during configure step, then the file rnnoise_data.c is added to the sources.
# If the model already exist, we simply check the version by comparing the hash found in model_version with the hash of the archive.
# If this archive is not found or if the hash is wrong, the model removed and the right one is downloaded.
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/model_version" MODEL_HASH)
string(STRIP "${MODEL_HASH}" MODEL_HASH)
set(MODEL_FILE "rnnoise_data-${MODEL_HASH}.tar.gz")
set(MODEL_TAR_PATH "${CMAKE_CURRENT_SOURCE_DIR}/${MODEL_FILE}")
set(MODEL_URL "https://media.xiph.org/rnnoise/models/${MODEL_FILE}")
set(RNNOISE_DATA_C "${CMAKE_CURRENT_SOURCE_DIR}/src/rnnoise_data.c")
# archive of the model
if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/rnnoise_data-${MODEL_HASH}.tar.gz")
    execute_process(
        COMMAND curl -L -o "${MODEL_TAR_PATH}" "${MODEL_URL}"
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        RESULT_VARIABLE download_result
    )
    message(STATUS "Download RNNoise model")
    if(NOT ${download_result} EQUAL 0)
        message(FATAL_ERROR "Problem when downloading file ${MODEL_URL}")
    endif()
    if(EXISTS "${RNNOISE_DATA_C}")
        file(REMOVE "${RNNOISE_DATA_C}")
        message(STATUS "Remove found RNNOISE model as a new archive has been downloaded")        
    endif()
else()
    message(STATUS "Archive found for RNNoise")
endif()
# Verify checksum of archive
if(WIN32)
    # On Windows use PowerShell
    execute_process(
        COMMAND powershell -Command "Get-FileHash -Algorithm SHA256 '${MODEL_TAR_PATH}' | Select-Object -ExpandProperty Hash"
        OUTPUT_VARIABLE ACTUAL_CHECKSUM
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    string(TOLOWER "${ACTUAL_CHECKSUM}" ACTUAL_CHECKSUM)
else()
    execute_process(
        COMMAND sha256sum "${MODEL_TAR_PATH}"
        OUTPUT_VARIABLE CHECKSUM_OUTPUT
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    message(STATUS "sha256sum output is ${CHECKSUM_OUTPUT}")
    string(REGEX REPLACE "([^ ]+).*$" "\\1" ACTUAL_CHECKSUM "${CHECKSUM_OUTPUT}")
endif()
# Compare checksum with hash
if(NOT "${ACTUAL_CHECKSUM}" STREQUAL "${MODEL_HASH}")
    message(STATUS "Checksums do not match for ${MODEL_TAR_PATH}. Deleting the file...")
    file(REMOVE "${MODEL_TAR_PATH}")
    message(FATAL_ERROR "
        Checksums do not match for ${MODEL_TAR_PATH}.
        expected: ${MODEL_HASH}
        computed: ${ACTUAL_CHECKSUM}
        Delete file and re-run build.
    ")
endif()
# Extract model if not found
if(NOT EXISTS "${RNNOISE_DATA_C}")
    execute_process(
        COMMAND ${CMAKE_COMMAND} -E tar xzf "${MODEL_TAR_PATH}"
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        RESULT_VARIABLE extract_result
    )
    message(STATUS "Extract RNNoise model")
    if(NOT ${extract_result} EQUAL 0)
        message(FATAL_ERROR "Problem with model extraction")
    endif()
else()
   message(STATUS "Keep RNNoise model found")
endif()
list(APPEND RNNOISE_SOURCES "${RNNOISE_DATA_C}")

add_library(rnnoise STATIC ${RNNOISE_SOURCES})
# FIXME FHA 
# if(BUILD_SHARED_LIBS)
# 	add_library(rnnoise MODULE ${RNNOISE_SOURCES})
# else()
# 	add_library(rnnoise STATIC ${RNNOISE_SOURCES})
# endif()

# # FIXME FHA à tester
# if(BUILD_SHARED_LIBS)
#     if(WIN32)
#         # Exporte automatiquement tous les symboles sous Windows
#         set(CMAKE_WINDOWS_EXPORT_ALL_SYMBOLS TRUE)
#     endif()
# endif()

target_include_directories(rnnoise PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/src/x86
)
target_include_directories(rnnoise PUBLIC
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
    $<INSTALL_INTERFACE:include>
)

#  FIXME FHA  Flags spécifiques à la cible (target_compile_options)
# if(RNN_ENABLE_X86_RTCD)
    # # target_compile_options(rnnoise PRIVATE -msse4.1 -mavx2)  # Flags x86 pour rnnoise uniquement
    # if(HAS_SSE4_1)
    #     add_compile_options(-msse4.1)
    #     message(STATUS "$$$ SSE4.1 supporté : activé")
    # endif()
# else()
#     message(STATUS "$$$ RTCD désactivé")
# endif()

if(ENABLE_SANITIZER)
    if(MSVC)
        target_compile_options(rnnoise PRIVATE /fsanitize=address /fsanitize=undefined:off /wd4244)
        target_link_options(rnnoise PRIVATE /fsanitize=address:off /fsanitize=undefined:off)
    else()
        target_compile_options(rnnoise PRIVATE -fno-sanitize=address -fno-sanitize=undefined)
        target_link_options(rnnoise PRIVATE -fno-sanitize=address -fno-sanitize=undefined)
    endif()
endif()

if(RNN_ENABLE_X86_RTCD)
    message(STATUS "$$$ RNN_ENABLE_X86_RTCD is ON")
    if(HAS_SSE4_1)
        message(STATUS "$$$ HAS_SSE4_1 is true")
        if(MSVC)
            set_source_files_properties(${RNN_SOURCES_SSE4_1} PROPERTIES COMPILE_FLAGS "/arch:SSE2")
        else()
            set_source_files_properties(${RNN_SOURCES_SSE4_1} PROPERTIES COMPILE_FLAGS "-msse4.1")
        endif()
    else()
        message(STATUS "$$$ HAS_SSE4_1 is false ")
    endif()
    if(HAS_AVX2)
        message(STATUS "$$$ HAS_AVX2 is true")
        if(MSVC)
            set_source_files_properties(${RNN_SOURCES_AVX2} PROPERTIES COMPILE_FLAGS "/arch:AVX2")
        else()
            set_source_files_properties(${RNN_SOURCES_AVX2} PROPERTIES COMPILE_FLAGS "-mavx2 -mfma")
        endif()
    else()
            message(STATUS "$$$ HAS_AVX2 is false")
    endif()
else()
    message(STATUS "$$$ RNN_ENABLE_X86_RTCD is OFF")
endif()

if(HAS_SSE2)
    if(MSVC)
        target_compile_options(rnnoise PRIVATE "/arch:SSE2")
        message(STATUS "$$$ build with arch:sse2 for msvc")
    else()
        target_compile_options(rnnoise PRIVATE -msse2)
        message(STATUS "$$$ build with -msse2")
    endif()
endif()
if(HAS_AVX2)
    if(MSVC)
        target_compile_options(rnnoise PRIVATE "/arch:AVX2")
        message(STATUS "$$$ build with arch:avx2 for msvc")
    else()
        target_compile_options(rnnoise PRIVATE -mavx2 -mfma)
        message(STATUS "$$$ build with -mavx2, -mfma")
    endif()
else()
    message(STATUS "$$$ do not for avx2")
endif()

set_target_properties(rnnoise PROPERTIES
    POSITION_INDEPENDENT_CODE ON
    VERSION "${PROJECT_VERSION}"
    SOVERSION "1"
)

if(APPLE)
    if(IOS)
        target_link_libraries(rnnoise PRIVATE "-framework CoreFoundation")
    else()
        target_link_libraries(rnnoise PRIVATE "-framework CoreFoundation" "-framework CoreServices")
    endif()
endif()

install(TARGETS rnnoise
    EXPORT RNNoiseTargets
    LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
    ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
    RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
    PUBLIC_HEADER DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}
)

install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/include/rnnoise.h"
    DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}
)

install(EXPORT RNNoiseTargets
    FILE RNNoiseTargets.cmake
    NAMESPACE RNNoise::
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/RNNoise
)
