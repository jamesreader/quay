// Blur Out, legacy GLSL (KWin loads blurout_core.frag on core-profile contexts and this
// file otherwise). Same effect: blur and fade as uProgress goes from 0 to 1.

uniform sampler2D sampler;
uniform float uProgress;
uniform float uBlurRadius;
uniform float uFadeStart;
uniform float uGlow;

varying vec2 texcoord0;

const int SAMPLES = 32;
const float GOLDEN_ANGLE = 2.39996323;

float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void main() {
    float p = clamp(uProgress, 0.0, 1.0);
    float radius = uBlurRadius * p * p;
    vec4 color;
    if (radius < 0.5) {
        color = texture2D(sampler, texcoord0);
    } else {
        // No textureSize() here: the screen-space derivative of the texture coordinate
        // is the size of one pixel in texture space.
        vec2 texel = vec2(abs(dFdx(texcoord0.x)), abs(dFdy(texcoord0.y)));
        float spin = hash(gl_FragCoord.xy) * 6.2831853;
        vec4 sum = vec4(0.0);
        float total = 0.0;
        for (int i = 0; i < SAMPLES; ++i) {
            float r = sqrt((float(i) + 0.5) / float(SAMPLES));
            float a = float(i) * GOLDEN_ANGLE + spin;
            vec2 offset = vec2(cos(a), sin(a)) * r * radius * texel;
            float w = 1.0 - 0.6 * r;
            sum += texture2D(sampler, texcoord0 + offset) * w;
            total += w;
        }
        color = sum / total;
    }
    // A touch of light as it dissolves (colours are premultiplied, so white is vec3(a)).
    color.rgb = mix(color.rgb, vec3(color.a), clamp(uGlow, 0.0, 1.0) * p);
    float alpha = 1.0 - smoothstep(uFadeStart, 1.0, p);
    gl_FragColor = color * alpha;
}
