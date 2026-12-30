#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:globals.glsl>
#include <config.glsl>
#include <end_flash_codec.glsl>

// Screen-space distortion, run by post_effect/end_of_frame.json on the finished frame.
//  * End Crystal beams: core/entity.fsh paints a marker (fract(uv), 0, alpha = 12/255).
//  * End Flashes: core/position_tex.fsh hides data in the sky's alpha (see end_flash_codec.glsl).
//
// Limitation: translucent things drawn in front of either effect (particles, water, glass) are
// already blended in and change the marker alpha, so those pixels are not distorted.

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

// ---- End Flash tunables ----
const float FLASH_TWIST     = 4.0;   // how tightly space winds up (radians)
const float FLASH_ARMS      = 5.0;   // number of spiral arms
const float FLASH_GLOW      = 0.35;  // brightness of the arms
const float PORTAL_SIZE     = 0.28;  // largest portal, as a fraction of the flash radius
const float PORTAL_OPENS_AT = 0.35;  // flash strength where the portal appears
const float PORTAL_FULL_AT  = 0.90;  // flash strength where it is fully open
const float RIFT_TWIST      = 6.0;   // how hard the image inside the rift is wound
const float RIFT_RAGGED     = 0.09;  // how uneven the rift's edge is (0 = perfect circle)
const float SPIN_SPEED      = TAU * 400.0; // whole turns per GameTime wrap, so it never jumps
const bool  FLASH_DEBUG     = false; // true = split test view: left = sky before warping, right = borrow map
const int   FILL_STEPS      = 24;    // search steps when the wanted sky is covered
const vec3  FLASH_COLOR     = vec3(0.60, 0.10, 0.85);
const vec3  RIM_COLOR       = vec3(0.95, 0.40, 0.95);

bool is_beam(vec4 c) {
    return abs(c.a - BEAM_ALPHA) < 0.5 / 255.0;
}

bool is_flash(vec4 c) {
    int a = int(c.a * 255.0 + 0.5);
    return a >= FLASH_BASE && a < FLASH_BASE + 128;
}

// Reads one 4x2 data block. False if any of it is covered by something else.
bool read_block(ivec2 origin, ivec2 size, out vec2 centre, out float radius, out float strength) {
    if (any(lessThan(origin, ivec2(0))) || any(greaterThan(origin + ivec2(3, 1), size - 1))) return false;
    int d[8];
    for (int i = 0; i < 8; i++) {
        vec4 s = texelFetch(MainSampler, origin + ivec2(i & 3, i >> 2), 0);
        if (!is_flash(s)) return false;
        d[i] = int(s.a * 255.0 + 0.5) - FLASH_BASE;
    }
    int sum = FLASH_SALT;
    for (int i = 0; i < 7; i++) sum += d[i];
    if (d[7] != sum % 128) return false;

    vec2 ndc = vec2(d[0] * 128 + d[1], d[2] * 128 + d[3]) / FLASH_CENTRE_SCALE - FLASH_CENTRE_BIAS;
    centre = (ndc * 0.5 + 0.5) * vec2(size);   // in texels, using the real screen size
    radius = float(d[4] * 128 + d[5]) / FLASH_RADIUS_SCALE * 0.5 * float(size.y);
    strength = float(d[6]) / 127.0;
    return true;
}

// Sky colour at a point inside the flash (p: -1..1 around the centre).
// If terrain covers it, or it is off screen, slide back toward this pixel until we find sky.
// Sliding (instead of giving up) is what stops terrain leaving ghost outlines in the warp.
vec3 sky_at(vec2 p, vec2 centre, float radius, vec3 own, ivec2 size) {
    vec2 target = centre + p * radius;
    for (int i = 0; i < FILL_STEPS; i++) {
        ivec2 at = ivec2(floor(mix(target, gl_FragCoord.xy, float(i) / float(FILL_STEPS))));
        if (any(lessThan(at, ivec2(0))) || any(greaterThanEqual(at, size))) continue;
        vec4 s = texelFetch(MainSampler, at, 0);
        if (is_flash(s)) return s.rgb;
    }
    return own;
}

vec2 polar(float angle, float r) {
    return vec2(cos(angle), sin(angle)) * r;
}

