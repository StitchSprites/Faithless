#version 330
#extension GL_ARB_separate_shader_objects : require

#include <frag_utils.glsl>
#include <config.glsl>

uniform sampler2D Sampler0;

layout(location = 2) in vec2 texCoord0;

layout(location = 0) out vec4 fragColor;

void main() {
    vec4 color = texture(Sampler0, texCoord0);
    if (color.a == 0.0) discard;

    fragColor = color;
    fragColor.rgb = cone_filter(Colorblindness, fragColor.rgb);
}
