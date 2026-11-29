// Blur Out, soft edges, legacy GLSL (KWin loads blurout_soft_core.frag on core-profile
// contexts and this file otherwise). Same effect; see that file.

// Blur Out, soft edges: a gaussian-weighted blur that also spreads past the window's edges,
// so its outline softens into a haze as it dissolves (the classic style, blurout_core.frag,
// blurs inside the window's rectangle and keeps its edges).
// The effect draws the window uMargin times larger, scaled about its centre, and this shader
// draws the content back at its own size in the middle: the rim it leaves is transparent, and
// the blur spreads into it. KWin hands us the window, shadow included, as a premultiplied-alpha
// texture.

uniform sampler2D sampler;
uniform float uProgress;    // 0 = sharp and solid, 1 = fully blurred and gone
uniform float uBlurRadius;  // blur radius in pixels at uProgress = 1
uniform float uFadeStart;   // progress at which the fade begins (blur leads, fade follows)
uniform float uGlow;        // 0..1: brighten towards white as it dissolves
uniform float uMargin;      // how much larger the effect draws the window (>= 1)

varying vec2 texcoord0;

const int SAMPLES = 64;
const float GOLDEN_ANGLE = 2.39996323;

// A cheap per-pixel random angle, so the sample pattern doesn't show as rings.
float hash(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// Past the window's edge is transparent, not a smear of the edge pixels.
vec4 window(vec2 uv) {
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0))))
        return vec4(0.0);
    return texture2D(sampler, uv);
}

void main() {
    float p = clamp(uProgress, 0.0, 1.0);
    vec2 uv = (texcoord0 - 0.5) * uMargin + 0.5;
    float radius = uBlurRadius * p * p;  // eases in: barely blurred at first, then melts
    vec4 color;
    if (radius < 0.5) {
        color = window(uv);
    } else {
        // No textureSize() here: the screen-space derivative of the texture coordinate is the
        // size of one pixel in texture space (the window is drawn uMargin times larger).
        vec2 texel = vec2(abs(dFdx(uv.x)), abs(dFdy(uv.y)));
        float spin = hash(gl_FragCoord.xy) * 6.2831853;
        vec4 sum = vec4(0.0);
        float total = 0.0;
        // Vogel disk with gaussian weights: evenly spread samples, heavier near the centre.
        for (int i = 0; i < SAMPLES; ++i) {
            float r = sqrt((float(i) + 0.5) / float(SAMPLES));
            float a = float(i) * GOLDEN_ANGLE + spin;
            vec2 offset = vec2(cos(a), sin(a)) * r * radius * texel;
            float w = exp(-3.0 * r * r);
            sum += window(uv + offset) * w;
            total += w;
        }
        color = sum / total;
    }
    color.rgb = mix(color.rgb, vec3(color.a), clamp(uGlow, 0.0, 1.0) * p);
    float alpha = 1.0 - smoothstep(uFadeStart, 1.0, p);
    gl_FragColor = color * alpha;
}
