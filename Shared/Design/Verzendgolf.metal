#include <metal_stdlib>
using namespace metal;

// De drukgolf na versturen (`Verzendvlucht`): SwiftUI distortionEffect; progress = Verzendpad(t).golf.
// center en radius in punten van de uitsnede; de verplaatsing is hooguit 14 punten.
[[ stitchable ]] float2 verzendgolf(float2 position, float2 center, float radius, float progress) {
    float2 d = position - center;
    float r = length(d);
    if (r >= radius || r < 0.0001f || progress <= 0.f || progress >= 1.f) return position;
    float q = r / radius;
    float front = 1.f - pow(1.f-progress, 1.65f);
    float z = (q - front) / 0.13f;
    float crest = exp(-0.5f*z*z);
    float trough = exp(-0.5f*(z+1.85f)*(z+1.85f));
    float onset = smoothstep(0.f, 0.085f, progress);
    float fade = 1.f - smoothstep(0.44f, 1.f, progress);
    float aperture = smoothstep(0.f, 0.14f, q) * (1.f - smoothstep(0.77f, 1.f, q));
    float offset = min(14.f, radius*0.082353f) * (crest - 0.58f*trough) * onset * fade * aperture;
    return position - (d/r)*offset;
}
