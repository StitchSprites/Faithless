#version 330
#extension GL_ARB_separate_shader_objects : require

#include <fog.glsl>
#include <oit.glsl>
#include <frag_utils.glsl>
#include <config.glsl>

layout(location = 0) in float vertexDistance;
layout(location = 1) in vec4 vertexColor;

#ifndef OIT_ALPHA_ONLY
layout(location = 0) out vec4 fragColor;
#endif

vec4 calculateFinalColor(vec4 color) {
    #ifdef OIT_ACCUMULATE
    color = sampleColorForAccumulation(color);
    #endif
    color.rgb = cone_filter(Colorblindness, color.rgb);
    return color;
}

void main() {
	vec4 color = vertexColor;
	#ifndef OIT_DEPTH_BOUNDS
	// distance fade, same as vanilla: clouds fade out towards FogCloudsEnd
	color.a *= 1.0 - linear_fog_value(vertexDistance, 0.0, FogCloudsEnd);
	#endif

	#ifdef OIT_ALPHA_ONLY
	executeAlphaOnlyPhase(gl_FragCoord.z, color.a);
	#else
	fragColor = calculateFinalColor(color);
	#endif
}
