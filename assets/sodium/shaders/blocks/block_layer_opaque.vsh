#version 330
#extension GL_ARB_separate_shader_objects : require

// Faithless terrain.vsh, ported to Sodium 0.9.4 (Minecraft 26.3)

#include <sodium:globals.glsl>
#include <sodium:fog.glsl>
#include <sodium:chunk_vertex.glsl>
#include <minecraft:vertex_utils.glsl>
#include <minecraft:config.glsl>

// Water/lava waves span many blocks, so the per-region clock below can crack them at region borders.
#define Sodium_Liquid_Waves false

layout(location = 0) out vec4 v_Color;
layout(location = 1) out vec2 v_TexCoord;
layout(location = 2) out vec2 v_FragDistance;
layout(location = 3) out float v_fadeFactor;
layout(location = 4) out vec4 v_Light;
layout(location = 5) out float v_slopeUV;
layout(location = 6) out vec3 v_fragPos;
#if Chunk_Loading == 2
layout(location = 7) out vec3 v_facePos;
layout(location = 8) out vec3 v_relPos;
#endif

uniform isamplerBuffer u_SectionTimeInfo;
uniform sampler2D u_BlockTex;

#ifdef VULKAN
layout(push_constant) uniform PC {
    vec3 u_RegionOffset;
    int u_CurrentTime;
    uint u_RegionID;
};
#else
uniform vec3 u_RegionOffset;
uniform int u_CurrentTime;
uniform uint u_RegionID;
#endif

#ifndef OIT_ALPHA_ONLY
uniform sampler2D u_LightTex;
#endif

// Stand-in for vanilla GameTime, set in main()
float GameTime;

uvec3 _get_relative_chunk_coord(uint pos) {
    return uvec3(pos) >> uvec3(5u, 0u, 2u) & uvec3(7u, 3u, 7u);
}

vec3 _get_draw_translation(uint pos) {
    return _get_relative_chunk_coord(pos) * vec3(16.0);
}

vec3 rendWave(vec3 chunkPos, float value) {
    float seed = (chunkPos.x * 256 + chunkPos.y * 16 + chunkPos.z) / (17 - chunkPos.z) * 5;
    float wave = (seed * 0.1 + GameTime * 4000.0) * 0.333;
    float offset = sin(wave) + sin(wave * 2.1) + sin(wave * 5.15);
    return offset * vec3(0.01, 0.008, 0.01) * value;
}

vec3 rendWind(vec3 chunkPos, float value) {
    float seed = chunkPos.x + chunkPos.z;
    vec2 wind = sin(vec2(0.05, 0.30) * seed + GameTime * vec2(1234.0, 3210.0));
    return vec3(wind.x * 0.2, 0, wind.y * 0.05) * value;
}

float liquidWave(vec3 chunkPos) {
    float seed = (chunkPos.x * 256 + chunkPos.y * 16 + chunkPos.z) / (17 - chunkPos.z) * 5;
    float wave = 0.0;
    for (int i = 1; i <= 5; i++) wave += sin(seed * i + GameTime * (6000.0 / i));
    return wave;
}

vec3 rendLiquid(vec3 chunkPos, float yPos, float value, inout vec4 tint) {
    vec3 offset = liquidWave(chunkPos) * vec3(0.04, 0.06, 0.04) * fract(yPos);
    tint += offset.y * vec4(-0.7, 1.0, -0.4, 1.0);
    return offset * value;
}

vec3 rendWater(vec3 chunkPos, float yPos, float value, inout vec4 tint) {
    float offsetY = liquidWave(chunkPos) * 0.03 * fract(yPos + 0.5);
    tint += offsetY * 2 * vec4(-0.7, 1.0, -0.4, 1.0);
    tint.a = min(tint.a, _vert_color.a);
    return vec3(0, offsetY * value, 0);
}

vec3 rendSwing(vec3 blockPos, float value) {
    vec3 rand = floor(_vert_position);
    float theta = GameTime * 1600.0 + dot(rand, vec3(1.0));
    float sinX = sin(theta) * 0.1, sinZ = sin(theta * 1.618) * 0.1;
    float cosX = 1.0 - 0.5 * sinX * sinX, cosZ = 1.0 - 0.5 * sinZ * sinZ;
    blockPos.yz = vec2(cosX * blockPos.y - sinX * blockPos.z, sinX * blockPos.y + cosX * blockPos.z);
    blockPos.xy = vec2(cosZ * blockPos.x - sinZ * blockPos.y, sinZ * blockPos.x + cosZ * blockPos.y);
    return (-_vert_position + blockPos + rand + 0.5) * value;
}

float rendBounce() {
    float t = fract(GameTime * 6000.0) * 2.0 - 1.0;
    return (t * t) * -0.008;
}

