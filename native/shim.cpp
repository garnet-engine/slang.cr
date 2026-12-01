// Implements garnet_slang.h over Slang's C++ COM API.
#include "garnet_slang.h"

#include <slang-com-ptr.h>
#include <slang.h>

#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

using Slang::ComPtr;

struct garnet_slang_compiler {
    ComPtr<slang::IGlobalSession> global;
};

struct garnet_slang_program {
    // Sessions do not keep their global session alive, so each program holds
    // a reference of its own. Declared first, it is released last, after the
    // session, even when the compiler was destroyed before the program.
    ComPtr<slang::IGlobalSession> global;
    ComPtr<slang::ISession> session;
    ComPtr<slang::IComponentType> linked;
    slang::ProgramLayout* layout = nullptr;
};

namespace {

char* copy_string(const char* text, size_t length) {
    char* copy = static_cast<char*>(std::malloc(length + 1));
    if (!copy) return nullptr;
    std::memcpy(copy, text, length);
    copy[length] = '\0';
    return copy;
}

char* copy_string(const std::string& text) {
    return copy_string(text.data(), text.size());
}

// Appends a diagnostics blob to *text*.
void collect(std::string& text, slang::IBlob* blob) {
    if (!blob || blob->getBufferSize() == 0) return;
    const char* data = static_cast<const char*>(blob->getBufferPointer());
    size_t size = blob->getBufferSize();
    while (size > 0 && data[size - 1] == '\0') size--;
    if (!text.empty() && text.back() != '\n') text.push_back('\n');
    text.append(data, size);
}

void hand_out(char** out, const std::string& text) {
    if (out) *out = text.empty() ? nullptr : copy_string(text);
}

// The module name Slang uses for a path: its file name without extension.
std::string module_name(const char* path) {
    std::string name(path);
    size_t slash = name.find_last_of("/\\");
    if (slash != std::string::npos) name = name.substr(slash + 1);
    size_t dot = name.find_last_of('.');
    if (dot != std::string::npos) name = name.substr(0, dot);
    return name;
}

} // namespace

