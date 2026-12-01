/* A small C interface over Slang's C++ COM API, for Crystal's FFI.
 *
 * Every function returns a SlangResult: zero or positive on success, negative
 * on failure. Strings and buffers handed out through `out` parameters are
 * allocated with malloc; release them with garnet_slang_free. */
#ifndef GARNET_SLANG_H
#define GARNET_SLANG_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct garnet_slang_compiler garnet_slang_compiler;
typedef struct garnet_slang_program garnet_slang_program;

typedef struct garnet_slang_macro {
    const char* name;
    const char* value;
} garnet_slang_macro;

typedef struct garnet_slang_options {
    /* The module's path, used for diagnostics and relative imports. */
    const char* path;
    /* The module source text. */
    const char* source;
    const char* const* search_paths;
    int32_t search_path_count;
    const garnet_slang_macro* macros;
    int32_t macro_count;
    /* A SPIR-V profile name such as "spirv_1_3". */
    const char* profile;
    /* Nonzero for column-major matrix layout (GLSL conventions). */
    int32_t column_major;
    /* Nonzero to keep entry point names in SPIR-V instead of "main". */
    int32_t use_entry_point_names;
} garnet_slang_options;

/* Creates a compiler that owns one Slang global session. */
int32_t garnet_slang_compiler_create(garnet_slang_compiler** compiler, char** error);
void garnet_slang_compiler_destroy(garnet_slang_compiler* compiler);
/* The Slang build tag, such as "2026.21". The string lives as long as the compiler. */
const char* garnet_slang_compiler_version(garnet_slang_compiler* compiler);

/* Loads, checks and links one module with all of its [shader(...)] entry
 * points for a SPIR-V target. *diagnostics receives warnings on success and
 * errors on failure (NULL when there are none). */
int32_t garnet_slang_program_create(garnet_slang_compiler* compiler, const garnet_slang_options* options,
                                    garnet_slang_program** program, char** diagnostics);
void garnet_slang_program_destroy(garnet_slang_program* program);

int32_t garnet_slang_program_entry_count(garnet_slang_program* program);
/* The name of entry point *index*. The string lives as long as the program. */
const char* garnet_slang_program_entry_name(garnet_slang_program* program, int32_t index);
/* The SlangStage of entry point *index*. */
int32_t garnet_slang_program_entry_stage(garnet_slang_program* program, int32_t index);

/* Generates SPIR-V for entry point *index*. */
int32_t garnet_slang_program_entry_code(garnet_slang_program* program, int32_t index,
                                        void** code, size_t* size, char** diagnostics);

/* Serializes the linked program's reflection, including user attributes, as JSON. */
int32_t garnet_slang_program_reflection_json(garnet_slang_program* program, char** json, char** diagnostics);

void garnet_slang_free(void* pointer);

#ifdef __cplusplus
}
#endif

#endif
