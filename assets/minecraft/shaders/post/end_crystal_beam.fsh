#version 330
#extension GL_ARB_separate_shader_objects : require

#include <config.glsl>

// End Crystal beam distortion.
//
// This used to be part of the transparency post chain, which 26.3 removed (order-independent
// transparency replaced it). core/entity.fsh still paints the beam as a marker colour
// (fract(uv), 0, alpha = 12/255) into the main target; this pass runs on the finished frame
// (post_effect/end_of_frame.json) and replaces those marker pixels with distorted background.
//
// Limitation: translucent things drawn in front of the beam (particles, water, glass) are already
// blended into the main target by now and change the marker alpha, so those pixels show the
// undistorted marker colour instead of the effect.

uniform sampler2D MainSampler;

layout(location = 0) in vec2 texCoord;
layout(location = 0) out vec4 fragColor;

// ---- End Crystal beam distortion tunables ----
const float BEAM_ALPHA   = 12.0 / 255.0; // marker written by entity.fsh
const float MIN_PUSH     = 6.0;          // smallest displacement, in pixels
const float MAX_PUSH     = 22.0;         // largest displacement, in pixels
const int   SEARCH_STEPS = 10;           // how far we hunt for background outside the beam
const float SEARCH_GROW  = 1.45;         // each step reaches this much further
const vec3  VOID_COLOR   = vec3(0.03, 0.0, 0.06); // used if the beam fills the whole search area
const float TAU          = 6.2831853;

bool is_beam(vec4 c) {
    return abs(c.a - BEAM_ALPHA) < 0.5 / 255.0;
}

void main() {
    vec4 mainSample = texture(MainSampler, texCoord);
    vec3 mainRgb = mainSample.rgb;

    if (Fabulous_End_Crystals && is_beam(mainSample)) {
        // The beam overwrote the pixels behind it, so the "background" has to be
        // borrowed from the nearest non-beam pixels, pushed along a swirling direction field.
        ivec2 size = textureSize(MainSampler, 0);
        ivec2 here = ivec2(texCoord * vec2(size));

        float pu = mainSample.r * TAU;               // fract(u) of the beam texture
        float pv = mainSample.g * TAU;               // fract(v), scrolls along the beam over time
        float angle = 2.0 * pu + pv;                 // integer multipliers keep it seamless at the wrap
        vec2 dir = vec2(cos(angle), sin(angle));
        float amp = 0.5 + 0.5 * sin(3.0 * pv - pu);
        float dist = mix(MIN_PUSH, MAX_PUSH, amp);

        vec3 bg = VOID_COLOR;
        for (int i = 0; i < SEARCH_STEPS; i++) {
            ivec2 pa = here + ivec2(round(dir * dist));
            ivec2 pb = here - ivec2(round(dir * dist));
            if (all(greaterThanEqual(pa, ivec2(0))) && all(lessThan(pa, size))) {
                vec4 s = texelFetch(MainSampler, pa, 0);
                if (!is_beam(s)) { bg = s.rgb; break; }
            }
            if (all(greaterThanEqual(pb, ivec2(0))) && all(lessThan(pb, size))) {
                vec4 s = texelFetch(MainSampler, pb, 0);
                if (!is_beam(s)) { bg = s.rgb; break; }
            }
            dist *= SEARCH_GROW;
        }

        mainRgb = bg * mix(0.9, 1.1, amp); // faint shimmer
    }

    fragColor = vec4(mainRgb, 1.0);
}
