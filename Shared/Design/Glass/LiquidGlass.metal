// Vloeibaar glas: de fragment-shader van Liquid Glass UI (MIT, © 2026 Bilal Abdullah Gürşen,
// github.com/bilalgursen/liquid-glass, engine.ts FRAGMENT), omgezet naar Metal voor SwiftUI's layerEffect.
// Wat overblijft is het pad van één glas op een vlak: breking, top-reflectie, mat, binnenschaduw, randlicht,
// fresnel, caustic, slagschaduw, gloed en het licht van een druk. Weggelaten: samensmelten met ander glas,
// de spiegeling van de omgeving, blobs, bezel- en radiale breking en de aparte mat-pass.
// Alle lengtes in ontwerpeenheden (DESIGN_HEIGHT 120 = de hoogte van het glas), zoals in het origineel.

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

namespace {

struct Glass {
    SwiftUI::Layer layer;
    float unit;       // punten per ontwerpeenheid
    float dpr;        // schermpixels per punt
    float devicePx;   // één schermpixel in ontwerpeenheden
    float2 center;    // midden van het glas, ontwerpeenheden vanaf de oorsprong van de laag
    float2 half_;     // halve maten van het lijf
    float radius;
    float bodyX;
    float3 drop;      // druppel: x, straal, zachtheid (0 = geen)
    float3 surface;
};

float3 backdropAt(thread const Glass &g, float2 d, float lod) {
    float2 p = d * g.unit;
    // Een mip-niveau L is ruwweg 2^L schermpixels breed: zoveel vervaging met negen monsters.
    float4 c;
    if (lod < 0.3) {
        c = float4(g.layer.sample(p));
    } else {
        float r = 0.6 * exp2(lod) / g.dpr;
        c = float4(g.layer.sample(p)) * 0.2;
        for (int i = 0; i < 8; i++) {
            float a = float(i) * 0.785398 + 0.3927;
            c += float4(g.layer.sample(p + r * float2(cos(a), sin(a)))) * 0.1;
        }
    }
    return c.rgb + (1.0 - c.a) * g.surface;
}

float3 bent(thread const Glass &g, float2 p, float2 bend, float split, float lod) {
    return float3(backdropAt(g, p + bend * (1.0 + split), lod).r,
                  backdropAt(g, p + bend, lod).g,
                  backdropAt(g, p + bend * (1.0 - split), lod).b);
}

float roundRect(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float shape(thread const Glass &g, float2 p) {
    float body = roundRect(p - float2(g.bodyX, 0.0), g.half_, g.radius);
    if (g.drop.y > 0.0) {
        float d = length(p - float2(g.drop.x, 0.0)) - g.drop.y;
        float k = max(g.drop.z, 1e-3);
        float h = clamp(0.5 + 0.5 * (d - body) / k, 0.0, 1.0);
        body = mix(d, body, h) - k * h * (1.0 - h);
    }
    return body;
}

float dimf(float k) { return pow(clamp(k, 0.0, 1.0), 1.0 / 2.2); }
float3 dim3(float3 k) { return pow(clamp(k, 0.0, 1.0), float3(1.0 / 2.2)); }

float heightAt(thread const Glass &g, float2 p, float bevel) {
    float t = pow(clamp(-shape(g, p) / bevel, 0.0, 1.0), 1.0 / 1.4);
    return sqrt(1.0 - (1.0 - t) * (1.0 - t));
}

}

// frame:   midden x, y (punten in de laag), halve breedte, halve hoogte (punten)
// geo:     punten per ontwerpeenheid, schermpixels per punt, hoekstraal (ontwerp), bevel (ontwerp)
// drop:    druppel x, straal, zachtheid, verschuiving van het lijf (ontwerp)
// optics:  breking, vergroting, kleurscheiding, mat (0 = helder, 1 = vlak in `tint`)
// blur:    vervaging midden, rand (mip-niveaus), verschuiving, helder glas (1) of getint (0)
// lightK:  randlicht, caustic, binnenschaduw, top-reflectie
// shadowK: schaduw, zachtheid, verschuiving, top-basis
// surface: kleur van het vlak + edgeClear;  tint: kleur van het glas + buigband (0 = bevel × 0.35)
// glow:    gloed x, y, reikwijdte, sterkte (ontwerp)
// shine:   licht van een druk x, y, straal, wit (ontwerp)
// aim:     cos, sin van de lichtrichting, hoeveel de rand ernaar leunt, bounce-tint (1 helder, 0 getint)
// tune:    buigcurve, buigdiepte (× 0.35), fresnel, randbreedte
// canvas:  breedte en hoogte van de laag (punten); de schaduw vervaagt over 14 schermpixels voor de rand
[[ stitchable ]] half4 liquidGlass(float2 position, SwiftUI::Layer layer,
                                   float4 frame, float4 geo, float4 drop, float4 optics, float4 blur,
                                   float4 lightK, float4 shadowK, float4 surface, float4 tint,
                                   float4 glow, float4 shine, float4 aim, float4 tune, float4 canvas) {
    Glass g;
    g.layer = layer;
    g.unit = geo.x;
    g.dpr = geo.y;
    g.devicePx = 1.0 / (geo.x * geo.y);
    g.center = frame.xy / geo.x;
    g.half_ = max(frame.zw / geo.x, float2(0.5));
    g.radius = max(0.0, min(geo.z, min(g.half_.x, g.half_.y) - 0.5 / geo.x));
    g.bodyX = drop.w;
    g.drop = drop.xyz;
    g.surface = surface.rgb;

    float bevel = max(geo.w, 2.0);
    float refract = optics.x;
    float uMag = optics.y;
    float uDisp = optics.z;
    float frostCover = optics.w;
    float uBlurCenter = blur.x;
    float uBlurEdge = blur.y;
    float blurShift = blur.z;
    float textured = blur.w;
    float uRim = lightK.x;
    float uCaustic = lightK.y;
    float uInner = lightK.z;
    float uTopRefl = lightK.w;
    float shadowAmount = shadowK.x;
    float shadowSoft = shadowK.y;
    float shadowOffset = shadowK.z;
    float uTopBase = shadowK.w;
    float uEdgeClear = surface.w;
    float3 uColor = tint.rgb;
    float bendCurve = tune.x;
    float edgeBand = tune.y;
    float uFresnel = tune.z;
    float uRimWidth = tune.w;
    float2 lightDir = aim.xy;
    float uLightMix = aim.z;
    float bounceTint = aim.w;

    float2 local = position / g.unit - g.center;
    float dist = shape(g, local);
    float ny = local.y / g.half_.y;
    float nx = (local.x - g.bodyX) / g.half_.x;
    float ly = local.y;

    // Slagschaduw: dichtbij en ver, vlak bij het glas gehouden.
    float vFade = smoothstep(-0.1, 0.9, ny) * 0.92 + 0.08;
    float outside = smoothstep(-4.0, 14.0, dist);
    float nearS = 1.0 - smoothstep(-6.0, shadowSoft, shape(g, local - float2(0.0, shadowOffset)));
    float farS = 1.0 - smoothstep(-10.0, shadowSoft * 1.5, shape(g, local - float2(0.0, shadowOffset * 1.6)));
    float2 px = position * g.dpr;
    float2 size = canvas.xy * g.dpr;
    float border = min(min(px.x, px.y), min(size.x - px.x, size.y - px.y));
    float sh = clamp((nearS + farS) * shadowAmount * vFade * outside, 0.0, 0.85) * smoothstep(0.0, 14.0, border);
    float4 outsideCol = float4(0.0, 0.0, 0.0, 1.0 - dimf(1.0 - sh));

    float glowAt = 0.0;
    if (glow.w > 0.0) {
        float2 gd = (local - glow.xy) / max(glow.z, 1.0);
        glowAt = glow.w * exp(-dot(gd, gd));
    }

    float aa = max(g.devicePx * 0.75, 1e-4);
    float mask = 1.0 - smoothstep(-aa, aa, dist);
    if (mask <= 0.0) return half4(outsideCol);

    // Normaal uit het hoogteveld van de bevel.
    float e = 1.25;
    float h = heightAt(g, local, bevel);
    float2 grad = float2(heightAt(g, local + float2(e, 0.0), bevel) - h, heightAt(g, local + float2(0.0, e), bevel) - h) / e;
    float3 normal = normalize(float3(-grad * 42.0, 1.0));
    float depth = clamp(1.0 - h, 0.0, 1.0);
    float edge = 1.0 - smoothstep(0.0, bevel * edgeBand, -dist);
    float2 dir = normalize(float2(shape(g, local + float2(e, 0.0)) - dist, shape(g, local + float2(0.0, e)) - dist) + 1e-6);

    float3 glass;
    if (textured > 0.5) {
        // Breking: het midden vergroot, aan de rand naar binnen gebogen, kleuren licht gescheiden.
        float bendEdge = edge;
        float2 bendDir = dir;
        if (tint.w > 0.0) {
            // Een lens met kleine hoeken buigt dieper dan zijn hoekstraal: dan volgt de buiging een vorm met
            // hoeken die minstens zo rond zijn.
            Glass f = g;
            f.radius = min(max(g.radius, tint.w), min(g.half_.x, g.half_.y) - 0.5 / g.unit);
            f.drop = float3(0.0);
            float fd = shape(f, local);
            bendDir = normalize(float2(shape(f, local + float2(e, 0.0)) - fd, shape(f, local + float2(0.0, e)) - fd) + 1e-6);
            bendEdge = 1.0 - smoothstep(0.0, tint.w, -fd);
        }
        float2 magnified = local / (uMag * h + 1.0);
        float2 bend = -bendDir * refract * pow(bendEdge, bendCurve);
        float split = uDisp * 0.35;
        float lod = max(mix(uBlurCenter, uBlurEdge, pow(bendEdge, 1.3)) + blurShift, 0.0);
        glass = bent(g, g.center + magnified, bend, split, lod);
    } else {
        // Getint glas: zijn eigen kleur in het midden, dunner naar de rand.
        glass = mix(g.surface, uColor, 1.0 - edge * uEdgeClear);
    }

    // Top-reflectie.
    float top = (1.0 - smoothstep(-0.05, 0.75, ny)) * (1.0 - nx * 0.12) * uTopRefl * 0.6 + uTopBase;
    glass *= dim3(1.0 - float3(1.0, 1.0, 0.72) * top);

    // Mat in rust: een stille lens is de vlakke kleur.
    glass = mix(glass, uColor, frostCover * step(0.5, textured));

    // Binnenschaduw: net binnen de rand, een brede band links, een diepe ring.
    float up = clamp(-dir.y, 0.0, 1.0);
    float right = clamp(dir.x, 0.0, 1.0);
    float left = clamp(-dir.x, 0.0, 1.0);
    float down = clamp(dir.y, 0.0, 1.0);
    float inner = uInner;
    float innerBand = smoothstep(bevel * -0.19, bevel * -0.024, dist);
    glass *= dimf(1.0 - innerBand * (up + left * 0.6 + right * 0.3 + down * 0.15) * inner * 2.2);
    float deepBand = smoothstep(bevel * -0.73, bevel * -0.13, dist);
    glass *= dimf(1.0 - deepBand * left * inner * 2.0);
    float hx = (dist + bevel * 0.45) / (bevel * 0.26);
    float ring = exp(-hx * hx);
    glass *= dimf(1.0 - ring * (right * 0.9 + up * 0.5 + left * 0.4 + down * 0.3) * inner * 1.5);

    // Randlicht en fresnel; leunt wat naar de cursor als die er is.
    float fresnel = pow(clamp(1.0 - normal.z, 0.0, 1.0), 6.0);
    float rimW = max(g.devicePx * 1.1, 1.0) * uRimWidth;
    float rimLine = 1.0 - smoothstep(0.0, rimW * 1.6, abs(dist + rimW * 1.8));
    float fall = exp(-(ly / 30.0) * (ly / 30.0));
    float studio = right * right * fall * 0.9 + down * down * 0.2 + left * left * 0.55;
    float lightCos = dot(dir, lightDir);
    float facing = clamp(lightCos, 0.0, 1.0);
    float away = clamp(-lightCos, 0.0, 1.0);
    float aimed = facing * facing * 0.9 + away * away * 0.55;
    float lean = uLightMix * 0.4;
    float rimDir = mix(studio, aimed, lean);
    float front = mix(right, facing, lean);
    float back = mix(left, away, lean);
    // Op een vlak zonder buren ziet de rand alleen het vlak: de kant die terugkaatst krijgt die kleur.
    float seenMax = max(max(g.surface.r, g.surface.g), g.surface.b);
    float3 bounce = mix(float3(1.0), g.surface / max(seenMax, 1e-3), smoothstep(0.08, 0.5, seenMax) * bounceTint);
    float3 rimCol = mix(float3(1.0), bounce, down * 0.6);
    rimCol = mix(rimCol, bounce * 0.6, back * 0.85);
    glass += rimCol * (rimLine * rimDir * uRim + fresnel * front * uFresnel * step(0.001, uRim));

    // Gloed: licht dat bij een druk binnenkomt; maakt helderder zonder de kleur te veranderen.
    float glassL = max(dot(glass, float3(0.2126, 0.7152, 0.0722)), 1e-4);
    glass *= pow(glassL, 1.0 / (1.0 + glowAt)) / glassL;

    // Licht van een druk: wit over het glas, het sterkst waar de druk landde.
    float white = shine.w > 0.0 ? shine.w * max(1.0 - length(local - shine.xy) / max(shine.z, 1e-3), 0.0) : 0.0;
    if (white > 0.0) glass = mix(glass, float3(1.0), min(white, 1.0));

    // Caustic: warm licht binnen de onderrand.
    glass += float3(1.0, 0.92, 0.86) * smoothstep(0.72, 0.98, depth) * down * uCaustic;

    float4 col = mix(outsideCol, float4(clamp(glass, 0.0, 1.0), 1.0), mask);
    return half4(col);
}
