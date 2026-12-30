#version 460 core

#include <sodium:globals.glsl>
#include <sodium:fog.glsl>
#include <sodium:chunk_material.glsl>
#include <minecraft:oit.glsl>
#include <minecraft:frag_utils.glsl>
#include <minecraft:config.glsl>

layout(location = 0) in vec4 v_Color; // The interpolated vertex color
layout(location = 1) in vec2 v_TexCoord; // The interpolated block texture coordinates
layout(location = 2) in vec2 v_FragDistance; // The fragment's distance from the camera (cylindrical and spherical)
layout(location = 3) in float v_fadeFactor;
layout(location = 4) in vec4 v_Light;
layout(location = 5) in float v_slopeUV;
layout(location = 6) in vec3 v_fragPos;
#if Chunk_Loading == 2
layout(location = 7) in vec3 v_facePos;
layout(location = 8) in vec3 v_relPos;
#endif

uniform sampler2D u_BlockTex; // The block texture

#ifndef OIT_ALPHA_ONLY
layout(location = 0) out vec4 fragColor; // The output fragment for the color framebuffer
#endif

vec4 calculateFinalColor(vec4 color) {
    #ifdef OIT_ACCUMULATE
        color = sampleColorForAccumulation(color);
        vec4 fogColor = vec4(u_FogColor.rgb * color.a, u_FogColor.a);
    #else
        vec4 fogColor = u_FogColor;
    #endif

    #ifdef OIT_ALPHA_ONLY
    float factor = 1.0;
    #else
    float factor = v_fadeFactor;
    #endif

    color = _linearFog(color, v_FragDistance, fogColor, u_EnvironmentFog, u_RenderFog, factor);
    color.rgb = cone_filter(Colorblindness, color.rgb);
    return color;
}
vec4 unpremultiply(vec4 c) {
    return vec4(c.a > 0.0 ? c.rgb / c.a : vec3(0.0), c.a);
}

vec4 premultiply(vec4 c) {
    return vec4(c.rgb * c.a, c.a);
}

vec4 sampleNearest(sampler2D source, vec2 uv, vec2 pixelSize, vec2 du, vec2 dv, vec2 texelScreenSize) {
    // Convert our UV back up to texel coordinates and find out how far over we are from the center of each pixel
    vec2 uvTexelCoords = uv / pixelSize;
    vec2 texelCenter = round(uvTexelCoords) - 0.5f;
    vec2 texelOffset = uvTexelCoords - texelCenter;

    // Move our offset closer to the texel center based on texel size on screen
    texelOffset = (texelOffset - 0.5f) * pixelSize / texelScreenSize + 0.5f;
    texelOffset = clamp(texelOffset, 0.0f, 1.0f);

    uv = (texelCenter + texelOffset) * pixelSize;
    return unpremultiply(premultiply(textureGrad(source, uv, du, dv)));
}

vec4 sampleNearest(sampler2D source, vec2 uv, vec2 pixelSize) {
    vec2 du = dFdx(uv);
    vec2 dv = dFdy(uv);
    vec2 texelScreenSize = sqrt(du * du + dv * dv);
    return sampleNearest(source, uv, pixelSize, du, dv, texelScreenSize);
}

// Rotated Grid Super-Sampling
vec4 sampleRGSS(sampler2D source, vec2 uv, vec2 pixelSize) {
    vec2 du = dFdx(uv);
    vec2 dv = dFdy(uv);

    vec2 texelScreenSize = sqrt(du * du + dv * dv);
    float maxTexelSize = max(texelScreenSize.x, texelScreenSize.y);

    float minPixelSize = min(pixelSize.x, pixelSize.y);

    float transitionStart = minPixelSize * 1.0;
    float transitionEnd = minPixelSize * 2.0;
    float blendFactor = smoothstep(transitionStart, transitionEnd, maxTexelSize);

    float duLength = length(du);
    float dvLength = length(dv);
    float minDerivative = min(duLength, dvLength);
    float maxDerivative = max(duLength, dvLength);

    float effectiveDerivative = sqrt(minDerivative * maxDerivative);

    float mipLevelExact = max(0.0, log2(effectiveDerivative / minPixelSize));

    const vec2 offsets[4] = vec2[](
    vec2(0.125, 0.375),
    vec2(-0.125, -0.375),
    vec2(0.375, -0.125),
    vec2(-0.375, 0.125)
    );

    float mipLow = floor(mipLevelExact);
    vec4 low = vec4(0.0);
    vec4 high = vec4(0.0);
    for (int i = 0; i < 4; ++i) {
        vec2 sampleUV = uv + offsets[i] * pixelSize;
        low += premultiply(textureLod(source, sampleUV, mipLow));
        high += premultiply(textureLod(source, sampleUV, mipLow + 1.0));
    }
    vec4 rgssColor = mix(unpremultiply(low * 0.25), unpremultiply(high * 0.25), fract(mipLevelExact));

    vec4 nearestColor = sampleNearest(source, uv, pixelSize, du, dv, texelScreenSize);

    return mix(nearestColor, rgssColor, blendFactor);
}

