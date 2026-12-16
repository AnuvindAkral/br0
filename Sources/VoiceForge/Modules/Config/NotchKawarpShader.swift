// Native Metal adaptation of Kawarp's blur and domain-warp shaders.
// Copyright (c) 2026 Better Lyrics. MIT License.
// Upstream: better-lyrics/kawarp, f4a4b29464d2d045d73748fe3c94aa7e311bc09d.
// Full license: ThirdParty/Kawarp/LICENSE and the app's third-party notices.
enum NotchKawarpShader {
    static let source = #"""
    #include <metal_stdlib>
    using namespace metal;

    struct Raster { float4 position [[position]]; float2 uv; };
    vertex Raster kawarpVertex(uint index [[vertex_id]]) {
        const float2 p[3] = { float2(-1,-1), float2(3,-1), float2(-1,3) };
        Raster out;
        out.position = float4(p[index], 0, 1);
        out.uv = float2((p[index].x + 1) * 0.5, 1 - (p[index].y + 1) * 0.5);
        return out;
    }

    fragment float4 kawarpBlur(Raster in [[stage_in]], texture2d<float> image [[texture(0)]],
                               constant float& offset [[buffer(0)]]) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 step = offset / float2(image.get_width(), image.get_height());
        return (image.sample(s, in.uv + float2(-step.x,-step.y))
              + image.sample(s, in.uv + float2( step.x,-step.y))
              + image.sample(s, in.uv + float2(-step.x, step.y))
              + image.sample(s, in.uv + float2( step.x, step.y))) * 0.25;
    }

    float3 mod289(float3 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
    float2 mod289(float2 x) { return x - floor(x * (1.0 / 289.0)) * 289.0; }
    float3 permute(float3 x) { return mod289(((x*34.0)+1.0)*x); }
    float snoise(float2 v) {
        const float4 C = float4(0.211324865405187, 0.366025403784439,
                                -0.577350269189626, 0.024390243902439);
        float2 i = floor(v + dot(v, C.yy));
        float2 x0 = v - i + dot(i, C.xx);
        float2 i1 = x0.x > x0.y ? float2(1,0) : float2(0,1);
        float4 x12 = x0.xyxy + C.xxzz;
        x12.xy -= i1;
        i = mod289(i);
        float3 p = permute(permute(i.y + float3(0,i1.y,1)) + i.x + float3(0,i1.x,1));
        float3 m = max(0.5 - float3(dot(x0,x0), dot(x12.xy,x12.xy), dot(x12.zw,x12.zw)), 0.0);
        m = m*m; m = m*m;
        float3 x = 2.0 * fract(p * C.www) - 1.0;
        float3 h = abs(x) - 0.5;
        float3 ox = floor(x + 0.5);
        float3 a0 = x - ox;
        m *= 1.79284291400159 - 0.85373472095314 * (a0*a0 + h*h);
        float3 g;
        g.x = a0.x * x0.x + h.x * x0.y;
        g.yz = a0.yz * x12.xz + h.yz * x12.yw;
        return 130.0 * dot(m,g);
    }

    // Reflect at texture edges rather than flattening a large warp onto one edge pixel.
    // The color source remains the current artwork; no brand-color noise is injected.
    float2 reflectedUV(float2 value) {
        return 1.0 - abs(fract(value * 0.5) * 2.0 - 1.0);
    }

    fragment float4 kawarpFluid(Raster in [[stage_in]], texture2d<float> image [[texture(0)]],
                                constant float& elapsed [[buffer(0)]]) {
        constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = in.uv;
        // br0's compact music bay needs a much faster, visibly animated flow than a full-screen lyrics view.
        float t = elapsed * 0.82;
        float centerWeight = 0.28 + 0.72 * (1 - smoothstep(0.0,0.7,length(uv - 0.5)));
        float n1 = snoise(uv * 0.75 + float2(t,t*0.7));
        float n2 = snoise(uv * 0.75 + float2(-t*0.8,t*0.5) + float2(50,50));
        float n3 = snoise(uv * 1.7 + float2(t*1.2,-t) + float2(100,0));
        float n4 = snoise(uv * 1.7 + float2(-t,t*1.1) + float2(0,100));
        float2 warp = float2(n1*0.65+n3*0.35,n2*0.65+n4*0.35) * centerWeight * 0.72;
        float3 color = image.sample(s, reflectedUV(uv + warp)).rgb;
        // A smaller counter-flow uses the same palette texture. It creates broad liquid
        // folds instead of moving one uniformly blurred field under a stationary mask.
        float2 counterUV = float2(1.0-uv.x,uv.y) + float2(-warp.y,warp.x) * 0.7;
        float3 counter = image.sample(s, reflectedUV(counterUV)).rgb;
        float fold = smoothstep(-0.55,0.6,n3*0.6-n4*0.4);
        color = mix(color,counter,fold*0.22);
        // Broad, continuous lighting follows the fluid coordinates, never an audio beat.
        color *= mix(0.70,1.25,smoothstep(-0.7,0.7,n1*0.65+n3*0.35));
        color *= 1 - dot(uv-0.5,uv-0.5) * 0.22;
        float luma = dot(color,float3(0.299,0.587,0.114));
        color = max(float3(0),mix(float3(luma),color,1.17));
        // Scale all channels together at highlights: independent channel clamps erased
        // saturated cover detail. The 0.94 ceiling also protects small white metadata
        // above the caller's unchanged 58% black scrim. Grayscale stays grayscale.
        float highlight = max(color.r,max(color.g,color.b));
        color *= min(1.0,0.94 / max(0.0001,highlight));
        return float4(color,1);
    }
    """#
}
