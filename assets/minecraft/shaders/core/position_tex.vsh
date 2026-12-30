#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <minecraft:projection.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec2 UV0;

layout(location = 0) out vec2 texCoord0;
layout(location = 1) noperspective out vec2 screenNdc;    // this pixel, in -1..1
layout(location = 2) flat out vec3 flashCentre;           // xy = quad centre in -1..1, z = clip w
layout(location = 3) flat out float flashRadius;          // same units as screen Y

void main() {
    gl_Position = ProjMat * ModelViewMat * vec4(Position, 1.0);
    texCoord0 = UV0;
    screenNdc = gl_Position.xy / gl_Position.w;

    // Celestial quads are flat in XZ and centred on the Y axis. Every corner gives the same
    // answer here, so both triangles of the quad agree exactly. (Unused for other textures.)
    vec3 viewCentre = (ModelViewMat * vec4(0.0, Position.y, 0.0, 1.0)).xyz;
    vec4 clipCentre = ProjMat * vec4(viewCentre, 1.0);
    flashCentre = vec3(clipCentre.xy / clipCentre.w, clipCentre.w);

    // Half width of the quad over its distance. Built from lengths so all four corners agree exactly.
    float halfWidth = length(ModelViewMat[0].xyz) * abs(Position.x);
    flashRadius = halfWidth / length(viewCentre) * abs(ProjMat[1][1]);
}