void main() {
    // Snow and moss: only shift the texture on upward faces
    vec3 dpx = dFdx(v_fragPos), dpy = dFdy(v_fragPos);
    vec3 faceN = cross(dpx, dpy);
    if (dot(faceN, v_fragPos) > 0.0) faceN = -faceN;
    bool facesUp = length(faceN) <= 0.02 * length(dpx) * length(dpy) || faceN.y > 0.35 * length(faceN);
    vec2 uv = v_TexCoord;
    if (v_slopeUV != 0.0 && facesUp) uv.y -= v_slopeUV;

#if Chunk_Loading == 2
    bool fadeDiscard = false;
    {
        vec3 fn = abs(cross(dFdx(v_facePos), dFdy(v_facePos)));
        if (max(fn.x, max(fn.y, fn.z)) > 0.0) {
            int ax = (fn.x >= fn.y && fn.x >= fn.z) ? 0 : ((fn.y >= fn.z) ? 1 : 2);
            int a1 = (ax == 0) ? 1 : 0;
            int a2 = (ax == 2) ? 1 : 2;
            vec2 delta = vec2(fract(v_facePos[a1]), fract(v_facePos[a2])) - 0.5;
            float fadeAmount = pow(max(0.0, length(v_relPos.xz) - (u_RenderFog.y - 16.0)), 2.0);
            float shrink = clamp(fadeAmount * 0.075 / 16.0, 0.0, 1.0);
            float s = 1.0 - shrink;

            if (shrink > 0.0) {
                float edge = max(abs(delta.x), abs(delta.y));
                fadeDiscard = s < 0.03 || edge > 0.5 * s;

                mat2 M  = mat2(vec2(dFdx(v_facePos[a1]), dFdx(v_facePos[a2])),
                               vec2(dFdy(v_facePos[a1]), dFdy(v_facePos[a2])));
                mat2 dT = mat2(dFdx(v_TexCoord), dFdy(v_TexCoord));
                float det = M[0][0] * M[1][1] - M[0][1] * M[1][0];
                if (abs(det) > 1e-12 && s >= 0.03) {
                    vec2 target = clamp(delta / s, -0.5, 0.5);
                    uv += dT * inverse(M) * (target - delta);
                }
            }
        }
    }
#endif

    vec4 color = u_UseRGSS ? sampleRGSS(u_BlockTex, uv, u_TexelSize) : sampleNearest(u_BlockTex, uv, u_TexelSize);
    color *= v_Color;
    if (color.a == 0.0) discard;

    vec2 ctrlTexelCenter = (floor(uv / u_TexelSize) + 0.5) * u_TexelSize;
    ivec4 ctrlF = ivec4(textureLod(u_BlockTex, ctrlTexelCenter, 0.0) * 255.0 + 0.5);

    vec3 unlit = all(greaterThan(v_Light.rgb, vec3(0.0))) ? color.rgb / v_Light.rgb : color.rgb;

    switch (ctrlF.a) {
    case 251: case 249: if (Emissives) color = vec4(unlit, 1.0); break;
    case 250: if (Emissives) color = vec4(unlit * v_Color.rgb, 1.0); break;
    case 25: case 3: case 2: case 1: discard;
    }

    // 180/181 force a texel opaque, except vanilla's gray water_overlay
    bool isWaterOverlay = ctrlF.a == 180 && ctrlF.rgb == ivec3(165);
    if ((ctrlF.a == 180 || ctrlF.a == 181) && !isWaterOverlay) color.a = 1.0;

#ifdef ALPHA_CUTOUT
    if (color.a < ALPHA_CUTOUT) discard;
#endif
#if Chunk_Loading == 2
    if (fadeDiscard) discard;
#endif

#ifdef OIT_ALPHA_ONLY
    executeAlphaOnlyPhase(gl_FragCoord.z, color.a);
#else
    fragColor = calculateFinalColor(color);
#endif
}
