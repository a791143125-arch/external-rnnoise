# Checksum computation
if(WIN32)
    # On Windows use PowerShell
    execute_process(
        COMMAND powershell -Command "Get-FileHash -Algorithm SHA256 '${FILE}' | Select-Object -ExpandProperty Hash"
        OUTPUT_VARIABLE ACTUAL_CHECKSUM
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    string(TOLOWER "${ACTUAL_CHECKSUM}" ACTUAL_CHECKSUM)
else()
    execute_process(
        COMMAND sha256sum "${FILE}"
        OUTPUT_VARIABLE CHECKSUM_OUTPUT
        OUTPUT_STRIP_TRAILING_WHITESPACE
    )
    string(REGEX REPLACE "([^ ]+).*$" "\\1" ACTUAL_CHECKSUM "${CHECKSUM_OUTPUT}")
endif()

# Compare checksum with hash
if(NOT "${ACTUAL_CHECKSUM}" STREQUAL "${HASH}")
    message(FATAL_ERROR "
        Checksums do not match for ${FILE}.
        expected: ${HASH}
        computed: ${ACTUAL_CHECKSUM}
        Delete file and re-run build.
    ")
else()
    message(STATUS "Valid checksums for ${FILE}")
endif()
