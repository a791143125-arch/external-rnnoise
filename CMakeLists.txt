cmake_minimum_required(VERSION 3.10)
project(RNNoise VERSION 0.2.0 LANGUAGES C)

# 1. Inclut GNUInstallDirs pour les chemins d'installation standard
include(GNUInstallDirs)

# 2. Vérifie les flags de compilation (SSE4.1, AVX2)
include(CheckCCompilerFlag)
if (MSVC)
    message(STATUS "$$$ Compilateur MSVC : pas -mavx2 mais /arch:AVX2")
    set(HAS_AVX2 TRUE)
else()
    check_c_compiler_flag(-mavx2 HAS_AVX2)
endif()

# 3. Option pour activer le RTCD (désactivé par défaut sur Android/iOS)
# option(RNN_ENABLE_X86_RTCD "Activer la détection des instructions x86 à l'exécution (RTCD)" OFF)
# if(ANDROID OR IOS)
#     set(RNN_ENABLE_X86_RTCD OFF)
#     message(STATUS "$$$ RTCD OFF : plateforme non-x86")
# endif()
# if(RNN_ENABLE_X86_RTCD)
#     message(STATUS "$$$ RTCD ON")
# endif()
if(CMAKE_SYSTEM_PROCESSOR MATCHES "x86_64|AMD64|i686|i386")
    set(RNN_ENABLE_X86_RTCD ON)
    message(STATUS "$$$ RTCD ON")
else()
    set(RNN_ENABLE_X86_RTCD OFF)
    message(STATUS "$$$ RTCD OFF")
endif()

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



# 5. Déclare les sources et en-têtes
set(PUBLIC_HEADERS include/rnnoise.h)  # Nom du fichier seul (sans chemin)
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

# 6. Ajoute les sources x86 si RTCD est activé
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

# 7. Téléchargement et extraction du modèle RNNoise
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/model_version" MODEL_HASH)
string(STRIP "${MODEL_HASH}" MODEL_HASH)
set(MODEL_FILE "rnnoise_data-${MODEL_HASH}.tar.gz")
set(MODEL_TAR_PATH "${CMAKE_CURRENT_SOURCE_DIR}/${MODEL_FILE}")
set(RNNOISE_DATA_C "${CMAKE_CURRENT_SOURCE_DIR}/src/rnnoise_data.c")

add_custom_command(
    OUTPUT "${RNNOISE_DATA_C}"
    COMMAND ${CMAKE_COMMAND} -E make_directory "${CMAKE_CURRENT_SOURCE_DIR}/src"
    COMMAND curl -L -o "${MODEL_TAR_PATH}" "https://media.xiph.org/rnnoise/models/${MODEL_FILE}"
    COMMAND ${CMAKE_COMMAND}
        -DFILE="${MODEL_TAR_PATH}"
        -DHASH="${MODEL_HASH}"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/verify_checksum.cmake"
    COMMAND ${CMAKE_COMMAND} -E tar xzf "${MODEL_TAR_PATH}"
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/model_version"
    COMMENT "Téléchargement, vérification et extraction du modèle RNNoise"
)

# 8. Ajoute rnnoise_data.c aux sources (déjà inclus dans la règle custom ci-dessus)
list(APPEND RNNOISE_SOURCES "${RNNOISE_DATA_C}")

# # 9. Gestion des sanitizers (AddressSanitizer, UndefinedBehaviorSanitizer)
# option(ENABLE_SANITIZER "Activer les sanitizers (AddressSanitizer, UndefinedBehaviorSanitizer)" OFF)

# set (SANITIZE_FLAG )
# set (SANITIZE_LINKER_FLAGS )
# if (ENABLE_SANITIZER)
# 	if(MSVC)
# 		set(SANITIZE_FLAGS "/fsanitize=address /Oy-")
# 		set(SANITIZE_LINKER_FLAGS "")
# 	else()
# 		set(SANITIZE_FLAGS "-fsanitize=address,undefined -fno-omit-frame-pointer -fno-optimize-sibling-calls")
# 		set(SANITIZE_LINKER_FLAGS "-fsanitize=address,undefined")
# 	endif()
# endif()


# 10. Crée la bibliothèque RNNoise
add_library(rnnoise STATIC ${RNNOISE_SOURCES})
# add_library(rnnoise SHARED ${RNNOISE_SOURCES})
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


# 12. Répertoires d'inclusion et en-têtes publics
target_include_directories(rnnoise PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/src
    ${CMAKE_CURRENT_SOURCE_DIR}/src/x86
)
target_include_directories(rnnoise PUBLIC
    $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
    $<INSTALL_INTERFACE:include>
)

# 4. Flags spécifiques à la cible (target_compile_options)
# if(RNN_ENABLE_X86_RTCD)
    # # target_compile_options(rnnoise PRIVATE -msse4.1 -mavx2)  # Flags x86 pour rnnoise uniquement
    # if(HAS_SSE4_1)
    #     add_compile_options(-msse4.1)
    #     message(STATUS "$$$ SSE4.1 supporté : activé")
    # endif()
# else()
#     message(STATUS "$$$ RTCD désactivé")
# endif()

# 5. Désactive les sanitizers pour rnnoise (si nécessaire)
if(ENABLE_SANITIZER)
    # target_compile_options(rnnoise PRIVATE -fno-sanitize=address)  # Désactive ASan pour rnnoise
    if(MSVC)
        # Pour MSVC (Visual Studio sur Windows)
        target_compile_options(rnnoise PRIVATE /fsanitize=address /fsanitize=undefined:off)
        target_link_options(rnnoise PRIVATE /fsanitize=address:off /fsanitize=undefined:off)
    else()
        # Pour GCC/Clang (Unix, Linux, macOS)
        target_compile_options(rnnoise PRIVATE -fno-sanitize=address -fno-sanitize=undefined)
        target_link_options(rnnoise PRIVATE -fno-sanitize=address -fno-sanitize=undefined)
    endif()
endif()

# ajout flags spécifiques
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

# flag globaux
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

# 11. Définit les propriétés de la bibliothèque
set_target_properties(rnnoise PROPERTIES
    POSITION_INDEPENDENT_CODE ON
    VERSION "${PROJECT_VERSION}"
    SOVERSION "1"
)


# 13. Frameworks Apple (CoreFoundation, CoreServices)
if(APPLE)
    if(IOS)
        target_link_libraries(rnnoise PRIVATE "-framework CoreFoundation")
    else()
        target_link_libraries(rnnoise PRIVATE "-framework CoreFoundation" "-framework CoreServices")
    endif()
endif()

# 14. Installation de la bibliothèque et des en-têtes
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

# 15. Export des cibles pour l'installation
install(EXPORT RNNoiseTargets
    FILE RNNoiseTargets.cmake
    NAMESPACE RNNoise::
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/RNNoise
)
