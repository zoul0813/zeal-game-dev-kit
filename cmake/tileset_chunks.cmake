set(_ZGDK_TOOLS_DIR "${CMAKE_CURRENT_LIST_DIR}/../tools")

# tileset_chunks(target GIF <gif> | FILES <gif> [<gif>...]
#                [FORMAT lz|rle|none|4bit|2bit|1bit] [MAX <bytes>]
#                [TILESET <tch>] [PALETTE <ztp>] [BUILD_DIR <dir>]
#                [UNIQUE] [TILEMAP] [COLORS <n>] [STRIP <n>])
# Converts each GIF with the Video Board SDK's gif2zeal.py and splits the tileset into a chunked .tch
# (tools/zts_chunks.py), to stream with tileset_load_chunks() (zgdk/tileset.h) through a MAX byte buffer.
# The .tch and .ztp are build outputs: pack them into an archive, copy them next to the program, or embed them.
# Arguments:
# - target: target that depends on the generated files.
# - GIF: source GIF. FILES: several, all converted with the same options.
# - FORMAT: tile data, and the loader to pass to tileset_load_chunks(): lz (default, gfx_tileset_load_lz),
#   rle (gfx_tileset_load_rle), none (gfx_tileset_load_none), 4bit/2bit/1bit (gfx_tileset_load_4bit, ...).
#   lz and rle need an 8-bit video mode.
# - MAX: largest chunk in bytes, the game's load buffer (default 2048).
# - TILESET / PALETTE: output paths (default BUILD_DIR/<gif name>.tch and .ztp). TILESET takes one GIF.
#   GIFs given the same PALETTE share it, in one call or several: the first one writes it, and the build
#   checks that the others use the same colors (tools/check_palette.py).
# - BUILD_DIR: directory for generated files (default ${CMAKE_BINARY_DIR}/assets).
# - TILEMAP: also write BUILD_DIR/<gif name>.ztm, the tile numbers that rebuild the picture (gif2zeal -m).
# - UNIQUE, COLORS, STRIP: passed to gif2zeal (-u, -c, -s).
# Example:
# tileset_chunks(my_game GIF assets/tiles.gif FORMAT lz MAX 2048)
# tileset_chunks(my_game PALETTE assets/game.ztp FILES assets/hero.gif assets/enemies.gif)
function(tileset_chunks target)
    cmake_parse_arguments(TCH "UNIQUE;TILEMAP" "GIF;FORMAT;MAX;TILESET;PALETTE;BUILD_DIR;COLORS;STRIP" "FILES" ${ARGN})

    set(gifs ${TCH_GIF} ${TCH_FILES})
    list(LENGTH gifs gif_count)
    if(gif_count EQUAL 0)
        message(FATAL_ERROR "tileset_chunks: GIF is required")
    endif()
    if(TCH_TILESET AND gif_count GREATER 1)
        message(FATAL_ERROR "tileset_chunks: TILESET can only be used with one GIF")
    endif()
    if(NOT TCH_FORMAT)
        set(TCH_FORMAT lz)
    endif()
    if(NOT TCH_MAX)
        set(TCH_MAX 2048)
    endif()
    if(NOT TCH_BUILD_DIR)
        set(TCH_BUILD_DIR "${CMAKE_BINARY_DIR}/assets")
    endif()

    if(TCH_FORMAT STREQUAL "lz")
        set(gif_args -z lz)
    elseif(TCH_FORMAT STREQUAL "rle")
        set(gif_args -z rle)
    elseif(TCH_FORMAT STREQUAL "none")
        set(gif_args "")
    elseif(TCH_FORMAT STREQUAL "4bit")
        set(gif_args -b 4)
    elseif(TCH_FORMAT STREQUAL "2bit")
        set(gif_args -b 2)
    elseif(TCH_FORMAT STREQUAL "1bit")
        set(gif_args -b 1)
    else()
        message(FATAL_ERROR "tileset_chunks: FORMAT must be lz, rle, none, 4bit, 2bit or 1bit, not '${TCH_FORMAT}'")
    endif()
    if(TCH_UNIQUE)
        list(APPEND gif_args -u)
    endif()
    if(TCH_COLORS)
        list(APPEND gif_args -c ${TCH_COLORS})
    endif()
    if(TCH_STRIP)
        list(APPEND gif_args -s ${TCH_STRIP})
    endif()

    if(NOT Python3_EXECUTABLE)
        find_package(Python3 REQUIRED COMPONENTS Interpreter)
    endif()

    foreach(gif ${gifs})
        _tileset_chunks_one(${target} "${gif}")
    endforeach()
