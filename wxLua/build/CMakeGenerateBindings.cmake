# ---------------------------------------------------------------------------
# Regenerate the wxLua bindings when CMake configures the build
# ---------------------------------------------------------------------------
#
# The C++ binding files (modules/wxbind/, wxlua_bind.*, wxluadebugger_bind.*,
# wxluacan_bind.*) are committed, but they have to be regenerated whenever the
# generator, a rules file, an interface file or an override file changes.
#
# WXLUA_GENERATE_BINDINGS() does this with an external Lua interpreter. The
# files are written to the build directory and are compiled and installed in
# place of the committed files. The source directory is never modified.
#
# The inputs are configure dependencies: when one of them changes, the next
# build runs CMake again. The generator only runs if the inputs really differ,
# and output files that stay the same keep their timestamp.
#
# Input variables:
#   wxLua_REGENERATE_BINDINGS - FALSE to compile the committed files instead
#   wxLua_LUA_EXECUTABLE      - Lua interpreter, version 5.1 or later
#
# Output variable:
#   wxLuaBind_GENERATED_DIR   - root of the generated files with the same
#                               layout as wxLua_ROOT_DIR, or wxLua_ROOT_DIR
#                               itself if the bindings were not regenerated
# ---------------------------------------------------------------------------

set( wxLua_REGENERATE_BINDINGS TRUE CACHE BOOL
     "Regenerate the bindings in the build directory, needs wxLua_LUA_EXECUTABLE" )

# Each rules file reads the datatypes written by the ones it depends on, so
# the order matters. Keep it the same as in bindings/genwxbind.bat.
set( wxLuaBind_RULES
     wxwidgets/wxbase_rules.lua
     wxwidgets/wxcore_rules.lua
     wxwidgets/wxadv_rules.lua
     wxwidgets/wxaui_rules.lua
     wxwidgets/wxgl_rules.lua
     wxwidgets/wxhtml_rules.lua
     wxwidgets/wxnet_rules.lua
     wxwidgets/wxmedia_rules.lua
     wxwidgets/wxstc_rules.lua
     wxwidgets/wxxml_rules.lua
     wxwidgets/wxxrc_rules.lua
     wxwidgets/wxrichtext_rules.lua
     wxwidgets/wxpropgrid_rules.lua
     wxwidgets/wxwebview_rules.lua
     wxlua/wxlua_rules.lua
     wxlua_debugger/wxluadebugger_rules.lua
     wxwidgets/wxdatatypes_rules.lua )

# ---------------------------------------------------------------------------
# Run genwxbind.lua on one rules file, stop CMake if anything goes wrong.
# ---------------------------------------------------------------------------

function( WXLUA_RUN_GENWXBIND working_dir genwxbind rules_file )
    execute_process(
        COMMAND "${wxLua_LUA_EXECUTABLE}"
                -e "rulesFilename=[[${rules_file}]]" "${genwxbind}"
        WORKING_DIRECTORY "${working_dir}"
        RESULT_VARIABLE result
        OUTPUT_VARIABLE output
        ERROR_VARIABLE  output )

    # genwxbind.lua also exits with 0 after most of its errors
    if (NOT "${result}" STREQUAL "0" OR
        "${output}" MATCHES "ERROR:|Unable to open file")
        message(FATAL_ERROR "Generating the wxLua bindings from '${rules_file}' failed (${result}):\n${output}")
    endif()
endfunction()

# ---------------------------------------------------------------------------
# Regenerate the bindings if necessary and set wxLuaBind_GENERATED_DIR.
# ---------------------------------------------------------------------------

