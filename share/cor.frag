#version 440
// Filtro de cor das lentes (F): cinza, tinta de fósforo (matrix/âmbar/gelo), cor realçada sobre preto e branco, contraste.
// Recompile depois de mexer:  /usr/lib/qt6/bin/qsb --qt6 -o share/cor.frag.qsb share/cor.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float sat;          // -1 cinza · 0 original · >0 vívido
    float contraste;
    float brilho;
    float forcaTinta;   // 0 sem tinta · 1 monocromático na cor da tinta
    float matiz;        // <0: nenhuma; senão a cor (0..1) que continua colorida sobre o preto e branco
    float tolerancia;   // largura do matiz mantido
    float espaco;       // 0: matiz e saturação HSV (filtros antigos) · 1: matiz e croma OKLCH (âncoras, só vermelho/azul/verde, personalizado)
    vec4 tinta;
};
layout(binding = 1) uniform sampler2D source;

float matizDe(vec3 c) {
    float mx = max(c.r, max(c.g, c.b)), d = mx - min(c.r, min(c.g, c.b));
    if (d < 1e-4) return 0.0;
    float h = mx == c.r ? mod((c.g - c.b) / d, 6.0) : (mx == c.g ? (c.b - c.r) / d + 2.0 : (c.r - c.g) / d + 4.0);
    return h / 6.0;
}

// croma e matiz (0..1) OKLCH de uma cor sRGB. O croma é perceptual: pixel escuro ou pastel tem croma baixo (a saturação HSV dispara em pixel quase preto).
vec2 oklchDe(vec3 c) {
    vec3 lin = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
    float l = pow(max(dot(lin, vec3(0.4122214708, 0.5363325363, 0.0514459929)), 0.0), 1.0 / 3.0);
    float m = pow(max(dot(lin, vec3(0.2119034982, 0.6806995451, 0.1073969566)), 0.0), 1.0 / 3.0);
    float s = pow(max(dot(lin, vec3(0.0883024619, 0.2817188376, 0.6299787005)), 0.0), 1.0 / 3.0);
    float a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    float b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    return vec2(length(vec2(a, b)), fract(atan(b, a) / 6.2831853));
}

void main() {
    vec4 t = texture(source, qt_TexCoord0);
    vec3 rgb = t.a > 0.0 ? t.rgb / t.a : vec3(0.0);
    float l = dot(rgb, vec3(0.299, 0.587, 0.114));
    vec3 base = mix(vec3(l), rgb, 1.0 + sat);
    base = mix(base, tinta.rgb * l, forcaTinta);
    if (matiz >= 0.0) {
        float d, porta;
        if (espaco > 0.5) {
            vec2 ch = oklchDe(rgb);
            d = abs(ch.y - matiz);
            porta = smoothstep(0.04, 0.09, ch.x);  // a mesma porta de croma do detector (FAM_CROMA)
        } else {
            float mx = max(rgb.r, max(rgb.g, rgb.b)), s = mx > 0.0 ? (mx - min(rgb.r, min(rgb.g, rgb.b))) / mx : 0.0;
            d = abs(matizDe(rgb) - matiz);
            porta = smoothstep(0.1, 0.25, s);  // só o que é da cor E saturado fica colorido: cinza e branco não "vazam" (cor pastel conta)
        }
        d = min(d, 1.0 - d);
        base = mix(base, rgb, (1.0 - smoothstep(tolerancia * 0.6, tolerancia, d)) * porta);
    }
    base = (base - 0.5) * (1.0 + contraste) + 0.5 + brilho;
    fragColor = vec4(clamp(base, 0.0, 1.0) * t.a, t.a) * qt_Opacity;
}