vec3 rendPulse(vec3 blockPos) {
    float t = fract(GameTime * 3000.0) * 2.0 - 1.0;
    return blockPos * max(0.0, 1.0 - t * t) * 0.1;
}

vec3 rendOrbital(vec3 pos, vec3 blockPos) {
    pos -= blockPos;
    float theta = GameTime * 2500.0;
    float s = sin(theta), c = cos(theta);
    mat3 rot = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, -s), vec3(0.0, s, c)) *
               mat3(vec3(c, 0.0, s), vec3(0.0, 1.0, 0.0), vec3(-s, 0.0, c)) *
               mat3(vec3(c, -s, 0.0), vec3(s, c, 0.0), vec3(0.0, 0.0, 1.0));
    blockPos *= 1.0 + max(0.0, sin(GameTime * 20000.0) - 0.8) * 0.25;
    return pos + vec3(0.0, 0.07, 0.0) + blockPos * rot;
}

vec3 rendRotation(vec3 pos, vec3 blockPos) {
    pos -= blockPos;
    float theta = GameTime * 4000.0;
    float c = cos(theta), s = sin(theta);
    blockPos.xz = mat2(c, -s, s, c) * blockPos.xz;
    return pos + blockPos;
}

vec3 rendHeartbeat(vec3 blockPos) {
    vec3 t = fract(GameTime * vec3(200.0, 500.0, 1000.0)) - 0.5;
    vec3 p = max(vec3(0.0), 0.5 - t * t);
    return blockPos * (p.x + max(0.0, p.y + p.z - 0.8)) * 0.5;
}

vec3 slopes(vec3 pos, vec3 blockPos, int ctrl) {
    if (ctrl == 240 || ctrl == 239) {
        float slope_offset = clamp(1.0 - _vert_color.r, 0.0, -blockPos.y + 0.5);
        pos.y += slope_offset;
        if (ctrl == 240) {
            float elevation = 0.5 - slope_offset - blockPos.y;
            v_slopeUV = elevation * 16.0 * u_TexelSize.y;
        }
    } else {
        pos.y -= blockPos.y + 0.5;
    }
    return pos;
}

vec3 grass_physics(vec3 pos, mat4 mv) {
    if (pos.y < mv[3].y + 0.8) {
        vec2 dist = vec2(length(pos.xz - mv[3].xz), abs(pos.y - mv[3].y));
        float f = max(0.0, 1.0 - (dist.x - 0.3) * 1.444) * max(0.0, 1.0 - (dist.y - 0.5) * 0.666);
        pos.y = mix(pos.y, -1.5, f);
        pos += normalize(vec3(mv[2].x, 0.0, -mv[2].z)) * f;
    }
    return pos;
}