function( WXLUA_GENERATE_BINDINGS )
    set( wxLuaBind_GENERATED_DIR "${wxLua_ROOT_DIR}" PARENT_SCOPE )

    if (NOT wxLua_REGENERATE_BINDINGS)
        message(STATUS "* Using the committed wxLua bindings, wxLua_REGENERATE_BINDINGS is off.")
        return()
    endif()

    # Prefer the interpreter that belongs to the external Lua library
    if (wxLua_LUA_INCLUDE_DIR AND NOT wxLua_LUA_LIBRARY_USE_BUILTIN)
        find_program( wxLua_LUA_EXECUTABLE NAMES lua
                      PATHS "${wxLua_LUA_INCLUDE_DIR}/../bin" NO_DEFAULT_PATH )
    endif()
    find_program( wxLua_LUA_EXECUTABLE
                  NAMES lua lua5.5 lua5.4 lua5.3 lua5.2 lua5.1 luajit
                  DOC "Lua interpreter to regenerate the bindings with" )

    set( result "none found" )
    if (wxLua_LUA_EXECUTABLE)
        execute_process( COMMAND "${wxLua_LUA_EXECUTABLE}" -v
                         RESULT_VARIABLE result OUTPUT_QUIET ERROR_QUIET )
    endif()
    if (NOT "${result}" STREQUAL "0")
        message(WARNING "No working Lua interpreter (${result}), using the committed wxLua bindings, which may be out of date. Set wxLua_LUA_EXECUTABLE to regenerate them.")
        return()
    endif()

    # The *_datatypes.lua files are generated too, they are no input
    file( GLOB_RECURSE inputs
          "${wxLua_ROOT_DIR}/bindings/*.lua"
          "${wxLua_ROOT_DIR}/bindings/*.i"
          "${wxLua_ROOT_DIR}/bindings/*.hpp" )
    list( FILTER inputs EXCLUDE REGEX "_datatypes\\.lua$" )
    list( APPEND inputs
          "${wxLua_ROOT_DIR}/apps/wxluacan/wxluacan.i"
          "${wxLua_ROOT_DIR}/apps/wxluacan/wxluacan_rules.lua"
          "${wxLua_ROOT_DIR}/build/CMakeGenerateBindings.cmake" )
    set_property( DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${inputs} )

    set( hashes "" )
    foreach( input ${inputs} )
        file( SHA256 "${input}" hash )
        string( APPEND hashes "${input} ${hash}\n" )
    endforeach()

    set( output_dir "${wxLua_BINARY_DIR}/genwxbind/wxLua" )
    set( work_dir   "${wxLua_BINARY_DIR}/genwxbind/work" )
    set( stamp_file "${wxLua_BINARY_DIR}/genwxbind/inputs.txt" )

    set( old_hashes "" )
    if (EXISTS "${stamp_file}")
        file( READ "${stamp_file}" old_hashes )
    endif()

    if ("${hashes}" STREQUAL "${old_hashes}")
        message(STATUS "* The regenerated wxLua bindings are up to date.")
        set( wxLuaBind_GENERATED_DIR "${output_dir}" PARENT_SCOPE )
        return()
    endif()

    message(STATUS "* Regenerating the wxLua bindings with ${wxLua_LUA_EXECUTABLE}, this takes a while.")
    file( REMOVE "${stamp_file}" )

    # The rules files use paths relative to bindings/, so run the generator in
    # a copy of the inputs with the same directory layout.
    file( REMOVE_RECURSE "${work_dir}" )
    foreach( input ${inputs} )
        file( RELATIVE_PATH name "${wxLua_ROOT_DIR}" "${input}" )
        get_filename_component( dir "${name}" DIRECTORY )
        file( COPY "${input}" DESTINATION "${work_dir}/${dir}" )
    endforeach()
    file( MAKE_DIRECTORY
          "${work_dir}/modules/wxbind/include"
          "${work_dir}/modules/wxbind/src"
          "${work_dir}/modules/wxlua/debugger" )

    foreach( rules_file ${wxLuaBind_RULES} )
        WXLUA_RUN_GENWXBIND( "${work_dir}/bindings" genwxbind.lua ${rules_file} )
    endforeach()
    WXLUA_RUN_GENWXBIND( "${work_dir}/apps/wxluacan"
                         ../../bindings/genwxbind.lua wxluacan_rules.lua )

    # Update only the files that differ to avoid needless recompiling
    file( GLOB_RECURSE new_files RELATIVE "${work_dir}"
          "${work_dir}/*.cpp" "${work_dir}/*.h"
          "${work_dir}/bindings/wxwidgets/wx_datatypes.lua" )
    file( GLOB_RECURSE old_files RELATIVE "${output_dir}" "${output_dir}/*" )
    set( updated 0 )
    foreach( name ${new_files} )
        set( old_hash "" )
        if (EXISTS "${output_dir}/${name}")
            file( SHA256 "${output_dir}/${name}" old_hash )
        endif()
        file( SHA256 "${work_dir}/${name}" new_hash )
        if (NOT "${old_hash}" STREQUAL "${new_hash}")
            get_filename_component( dir "${name}" DIRECTORY )
            file( MAKE_DIRECTORY "${output_dir}/${dir}" )
            file( RENAME "${work_dir}/${name}" "${output_dir}/${name}" )
            math( EXPR updated "${updated} + 1" )
        endif()
    endforeach()
    foreach( name ${old_files} )
        if (NOT "${name}" IN_LIST new_files)
            file( REMOVE "${output_dir}/${name}" )
        endif()
    endforeach()
    file( REMOVE_RECURSE "${work_dir}" )
    file( WRITE "${stamp_file}" "${hashes}" )

    message(STATUS "* Regenerated the wxLua bindings, ${updated} files updated.")
    set( wxLuaBind_GENERATED_DIR "${output_dir}" PARENT_SCOPE )
endfunction()

# ---------------------------------------------------------------------------
# Replace the committed binding files in a list of files with the regenerated
# ones. Called by ADD_LIBRARY_FULL() and ADD_EXECUTABLE_FULL().
# ---------------------------------------------------------------------------

function( WXLUA_USE_GENERATED_BINDINGS file_list )
    set( files )
    foreach( f ${${file_list}} )
        if (IS_ABSOLUTE "${f}")
            file( RELATIVE_PATH name "${wxLua_ROOT_DIR}" "${f}" )
            if (EXISTS "${wxLuaBind_GENERATED_DIR}/${name}")
                set( f "${wxLuaBind_GENERATED_DIR}/${name}" )
            endif()
        endif()
        list( APPEND files "${f}" )
    endforeach()
    if (files)
        list( REMOVE_DUPLICATES files )
    endif()
    set( ${file_list} ${files} PARENT_SCOPE )
endfunction()
