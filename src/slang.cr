require "./lib_slang"

# Compiles Slang shader modules to SPIR-V, in process.
#
# ```
# compiler = Slang::Compiler.new
# program = compiler.program("shaders/mesh3d.slang", search_paths: ["shaders"],
#   macros: {"GARNET_VULKAN" => "1"})
# program.entry_points      # => [Slang::EntryPoint(name: "mesh3dVertex", stage: Vertex), ...]
# spirv = program.spirv(0)  # SPIR-V for the first entry point
# json = program.reflection # Slang reflection JSON, user attributes included
# ```
#
# A `Compiler` owns one Slang global session, which is expensive to create,
# so reuse it. Neither compilers nor programs are thread-safe.
module Slang
  VERSION = "0.1.0"

  # The Slang release this shard pins and links.
  RELEASE = {{ read_file("#{__DIR__}/../native/SLANG_VERSION").strip }}

  # A compile failure. `#diagnostics` holds Slang's messages.
  class Error < Exception
    getter diagnostics : String

    def initialize(message : String, @diagnostics : String = "")
      super(@diagnostics.empty? ? message : "#{message}:\n#{@diagnostics}")
    end
  end

  # A pipeline stage (`SlangStage`).
  enum Stage
    None          =  0
    Vertex        =  1
    Hull          =  2
    Domain        =  3
    Geometry      =  4
    Fragment      =  5
    Compute       =  6
    RayGeneration =  7
    Intersection  =  8
    AnyHit        =  9
    ClosestHit    = 10
    Miss          = 11
    Callable      = 12
    Mesh          = 13
    Amplification = 14
  end

  record EntryPoint, name : String, stage : Stage

  # Owns a Slang global session.
  class Compiler
    @handle : LibSlang::Compiler
    @closed = false

    def initialize
      result = LibSlang.compiler_create(out handle, out error)
      unless result >= 0
        raise Error.new("Slang global session creation failed (#{result})", Slang.take(error))
      end
      @handle = handle
    end

    # The linked Slang build tag.
    def version : String
      live!
      String.new(LibSlang.compiler_version(@handle))
    end

    # Loads, checks and links the module at *path* with every `[shader(...)]`
    # entry point for a SPIR-V target.
    #
    # *search_paths* resolve `import`s. *macros* are preprocessor definitions.
    # *column_major* selects GLSL matrix conventions. With
    # *use_entry_point_names*, SPIR-V keeps entry point names instead of `main`.
    def program(path : String, *, source : String = File.read(path), search_paths : Enumerable(String) = [] of String,
                macros : Hash(String, String) = {} of String => String, profile : String = "spirv_1_3",
                column_major : Bool = true, use_entry_point_names : Bool = true) : Program
      live!
      {path, source, profile}.each { |text| Slang.check_text(text) }
      paths = search_paths.map { |item| Slang.check_text(item) }
      path_pointers = paths.map(&.to_unsafe)
      macro_list = macros.map { |name, value| LibSlang::Macro.new(name: Slang.check_text(name).to_unsafe, value: Slang.check_text(value).to_unsafe) }
      options = LibSlang::Options.new(
        path: path.to_unsafe, source: source.to_unsafe,
        search_paths: path_pointers.to_unsafe, search_path_count: path_pointers.size,
        macros: macro_list.to_unsafe, macro_count: macro_list.size,
        profile: profile.to_unsafe, column_major: column_major ? 1 : 0,
        use_entry_point_names: use_entry_point_names ? 1 : 0)
      result = LibSlang.program_create(@handle, pointerof(options), out program, out diagnostics)
      messages = Slang.take(diagnostics)
      raise Error.new("Slang could not compile #{path}", messages) unless result >= 0
      Program.new(self, program, messages)
    end

    def close : Nil
      return if @closed
      @closed = true
      LibSlang.compiler_destroy(@handle)
    end

    def closed? : Bool
      @closed
    end

    def finalize
      close
    end

    private def live! : Nil
      raise Error.new("Compiler is closed") if @closed
    end
  end

  # A linked module and its entry points.
  class Program
    # Warnings from compiling and linking.
    getter warnings : String
    @closed = false

    protected def initialize(@compiler : Compiler, @handle : LibSlang::Program, @warnings : String)
    end

    def entry_points : Array(EntryPoint)
      live!
      Array.new(LibSlang.program_entry_count(@handle)) do |index|
        EntryPoint.new(String.new(LibSlang.program_entry_name(@handle, index)),
          Stage.new(LibSlang.program_entry_stage(@handle, index)))
      end
    end

    # The index of the entry point named *name*.
    def index(name : String) : Int32
      entry_points.index(&.name.==(name)) || raise Error.new("No entry point named #{name}")
    end

    # SPIR-V for the entry point at *index*.
    def spirv(index : Int) : Bytes
      live!
      count = LibSlang.program_entry_count(@handle)
      raise IndexError.new("Entry point #{index} outside 0...#{count}") unless 0 <= index < count
      result = LibSlang.program_entry_code(@handle, index.to_i32, out code, out size, out diagnostics)
      messages = Slang.take(diagnostics)
      raise Error.new("Slang could not generate SPIR-V for entry point #{index}", messages) unless result >= 0
      begin
        Bytes.new(size).tap(&.copy_from(code.as(UInt8*), size))
      ensure
        LibSlang.free(code)
      end
    end

    # :ditto:
    def spirv(name : String) : Bytes
      spirv(index(name))
    end

    # Slang's JSON reflection of the linked program: parameters with their
    # bindings and uniform layouts, entry points and user attributes.
    def reflection : String
      live!
      result = LibSlang.program_reflection_json(@handle, out json, out diagnostics)
      messages = Slang.take(diagnostics)
      raise Error.new("Slang could not serialize reflection", messages) unless result >= 0
      Slang.take(json)
    end

    def close : Nil
      return if @closed
      @closed = true
      LibSlang.program_destroy(@handle)
    end

    def finalize
      close
    end

    private def live! : Nil
      raise Error.new("Program is closed") if @closed
      raise Error.new("Compiler is closed") if @compiler.closed?
    end
  end

  # Copies and frees a malloc'd C string; nil becomes "".
  protected def self.take(pointer : UInt8*) : String
    return "" if pointer.null?
    String.new(pointer).tap { LibSlang.free(pointer.as(Void*)) }
  end

  protected def self.check_text(text : String) : String
    raise ArgumentError.new("Expected text without NUL bytes") if text.includes?('\0')
    text
  end
end