void main() {
    _vert_init();

    // 1,200,000 ms = one vanilla day, the period of GameTime
    GameTime = float(u_CurrentTime % 1200000) / 1200000.0;

    vec3 modelOffset = u_RegionOffset + _get_draw_translation(_draw_id) - u_CameraOffset;
    vec3 pos = _vert_position + modelOffset;

    vec2 uv = (_vert_tex_diffuse_coord_bias * u_TexCoordShrink) + _vert_tex_diffuse_coord;
    v_TexCoord = uv;
    v_slopeUV = 0.0;
    v_fragPos = pos;
    v_FragDistance = getFragDistance(pos);

    int chunkFade = texelFetch(u_SectionTimeInfo, int((u_RegionID * 256u) + _draw_id)).r;
    float fade = clamp(float(u_CurrentTime - chunkFade) * u_FadePeriodInv, 0.0, 1.0);
    v_fadeFactor = (chunkFade < 0) ? 1.0 : fade;

    vec4 tint = _vert_color;
#ifndef OIT_ALPHA_ONLY
    vec4 shade = texture(u_LightTex, _vert_tex_light_coord);
#else
    vec4 shade = vec4(1.0);
#endif

    vec3 blockPos = fract(_vert_position) - 0.5;
    vec3 absPos = vec3(abs(blockPos.x), blockPos.y + 0.5, abs(blockPos.z)) * 16;
    vec3 chunkPos = mod(round(_vert_position), 16) + 1;

    switch (Chunk_Loading) {
    case 1: pos.y += chunk_translate(modelOffset, u_RenderFog.y); break;
    }
#if Chunk_Loading == 2
    v_facePos = _vert_position;
    v_relPos = pos;
#endif

    // Sodium's UVs are already pulled inward from the sprite edge, so this is the control texel.
    ivec2 atlasSize = textureSize(u_BlockTex, 0);
    ivec4 ctrlV = ivec4(texelFetch(u_BlockTex, clamp(ivec2(floor(uv * vec2(atlasSize))), ivec2(0), atlasSize - 1), 0) * 255.0 + 0.5);

    bool beaconShape = absPos.xz == vec2(4) && (absPos.y == 4 || absPos.y == 12)
                    || absPos.xz == vec2(3.5) && (absPos.y == 4.5 || absPos.y == 11.5);
    if (Block_Animations && ctrlV.a != 251 && beaconShape) {
        ivec2 t0 = ivec2(round(uv * vec2(atlasSize)));
        for (int i = 0; i < 4; i++) {
            ivec2 tc = clamp(t0 - ivec2(i & 1, i >> 1), ivec2(0), atlasSize - 1);
            if (int(texelFetch(u_BlockTex, tc, 0).a * 255.0 + 0.5) == 251) ctrlV.a = 251;
        }
    }

    switch (ctrlV.a) {
    case 255: case 0: break;
    case 254:
    case 3:
        if (Waving_Features) pos += rendWave(chunkPos, absPos == vec3(8, 0, 8) ? Waving_Foliage : Waving_Foliage * 0.25);
        break;
    case 253: // Jukebox
        if (Block_Animations) {
            if (absPos.y == 0 || absPos.y == 0.5) pos = rendRotation(pos, blockPos);
            else if (absPos.y == 1 || absPos.y == 1.5 || absPos.y == 2.5 || absPos.y == 3) pos.y += rendBounce() - 0.01;
            else pos += rendPulse(blockPos);
        }
        break;
    case 251: // Lava, beacon, creaking heart
        if (Emissives) { tint = vec4(1); shade = vec4(1); }
        if (Waving_Features && absPos.x >= 7 && absPos.z >= 7) {
            if (Sodium_Liquid_Waves) pos += rendLiquid(chunkPos, blockPos.y, Waving_Lava, tint);
        } else if (Block_Animations && beaconShape) {
            pos = rendOrbital(pos, blockPos);
        } else if (Block_Animations) {
            pos += rendHeartbeat(blockPos);
        }
        break;
    case 250: if (Emissives) { tint = vec4(1); shade = vec4(1); } break;
    case 240: case 239: case 238: if (Dynamic_Slopes) pos = slopes(pos, blockPos, ctrlV.a); break;
    case 200: if (Waving_Features && Sodium_Liquid_Waves) pos += rendWater(chunkPos, blockPos.y, Waving_Water, tint); break;
    case 180: if (Waving_Features && Sodium_Liquid_Waves && ctrlV.rgb == ivec3(165)) pos += rendWater(chunkPos, blockPos.y, Waving_Water, tint); break;
    case 191: if (Waving_Features) pos += rendWave(chunkPos, Waving_Objects); break;
    case 181:
        if (Waving_Features && (absPos.xz == vec2(2) || absPos.xz == vec2(3))) {
            if (absPos.y == 1 || absPos.y == 8 || absPos.y == 10) pos += rendSwing(blockPos, Waving_Objects);
        } else if (Block_Animations && absPos.xz == vec2(4) && (absPos.y == 4 || absPos.y == 12)) {
            pos += rendSwing(blockPos, Waving_Objects);
        } else if (Waving_Features) {
            pos += rendWave(chunkPos, Waving_Objects);
        }
        break;
    case 25: // Cutouts
        switch (ctrlV.r) {
        case 2: if (Waving_Features) pos += rendWave(chunkPos, Waving_Foliage * 0.5); break;
        case 4:
            if (absPos.y > 3.5 || absPos.y == 0) {
                if (Waving_Features) pos += rendWind(chunkPos, Waving_Grass);
                if (Displacement) pos = grass_physics(pos, u_ModelViewMatrix);
            } else if (Waving_Features) {
                pos += rendWind(chunkPos, Waving_Grass * 0.25);
            }
            break;
        case 5: if (Waving_Features) pos += rendWave(chunkPos, Waving_Fire); break;
        case 6:
            if (Waving_Features) pos += rendWave(chunkPos, Waving_Water * 1.5);
            if (Displacement && absPos.y == 0 || absPos.y > 1) pos = grass_physics(pos, u_ModelViewMatrix);
            break;
        }
        break;
    case 1: // Translucents
        switch (ctrlV.r) {
        case 1:
            if (Portal_Fog) {
                if (absPos.z > 7) pos.x += (blockPos.x == 0) ? -1.5 : 1.5;
                else pos.z += (blockPos.z == 0) ? -1.5 : 1.5;
            }
            break;
        case 2: if (Waving_Features) pos += rendWave(chunkPos, Waving_Objects); break;
        }
        break;
    }

    v_Light = shade;
    v_Color = tint * shade;

    mat4 viewMat = Orthographic ? getOrthoMat(u_ProjectionMatrix, 0.007) : u_ProjectionMatrix;
    mat4 camera = Orthographic ? getIsometricViewMat(u_ModelViewMatrix) : u_ModelViewMatrix;
    gl_Position = viewMat * camera * vec4(pos, 1.0);
}
