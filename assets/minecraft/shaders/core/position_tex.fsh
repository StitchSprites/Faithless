#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>
#include <end_flash_codec.glsl>

uniform sampler2D Sampler0;

layout(location = 0) in vec2 texCoord0;
layout(location = 1) noperspective in vec2 screenNdc;
layout(location = 2) flat in vec3 flashCentre;
layout(location = 3) flat in float flashRadius;

layout(location = 0) out vec4 fragColor;

void main() {
    vec4 color = texture(Sampler0, texCoord0);
    if (color.a == 0.0) {
        discard;
    }

    // Everything that isn't the End Flash marker texture (sun, moon...) renders as vanilla.
    if (ivec4(color * 255.0 + 0.5) != ivec4(255, 0, 254, 255)) {
        fragColor = color * ColorModulator;
        return;
    }

    if (flashCentre.z <= 0.0) discard;

    // Round disk on screen. ProjMat[1][1] / ProjMat[0][0] is the aspect ratio.
    vec2 offset = screenNdc - flashCentre.xy;
    offset.x *= abs(ProjMat[1][1] / ProjMat[0][0]);
    if (length(offset) > flashRadius) discard;

    ivec2 c = clamp(ivec2(floor((flashCentre.xy + FLASH_CENTRE_BIAS) * FLASH_CENTRE_SCALE + 0.5)), ivec2(0), ivec2(16383));
    int r = clamp(int(flashRadius * FLASH_RADIUS_SCALE + 0.5), 1, 16383);
    // Vanilla puts the flash's current intensity in ColorModulator
    int strength = int(clamp(ColorModulator.a, 0.0, 1.0) * 127.0 + 0.5);

    int digits[8] = int[8](c.x / 128, c.x % 128, c.y / 128, c.y % 128, r / 128, r % 128, strength, FLASH_SALT);
    for (int i = 0; i < 7; i++) digits[7] += digits[i];
    digits[7] %= 128;

    ivec2 pixel = ivec2(gl_FragCoord.xy);
    int slot = (pixel.x & 3) + (pixel.y & 1) * 4;

    // The celestial blend mode ADDS rgb and REPLACES alpha: black rgb keeps the sky untouched.
    fragColor = vec4(0.0, 0.0, 0.0, float(FLASH_BASE + digits[slot]) / 255.0);
}
