require "spec"
require "json"
require "spirv"
require "../src/slang"

private FIXTURES = File.join(__DIR__, "fixtures")
private MATERIAL = File.join(FIXTURES, "material.slang")

private def compiler : Slang::Compiler
  Slang::Compiler.new
end

private def material(macros = {} of String => String) : Slang::Program
  compiler.program(MATERIAL, search_paths: [FIXTURES], macros: macros)
end

describe Slang::Compiler do
  it "links the pinned Slang release" do
    compiler.version.should eq(Slang::RELEASE)
  end

  it "reports compile errors with Slang's diagnostics" do
    error = expect_raises(Slang::Error, /could not compile broken\.slang/) do
      compiler.program("broken.slang", source: "float4 broken(")
    end
    error.diagnostics.should contain("broken.slang")
    error.diagnostics.should contain("error")
  end

  it "resolves imports beside the module and through search paths" do
    compiler.program(MATERIAL).entry_points.size.should eq(2)
    elsewhere = File.join(Dir.tempdir, "garnet-slang-spec", "material.slang")
    error = expect_raises(Slang::Error) { compiler.program(elsewhere, source: File.read(MATERIAL)) }
    error.diagnostics.should contain("lib.tone")
    compiler.program(elsewhere, source: File.read(MATERIAL), search_paths: [FIXTURES]).entry_points.size.should eq(2)
  end

  it "rejects unknown profiles and NUL bytes" do
    expect_raises(Slang::Error, /Unknown Slang profile/) do
      compiler.program(MATERIAL, search_paths: [FIXTURES], profile: "spirv_9_9")
    end
    expect_raises(ArgumentError, /NUL/) { compiler.program(MATERIAL, search_paths: ["a\0b"]) }
  end

  it "refuses use after close" do
    closed = compiler
    program = closed.program(MATERIAL, search_paths: [FIXTURES])
    closed.close
    closed.closed?.should be_true
    expect_raises(Slang::Error, /closed/) { closed.program(MATERIAL) }
    expect_raises(Slang::Error, /closed/) { program.spirv(0) }
    closed.close
    # The program still holds the global session, so releasing it after the
    # compiler (explicitly, or later from the GC) is safe.
    program.close
    # Neither the compiler nor the program is referenced after this line.
    compiler.program(MATERIAL, search_paths: [FIXTURES]).entry_points.size.should eq(2)
    GC.collect
  end
end

describe Slang::Program do
  it "lists every [shader] entry point with its stage" do
    material.entry_points.should eq([
      Slang::EntryPoint.new("surfaceVertex", :vertex),
      Slang::EntryPoint.new("surfaceFragment", :fragment),
    ])
  end

  it "generates SPIR-V that keeps entry point names, locations and bindings" do
    program = material
    vertex = SPIRV::Module.parse(program.spirv("surfaceVertex"))
    entry = vertex.entry_points.first
    entry.name.should eq("surfaceVertex")
    entry.model.should eq(SPIRV::ExecutionModel::Vertex)
    vertex.inputs(entry).compact_map(&.location).should eq([0])
    vertex.outputs(entry).compact_map(&.location).should eq([0])
    fragment = SPIRV::Module.parse(program.spirv("surfaceFragment"))
    fragment.resources.map { |resource| {resource.kind, resource.binding} }.should eq([
      {SPIRV::Resource::Kind::SampledImage, 1_u32},
      {SPIRV::Resource::Kind::UniformBlock, 2_u32},
    ])
  end

  it "stores matrices in GLSL column-major order by default" do
    # Slang maps HLSL rows to SPIR-V columns, so GLSL's column-major memory
    # order appears as RowMajor on the transposed SPIR-V matrix type.
    transform = ->(program : Slang::Program) do
      vertex = SPIRV::Module.parse(program.spirv("surfaceVertex"))
      vertex.block(vertex.resources.find!(&.kind.uniform_block?).type.id).members.find!(&.name.==("transform"))
    end
    glsl = transform.call(material)
    glsl.row_major.should be_true
    glsl.offset.should eq(32)
    glsl.matrix_stride.should eq(16)
    hlsl = transform.call(compiler.program(MATERIAL, column_major: false))
    hlsl.row_major.should be_false
  end

  it "applies preprocessor definitions" do
    plain = material.spirv("surfaceFragment")
    flipped = material({"GARNET_FLIP" => "1"}).spirv("surfaceFragment")
    flipped.should_not eq(plain)
  end

  it "reflects uniform layouts and user attributes as JSON" do
    json = JSON.parse(material.reflection)
    params = json["parameters"].as_a.find!(&.["name"].==("params"))
    fields = params["type"]["elementType"]["fields"].as_a
    exposure = fields.find!(&.["name"].==("exposure"))
    exposure["userAttribs"].as_a.map(&.["name"]).should eq(["Range"])
    exposure["userAttribs"][0]["arguments"].as_a.map(&.as_f).should eq([0.0, 4.0])
    tint = fields.find!(&.["name"].==("tint"))
    tint["userAttribs"][0]["name"].should eq("Color")
    tint["binding"]["offset"].should eq(16)
  end

  it "finds entry points by name" do
    program = material
    program.index("surfaceFragment").should eq(1)
    expect_raises(Slang::Error, /No entry point named missing/) { program.index("missing") }
    expect_raises(IndexError) { program.spirv(5) }
  end
end
