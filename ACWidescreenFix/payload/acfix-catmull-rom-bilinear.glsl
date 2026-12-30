/*
    ACWidescreenFix - presentation shader for American Conquest (cnc-ddraw, OpenGL renderer)

    1. Catmull-Rom upscaling (menus / videos 1024x768 -> screen height). Identity at 1:1.
    2. Contrast adaptive sharpening (CAS).
    3. Mild vibrance + contrast.

    Catmull-Rom part: MIT license, TheRealMJP
        https://gist.github.com/TheRealMJP/c83b8c0f46b63f3a88a5986f4fa982b1
    CAS part: MIT license, AMD FidelityFX CAS (simplified 5-tap variant)

    NOTE: the file name must end with "bilinear.glsl" (cnc-ddraw enables GL_LINEAR for such files) and contain
    "catmull-rom-bilinear" (cnc-ddraw then skips the shader when the picture is shown 1:1; an extra pass on
    surfaces wider than 4096 px breaks its OpenGL renderer). So it works on scaled pictures only: menus and
    in-game resolutions smaller than the desktop.
    The three values below are rewritten by the installer (-Sharpen / -Saturation / -Contrast).
*/

#define ACFIX_SHARPEN    0.50
#define ACFIX_SATURATION 1.12
#define ACFIX_CONTRAST   1.04

#if defined(VERTEX)

#if __VERSION__ >= 130
#define COMPAT_VARYING out
#define COMPAT_ATTRIBUTE in
#define COMPAT_TEXTURE texture
#else
#define COMPAT_VARYING varying
#define COMPAT_ATTRIBUTE attribute
#define COMPAT_TEXTURE texture2D
#endif

#ifdef GL_ES
#define COMPAT_PRECISION mediump
precision COMPAT_PRECISION float;
#else
#define COMPAT_PRECISION
#endif

COMPAT_ATTRIBUTE vec4 VertexCoord;
COMPAT_ATTRIBUTE vec4 COLOR;
COMPAT_ATTRIBUTE vec4 TexCoord;
COMPAT_VARYING vec4 COL0;
COMPAT_VARYING vec4 TEX0;

uniform mat4 MVPMatrix;
uniform COMPAT_PRECISION int FrameDirection;
uniform COMPAT_PRECISION int FrameCount;
uniform COMPAT_PRECISION vec2 OutputSize;
uniform COMPAT_PRECISION vec2 TextureSize;
uniform COMPAT_PRECISION vec2 InputSize;

void main()
{
    gl_Position = MVPMatrix * VertexCoord;
    COL0 = COLOR;
    TEX0.xy = TexCoord.xy;
}

#elif defined(FRAGMENT)

#if __VERSION__ >= 130
#define COMPAT_VARYING in
#define COMPAT_TEXTURE texture
out vec4 FragColor;
#else
#define COMPAT_VARYING varying
#define FragColor gl_FragColor
#define COMPAT_TEXTURE texture2D
#endif

#ifdef GL_ES
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif
#define COMPAT_PRECISION mediump
#else
#define COMPAT_PRECISION
#endif

uniform COMPAT_PRECISION int FrameDirection;
uniform COMPAT_PRECISION int FrameCount;
uniform COMPAT_PRECISION vec2 OutputSize;
uniform COMPAT_PRECISION vec2 TextureSize;
uniform COMPAT_PRECISION vec2 InputSize;
uniform sampler2D Texture;
COMPAT_VARYING vec4 TEX0;

#define SourceSize vec4(TextureSize, 1.0 / TextureSize)

// Catmull-Rom, 5 bilinear fetches
vec3 SampleCR(vec2 uv)
{
    vec2 samplePos = uv * SourceSize.xy;
    vec2 texPos1 = floor(samplePos - 0.5) + 0.5;
    vec2 f = samplePos - texPos1;

    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);

    vec2 w12 = w1 + w2;
    vec2 offset12 = w2 / (w1 + w2);

    vec2 texPos0  = (texPos1 - 1.0) * SourceSize.zw;
    vec2 texPos3  = (texPos1 + 2.0) * SourceSize.zw;
    vec2 texPos12 = (texPos1 + offset12) * SourceSize.zw;

    float wtm = w12.x * w0.y;
    float wml = w0.x * w12.y;
    float wmm = w12.x * w12.y;
    float wmr = w3.x * w12.y;
    float wbm = w12.x * w3.y;

    vec3 result = vec3(0.0);
    result += COMPAT_TEXTURE(Texture, vec2(texPos12.x, texPos0.y)).rgb * wtm;
    result += COMPAT_TEXTURE(Texture, vec2(texPos0.x, texPos12.y)).rgb * wml;
    result += COMPAT_TEXTURE(Texture, vec2(texPos12.x, texPos12.y)).rgb * wmm;
    result += COMPAT_TEXTURE(Texture, vec2(texPos3.x, texPos12.y)).rgb * wmr;
    result += COMPAT_TEXTURE(Texture, vec2(texPos12.x, texPos3.y)).rgb * wbm;
    return clamp(result / (wtm + wml + wmm + wmr + wbm), 0.0, 1.0);
}

void main()
{
    vec2 uv = TEX0.xy;
    vec3 e = SampleCR(uv);

    // one output pixel expressed in texture coordinates (equals one texel at 1:1)
    vec2 px = (InputSize / TextureSize) / OutputSize;
    // never sample closer than half a texel when upscaling, keeps the kernel meaningful
    px = max(px, 0.5 * SourceSize.zw);

    vec3 b = COMPAT_TEXTURE(Texture, uv + vec2(0.0, -px.y)).rgb;
    vec3 d = COMPAT_TEXTURE(Texture, uv + vec2(-px.x, 0.0)).rgb;
    vec3 f = COMPAT_TEXTURE(Texture, uv + vec2( px.x, 0.0)).rgb;
    vec3 h = COMPAT_TEXTURE(Texture, uv + vec2(0.0,  px.y)).rgb;

    // --- CAS
    vec3 mn = min(e, min(min(b, d), min(f, h)));
    vec3 mx = max(e, max(max(b, d), max(f, h)));
    vec3 amp = sqrt(clamp(min(mn, 2.0 - mx) / max(mx, vec3(1.0 / 255.0)), 0.0, 1.0));
    float peak = -1.0 / mix(8.0, 5.0, clamp(ACFIX_SHARPEN, 0.0, 1.0));
    vec3 w = amp * peak * step(0.001, ACFIX_SHARPEN);
    vec3 col = ((b + d + f + h) * w + e) / (1.0 + 4.0 * w);
    col = clamp(col, 0.0, 1.0);

    // --- vibrance: boosts muted colours more than already saturated ones
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    float sat = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
    float k = 1.0 + (ACFIX_SATURATION - 1.0) * (1.0 - sat);
    col = mix(vec3(luma), col, k);

    // --- contrast around mid grey
    col = (col - 0.5) * ACFIX_CONTRAST + 0.5;

    FragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
#endif
