#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uOrigin;
uniform vec2 uSize;
uniform vec3 uHue;

out vec4 fragColor;

void main() {
    vec2 sv = clamp((FlutterFragCoord().xy - uOrigin) / uSize, 0.0, 1.0);
    vec3 rgb = mix(vec3(1.0), uHue, sv.x) * (1.0 - sv.y);
    fragColor = vec4(rgb, 1.0);
}