vec3 end_flash(vec3 sky, ivec2 size) {
    ivec2 block = ivec2(gl_FragCoord.xy) & ~ivec2(3, 1);
    const ivec2 nearby[5] = ivec2[](ivec2(0, 0), ivec2(-4, 0), ivec2(4, 0), ivec2(0, -2), ivec2(0, 2));

    vec2 centre = vec2(0.0);
    float radius = 0.0, strength = 0.0;
    bool found = false;
    for (int i = 0; i < 5 && !found; i++) found = read_block(block + nearby[i], size, centre, radius, strength);
    if (!found) return sky;

    vec2 p = (gl_FragCoord.xy - centre) / radius;
    float r = length(p);
    if (r >= 1.0) return sky;

    float power = smoothstep(0.0, 0.3, strength);
    float open = smoothstep(PORTAL_OPENS_AT, PORTAL_FULL_AT, strength);

    float ang = atan(p.y, p.x);
    float time = GameTime * SPIN_SPEED;
    float edge = 1.0 - r * r;

    // Torn edge: a few waves running around the rim in both directions
    float ragged = 0.55 * sin(ang * 3.0 + time)
                 + 0.30 * sin(ang * 5.0 - time * 2.0)
                 + 0.15 * sin(ang * 11.0 + time * 3.0);
    float portal = PORTAL_SIZE * open * (1.0 + RIFT_RAGGED * ragged);

    // ── Warped space around the rift ──
    float wound = ang + FLASH_TWIST * power * (1.0 - r) * (1.0 - r);
    float lensR = max(r - portal * portal / max(r, 0.001) * edge, 0.0);
    lensR *= 1.0 + 0.05 * power * edge * sin(wound * 2.0 + r * 9.0 - time);
    if (FLASH_DEBUG) {
        if (p.x < 0.0) return sky;                  // left half: exactly what the warp has to work with
        ivec2 at = ivec2(floor(centre + polar(wound, min(lensR, 0.98)) * radius));
        if (any(lessThan(at, ivec2(0))) || any(greaterThanEqual(at, size))) return vec3(0.0, 0.0, 1.0); // off screen
        return is_flash(texelFetch(MainSampler, at, 0)) ? vec3(0.0, 0.5, 0.0)   // open sky
                                                        : vec3(1.0, 0.0, 0.0);  // covered
    }

    vec3 color = sky_at(polar(wound, min(lensR, 0.98)), centre, radius, sky, size);

    float arms = pow(0.5 + 0.5 * sin(wound * FLASH_ARMS + log(r + 0.02) * 7.0 - time), 4.0);
    color += FLASH_COLOR * arms * edge * edge * power * FLASH_GLOW;

    // ── Inside the rift: the surrounding sky turned inside out, wound the OTHER way ──
    if (portal > 0.001) {
        float inside = 1.0 - smoothstep(portal - 0.015, portal + 0.005, r);
        if (inside > 0.0) {
            float q = clamp(r / portal, 0.0, 1.0);
            float twist = ang - RIFT_TWIST * (1.0 - q) + time
                        + 0.45 * sin(q * 11.0 + ang * 3.0 + time * 2.0);
            float reach = mix(0.95, portal, q) * (1.0 + 0.10 * sin(ang * 4.0 - q * 14.0 - time * 3.0));
            reach = min(reach, 0.98);

            // red, green and blue bend by different amounts, like light through a bad lens
            vec3 image;
            image.r = sky_at(polar(twist + 0.14, reach), centre, radius, sky, size).r;
            image.g = sky_at(polar(twist,        reach), centre, radius, sky, size).g;
            image.b = sky_at(polar(twist - 0.14, reach), centre, radius, sky, size).b;

            // positive log and time terms: mirrored spiral, turning opposite to the outer one
            float phase = ang * 3.0 + log(q + 0.03) * 6.0 + time * 2.0 + sin(q * 9.0 - time) * 0.8;
            float spiral = pow(0.5 + 0.5 * sin(phase), 3.0);

            vec3 throat = image * 1.5 + FLASH_COLOR * spiral * (0.15 + 0.6 * q);
            throat *= smoothstep(0.0, 0.55, q);      // falls away into black at the middle
            color = mix(color, throat, inside);
        }
        float glow = exp(-abs(r - portal) * 38.0) * (0.85 + 0.15 * ragged);
        color += RIM_COLOR * glow * open;
    }

    return clamp(color, 0.0, 1.0);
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
    } else if (is_flash(mainSample)) {
        mainRgb = end_flash(mainRgb, textureSize(MainSampler, 0));
    }

    fragColor = vec4(mainRgb, 1.0);
}
