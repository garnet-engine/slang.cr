import lib.tone;

[__AttributeUsage(_AttributeTargets.Var)]
struct RangeAttribute { float min; float max; };
[__AttributeUsage(_AttributeTargets.Var)]
struct ColorAttribute {};

struct Params {
    [Range(0, 4)] float exposure;
    [Color] float3 tint;
    float4x4 transform;
};

[[vk::binding(2, 0)]] ConstantBuffer<Params> params;
[[vk::binding(1, 0)]] Sampler2D image;

struct VertexOutput {
    float4 position : SV_Position;
    [[vk::location(0)]] float2 uv : TEXCOORD0;
};

[shader("vertex")]
VertexOutput surfaceVertex([[vk::location(0)]] float3 position : POSITION) {
    VertexOutput output;
    output.position = mul(params.transform, float4(position, 1.0));
    output.uv = position.xy;
    return output;
}

[shader("fragment")]
float4 surfaceFragment(VertexOutput input) : SV_Target {
#if GARNET_FLIP
    float2 uv = float2(input.uv.x, 1.0 - input.uv.y);
#else
    float2 uv = input.uv;
#endif
    return float4(tone(params.tint * image.Sample(uv).rgb, params.exposure), 1.0);
}
