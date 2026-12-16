#include <metal_stdlib>
using namespace metal;

static float s5(float q) { q = clamp(q, 0.f, 1.f); return q*q*q*(q*(q*6.f - 15.f) + 10.f); }

// De rimpel waar een contactkaartje door het water gaat (`Waterlanding`): een brede, lage ellips, schuin van boven
// gezien. center in punten van de uitsnede, radii de stralen van de ellips (300 × 60 bij een venster van 1320 × 828),
// push de grootste verplaatsing (12 × 5), progress 0…1 over 0,8 s vanaf het eerste contact.
[[ stitchable ]] float2 watergolf(float2 position, float2 center, float2 radii, float2 push, float progress) {
    if (progress <= 0.f || progress >= 1.f) return position;
    float2 d = (position - center) / radii;
    float q = length(d);
    if (q >= 1.f || q < 0.0001f) return position;
    float front = 1.f - pow(1.f - progress, 1.65f);
    float z = (q - front) / 0.12f;
    float wave = exp(-0.5f*z*z) - 0.5f*exp(-0.5f*(z + 1.9f)*(z + 1.9f));
    float onset = s5(progress / 0.08f);
    float fade = 1.f - s5((progress - 0.35f) / 0.65f);
    float edge = 1.f - s5((q - 0.8f) / 0.2f);
    float2 offset = (d / q) * push * wave * onset * fade * edge;
    return position - offset;
}