endfunction()

# One GIF of a tileset_chunks() call; reads its TCH_ options and gif_args.
function(_tileset_chunks_one target gif)
    get_filename_component(gif_abs "${gif}" ABSOLUTE BASE_DIR "${CMAKE_SOURCE_DIR}")
    get_filename_component(stem "${gif}" NAME_WE)
    set(shares_palette FALSE)
    if(TCH_PALETTE)
        set(shares_palette TRUE)
    else()
        set(TCH_PALETTE "${TCH_BUILD_DIR}/${stem}.ztp")
    endif()
    if(NOT TCH_TILESET)
        set(TCH_TILESET "${TCH_BUILD_DIR}/${stem}.tch")
    endif()
    get_filename_component(tch "${TCH_TILESET}" ABSOLUTE BASE_DIR "${CMAKE_BINARY_DIR}")
    get_filename_component(ztp "${TCH_PALETTE}" ABSOLUTE BASE_DIR "${CMAKE_BINARY_DIR}")
    get_filename_component(tch_dir "${tch}" DIRECTORY)
    get_filename_component(ztp_dir "${ztp}" DIRECTORY)
    file(RELATIVE_PATH tch_rel "${CMAKE_BINARY_DIR}" "${tch}")
    string(MAKE_C_IDENTIFIER "${target}_${tch_rel}" custom_target)

    # gif2zeal's .zts is only a step on the way to the .tch: keep it out of the output directories,
    # so they can be packed or copied whole
    set(work_dir "${CMAKE_BINARY_DIR}/CMakeFiles/tileset_chunks/${custom_target}")
    set(zts "${work_dir}/${stem}.zts")

    set(gif2zeal "$ENV{ZVB_SDK_PATH}/tools/zeal2gif/gif2zeal.py")
    set(zts_chunks "${_ZGDK_TOOLS_DIR}/zts_chunks.py")
    set(outputs ${tch})
    set(depends ${gif_abs} ${gif2zeal} ${zts_chunks})

    # The first GIF to name a palette writes it. Later ones that ask for the same PALETTE share it.
    get_property(ztp_target GLOBAL PROPERTY "ZGDK_PALETTE_TARGET:${ztp}")
    set(check_palette)
    if(shares_palette AND ztp_target)
        set(gif_ztp "${work_dir}/${stem}.ztp")
        set(checker "${_ZGDK_TOOLS_DIR}/check_palette.py")
        set(check_palette COMMAND ${Python3_EXECUTABLE} ${checker} ${gif_abs} ${ztp} --format ${TCH_FORMAT}
                --zvb $ENV{ZVB_SDK_PATH})
        if(TCH_STRIP)
            list(APPEND check_palette --strip ${TCH_STRIP})
        endif()
        list(APPEND depends ${ztp} ${checker})
    else()
        set(ztp_target)
        set(gif_ztp "${ztp}")
        list(APPEND outputs ${ztp})
        set_property(GLOBAL PROPERTY "ZGDK_PALETTE_TARGET:${ztp}" ${custom_target})
    endif()

    set(tilemap_args)
    if(TCH_TILEMAP)
        get_filename_component(ztm "${TCH_BUILD_DIR}/${stem}.ztm" ABSOLUTE BASE_DIR "${CMAKE_BINARY_DIR}")
        set(tilemap_args -m ${ztm})
        list(APPEND outputs ${ztm})
    endif()

    add_custom_command(
        OUTPUT ${outputs}
        COMMAND ${CMAKE_COMMAND} -E make_directory ${TCH_BUILD_DIR} ${work_dir}
        COMMAND ${CMAKE_COMMAND} -E make_directory ${tch_dir} ${ztp_dir}
        ${check_palette}
        COMMAND ${Python3_EXECUTABLE} ${gif2zeal} -i ${gif_abs} -t ${zts} -p ${gif_ztp} ${tilemap_args}
                -o ${TCH_BUILD_DIR} ${gif_args}
        COMMAND ${Python3_EXECUTABLE} ${zts_chunks} ${zts} ${tch} --format ${TCH_FORMAT} --max ${TCH_MAX}
                --zvb $ENV{ZVB_SDK_PATH}
        DEPENDS ${depends}
        COMMENT "Chunking tileset ${stem}.gif (${TCH_FORMAT}, max ${TCH_MAX})"
        VERBATIM
    )
    add_custom_target(${custom_target} ALL DEPENDS ${outputs})
    if(ztp_target)
        add_dependencies(${custom_target} ${ztp_target})
    endif()
    add_dependencies(${target} ${custom_target})
endfunction()
