#version 140

// Blur Out: the window blurs and fades as uProgress goes from 0 (as it was) to 1 (gone).
// KWin hands us the window, shadow included, as a premultiplied-alpha texture.

uniform sampler2D sampler;
uniform float uProgress;    // 0 = sharp and solid, 1 = fully blurred and gone
uniform float uBlurRadius;  // blur radius in pixels at uProgress = 1
uniform float uFadeStart;   // progress at which the fade begins (blur leads, fade follows)
uniform float uGlow;        // 0..1: brighten towards white as it dissolves

in vec2 texcoord0;
out vec4 fragColor;

const int SAMPLES = 32;
const float GOLDEN_ANGLE = 2.39996323;

// A cheap per-pixel random angle, so the sample pattern doesn't show as rings.
float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void main() {
    float p = clamp(uProgress, 0.0, 1.0);
    float radius = uBlurRadius * p * p;  // eases in: barely blurred at first, then melts
    vec4 color;
    if (radius < 0.5) {
        color = texture(sampler, texcoord0);
    } else {
        vec2 texel = 1.0 / vec2(textureSize(sampler, 0));
        float spin = hash(gl_FragCoord.xy) * 6.2831853;
        vec4 sum = vec4(0.0);
        float total = 0.0;
        // Vogel disk: evenly spread samples over a circle, weighted towards the centre.
        for (int i = 0; i < SAMPLES; ++i) {
            float r = sqrt((float(i) + 0.5) / float(SAMPLES));
            float a = float(i) * GOLDEN_ANGLE + spin;
            vec2 offset = vec2(cos(a), sin(a)) * r * radius * texel;
            float w = 1.0 - 0.6 * r;
            sum += texture(sampler, texcoord0 + offset) * w;
            total += w;
        }
        color = sum / total;
    }
    // A touch of light as it dissolves (colours are premultiplied, so white is vec3(a)).
    color.rgb = mix(color.rgb, vec3(color.a), clamp(uGlow, 0.0, 1.0) * p);
    float alpha = 1.0 - smoothstep(uFadeStart, 1.0, p);
    fragColor = color * alpha;
}
