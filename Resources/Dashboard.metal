#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Inverse mapping: trace the pixel back along the funnel to the original
// layer. Both orientations use distance from the mouth as the first axis.
[[ stitchable ]] half4 dashboardLamp(float2 position, SwiftUI::Layer layer,
                                    float4 bounds, float open, float anchor, float horizontal) {
    if (open >= 1.0f) return layer.sample(position);
    if (open <= 0.0f) return half4(0);
    const bool side = horizontal > 0.5f;
    float2 size = bounds.zw;
    float2 p = position - bounds.xy;
    float length = side ? size.x : size.y;
    float span = side ? size.y : size.x;
    float distance = (side ? size.x - p.x : p.y) / length;
    float reach = mix(0.025f, 1.0f, smoothstep(0.0f, 0.86f, open));
    if (distance < 0 || distance > reach) return half4(0);
    float u = distance / reach;
    // The broad end leads. The neck stays near icon size until the widening
    // wave reaches it. The cubic profile has zero slope at both joins.
    float wave = smoothstep(0.0f, 1.0f, (open - 0.52f * (1.0f - u)) / 0.48f);
    float width = mix(min(1.0f, 22.0f / span), 1.0f, wave);
    float cross = anchor + ((side ? p.y : p.x) - anchor) / width;
    if (cross < 0 || cross > span) return half4(0);
    // Feed successive portions of the card through the mouth.
    float source = length * mix(u, 1.0f, (1.0f - reach) * 0.8f);
    float2 sample = side ? float2(size.x - source, cross) : float2(cross, source);
    return layer.sample(bounds.xy + sample);
}
