{% begin %}
  # Forward slashes: Windows backslashes would read as escapes in the strings below.
  {% native = "#{__DIR__}/../native".gsub(/\\/, "/") %}
  {% library = "#{native.id}/vendor/slang-#{read_file("#{native.id}/SLANG_VERSION").strip.id}/lib" %}
  {% if flag?(:darwin) %}
    @[Link(ldflags: "{{ native.id }}/libgarnet-slang.a -L{{ library.id }} -lslang-compiler -Wl,-rpath,{{ library.id }}")]
    @[Link("c++")]
  {% elsif flag?(:win32) %}
    # Windows has no rpath: slang-compiler.dll (in the release's bin/) must be
    # beside the executable or on PATH.
    @[Link(ldflags: "{{ native.id }}/garnet-slang.lib {{ library.id }}/slang-compiler.lib")]
  {% else %}
    @[Link(ldflags: "{{ native.id }}/libgarnet-slang.a -L{{ library.id }} -lslang-compiler -Wl,-rpath,{{ library.id }} -lstdc++")]
  {% end %}
  # Raw bindings to Garnet's C shim over Slang (`native/garnet_slang.h`).
  #
  # Prefer the typed `Slang` wrapper. Results are SlangResult codes: negative
  # on failure. Strings and buffers returned through pointers are malloc'd and
  # released with `free`.
  lib LibSlang
    alias Compiler = Void*
    alias Program = Void*

    struct Macro
      name : UInt8*
      value : UInt8*
    end

    struct Options
      path : UInt8*
      source : UInt8*
      search_paths : UInt8**
      search_path_count : Int32
      macros : Macro*
      macro_count : Int32
      profile : UInt8*
      column_major : Int32
      use_entry_point_names : Int32
    end

    fun compiler_create = garnet_slang_compiler_create(compiler : Compiler*, error : UInt8**) : Int32
    fun compiler_destroy = garnet_slang_compiler_destroy(compiler : Compiler) : Void
    fun compiler_version = garnet_slang_compiler_version(compiler : Compiler) : UInt8*
    fun program_create = garnet_slang_program_create(compiler : Compiler, options : Options*, program : Program*, diagnostics : UInt8**) : Int32
    fun program_destroy = garnet_slang_program_destroy(program : Program) : Void
    fun program_entry_count = garnet_slang_program_entry_count(program : Program) : Int32
    fun program_entry_name = garnet_slang_program_entry_name(program : Program, index : Int32) : UInt8*
    fun program_entry_stage = garnet_slang_program_entry_stage(program : Program, index : Int32) : Int32
    fun program_entry_code = garnet_slang_program_entry_code(program : Program, index : Int32, code : Void**, size : LibC::SizeT*, diagnostics : UInt8**) : Int32
    fun program_reflection_json = garnet_slang_program_reflection_json(program : Program, json : UInt8**, diagnostics : UInt8**) : Int32
    fun free = garnet_slang_free(pointer : Void*) : Void
  end
{% end %}