extern "C" {

int32_t garnet_slang_compiler_create(garnet_slang_compiler** compiler, char** error) {
    if (!compiler) return SLANG_E_INVALID_ARG;
    *compiler = nullptr;
    auto* created = new (std::nothrow) garnet_slang_compiler();
    if (!created) return SLANG_E_OUT_OF_MEMORY;
    SlangGlobalSessionDesc desc = {};
    SlangResult result = slang::createGlobalSession(&desc, created->global.writeRef());
    if (SLANG_FAILED(result)) {
        delete created;
        hand_out(error, "Slang global session creation failed");
        return result;
    }
    *compiler = created;
    return SLANG_OK;
}

void garnet_slang_compiler_destroy(garnet_slang_compiler* compiler) {
    delete compiler;
}

const char* garnet_slang_compiler_version(garnet_slang_compiler* compiler) {
    return compiler ? compiler->global->getBuildTagString() : "";
}

int32_t garnet_slang_program_create(garnet_slang_compiler* compiler, const garnet_slang_options* options,
                                    garnet_slang_program** program, char** diagnostics) {
    if (diagnostics) *diagnostics = nullptr;
    if (!compiler || !options || !program || !options->path || !options->source || !options->profile)
        return SLANG_E_INVALID_ARG;
    *program = nullptr;
    std::string messages;

    slang::TargetDesc target = {};
    target.format = SLANG_SPIRV;
    target.profile = compiler->global->findProfile(options->profile);
    if (target.profile == SLANG_PROFILE_UNKNOWN) {
        hand_out(diagnostics, std::string("Unknown Slang profile ") + options->profile);
        return SLANG_E_INVALID_ARG;
    }

    std::vector<slang::PreprocessorMacroDesc> macros;
    for (int32_t index = 0; index < options->macro_count; index++)
        macros.push_back({options->macros[index].name, options->macros[index].value});

    slang::CompilerOptionEntry entry_names = {};
    entry_names.name = slang::CompilerOptionName::VulkanUseEntryPointName;
    entry_names.value.kind = slang::CompilerOptionValueKind::Int;
    entry_names.value.intValue0 = options->use_entry_point_names ? 1 : 0;

    slang::SessionDesc desc = {};
    desc.targets = &target;
    desc.targetCount = 1;
    desc.defaultMatrixLayoutMode = options->column_major ? SLANG_MATRIX_LAYOUT_COLUMN_MAJOR : SLANG_MATRIX_LAYOUT_ROW_MAJOR;
    desc.searchPaths = options->search_paths;
    desc.searchPathCount = options->search_path_count;
    desc.preprocessorMacros = macros.empty() ? nullptr : macros.data();
    desc.preprocessorMacroCount = static_cast<SlangInt>(macros.size());
    desc.compilerOptionEntries = &entry_names;
    desc.compilerOptionEntryCount = 1;

    auto* created = new (std::nothrow) garnet_slang_program();
    if (!created) return SLANG_E_OUT_OF_MEMORY;
    created->global = compiler->global;
    SlangResult result = compiler->global->createSession(desc, created->session.writeRef());
    if (SLANG_FAILED(result)) {
        delete created;
        hand_out(diagnostics, "Slang session creation failed");
        return result;
    }

    ComPtr<slang::IBlob> blob;
    slang::IModule* module = created->session->loadModuleFromSourceString(
        module_name(options->path).c_str(), options->path, options->source, blob.writeRef());
    collect(messages, blob);
    if (!module) {
        delete created;
        hand_out(diagnostics, messages.empty() ? "Slang could not load the module" : messages);
        return SLANG_FAIL;
    }

    std::vector<ComPtr<slang::IEntryPoint>> entries;
    std::vector<slang::IComponentType*> components = {module};
    for (SlangInt32 index = 0; index < module->getDefinedEntryPointCount(); index++) {
        ComPtr<slang::IEntryPoint> entry;
        result = module->getDefinedEntryPoint(index, entry.writeRef());
        if (SLANG_FAILED(result)) {
            delete created;
            hand_out(diagnostics, "Slang could not read a defined entry point");
            return result;
        }
        components.push_back(entry.get());
        entries.push_back(entry);
    }

    ComPtr<slang::IComponentType> composite;
    blob = nullptr;
    result = created->session->createCompositeComponentType(components.data(), static_cast<SlangInt>(components.size()),
                                                            composite.writeRef(), blob.writeRef());
    collect(messages, blob);
    if (SLANG_FAILED(result)) {
        delete created;
        hand_out(diagnostics, messages);
        return result;
    }

    blob = nullptr;
    result = composite->link(created->linked.writeRef(), blob.writeRef());
    collect(messages, blob);
    if (SLANG_FAILED(result)) {
        delete created;
        hand_out(diagnostics, messages);
        return result;
    }

    blob = nullptr;
    created->layout = created->linked->getLayout(0, blob.writeRef());
    collect(messages, blob);
    if (!created->layout) {
        delete created;
        hand_out(diagnostics, messages.empty() ? "Slang could not lay out the program" : messages);
        return SLANG_FAIL;
    }
    hand_out(diagnostics, messages);
    *program = created;
    return SLANG_OK;
}

void garnet_slang_program_destroy(garnet_slang_program* program) {
    delete program;
}

int32_t garnet_slang_program_entry_count(garnet_slang_program* program) {
    return program ? static_cast<int32_t>(program->layout->getEntryPointCount()) : 0;
}

const char* garnet_slang_program_entry_name(garnet_slang_program* program, int32_t index) {
    if (!program || index < 0 || index >= garnet_slang_program_entry_count(program)) return nullptr;
    return program->layout->getEntryPointByIndex(index)->getName();
}

int32_t garnet_slang_program_entry_stage(garnet_slang_program* program, int32_t index) {
    if (!program || index < 0 || index >= garnet_slang_program_entry_count(program)) return SLANG_STAGE_NONE;
    return program->layout->getEntryPointByIndex(index)->getStage();
}

int32_t garnet_slang_program_entry_code(garnet_slang_program* program, int32_t index,
                                        void** code, size_t* size, char** diagnostics) {
    if (diagnostics) *diagnostics = nullptr;
    if (!program || !code || !size || index < 0 || index >= garnet_slang_program_entry_count(program))
        return SLANG_E_INVALID_ARG;
    *code = nullptr;
    *size = 0;
    ComPtr<slang::IBlob> blob;
    ComPtr<slang::IBlob> messages;
    SlangResult result = program->linked->getEntryPointCode(index, 0, blob.writeRef(), messages.writeRef());
    std::string text;
    collect(text, messages);
    hand_out(diagnostics, text);
    if (SLANG_FAILED(result)) return result;
    *size = blob->getBufferSize();
    *code = std::malloc(*size);
    if (!*code) return SLANG_E_OUT_OF_MEMORY;
    std::memcpy(*code, blob->getBufferPointer(), *size);
    return SLANG_OK;
}

int32_t garnet_slang_program_reflection_json(garnet_slang_program* program, char** json, char** diagnostics) {
    if (diagnostics) *diagnostics = nullptr;
    if (!program || !json) return SLANG_E_INVALID_ARG;
    *json = nullptr;
    ComPtr<slang::IBlob> blob;
    SlangResult result = program->layout->toJson(blob.writeRef());
    if (SLANG_FAILED(result)) {
        hand_out(diagnostics, "Slang could not serialize reflection");
        return result;
    }
    const char* text = static_cast<const char*>(blob->getBufferPointer());
    size_t length = blob->getBufferSize();
    while (length > 0 && text[length - 1] == '\0') length--;
    *json = copy_string(text, length);
    return *json ? SLANG_OK : SLANG_E_OUT_OF_MEMORY;
}

void garnet_slang_free(void* pointer) {
    std::free(pointer);
}

} // extern "C"
