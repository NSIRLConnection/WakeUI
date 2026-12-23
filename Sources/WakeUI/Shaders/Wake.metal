#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float4 viewport;  // flow-space size in points, distance traveled, integration step
    float4 settings;  // speed, turbulence, body count, reset
    float4 basis;     // flow axis and perpendicular
    float4 c0, c1, c2, c3;
    float4 motion, optics;
};

struct Pulse { float4 bounds, details; };

struct Body {
    float4 bounds;
    float4 properties;
    float4 basis; // columns: local x and y in flow space
};

// Invert the same axes used to rotate contour displacements back to
// flow space. A nonuniform scale after rotation can skew these axes.
float2 bodyLocal(float2 delta, float4 basis) {
    float determinant = basis.x * basis.w - basis.y * basis.z;
    return (delta.x * float2(basis.w, -basis.y) + delta.y * float2(-basis.z, basis.x)) / determinant;
}

constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);

float roundedBox(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - radius;
}

// A scalar stream function. Velocity is its perpendicular gradient, so the
// field is divergence-free without a pressure solve. Constant values along
// a solid's boundary redirect the current tangentially around its contour.
float ambient(float2 p, float t, constant Uniforms &u) {
    float swell = 12.0f * sin(p.x * 0.014f + p.y * 0.009f - t)
                +  6.0f * sin(p.x * 0.022f - p.y * 0.034f - t * 1.3f)
                +  3.5f * cos(p.x * 0.036f + p.y * 0.061f - t * 2.2f);
    return p.y - (p.x - u.viewport.x * 0.5f) * u.motion.z + u.settings.y * swell;
}

kernel void streamField(texture2d<float, access::write> field [[texture(0)]],
                        texture2d<float> history [[texture(1)]],
                        constant Uniforms &u [[buffer(0)]],
                        constant Body *bodies [[buffer(1)]],
                        constant Pulse *pulses [[buffer(2)]],
                        uint2 index [[thread_position_in_grid]]) {
    if (index.x >= field.get_width() || index.y >= field.get_height()) return;
    float2 uv = (float2(index) + 0.5f) / float2(field.get_width(), field.get_height());
    float2 p = uv * u.viewport.xy;
    float t = u.viewport.z * 0.009f;
    float turbulence = u.settings.y;
    float psi = ambient(p, t, u);
    if (u.settings.w == 0.0f) psi += history.sample(linearSampler, uv).y;
    float injection = 0.0f, impulse = 0.0f;
    float obstacleWeight = 0.0f, boundarySum = 0.0f, solid = 0.0f;

    // Pulses shape the stream function before the solids impose their boundaries.
    for (uint i = 0; i < uint(u.motion.y); ++i) {
        Pulse b = pulses[i];
        float age = b.details.z;
        float r = b.bounds.z;
        float2 q = (p - b.bounds.xy - b.details.xy * (age * 0.034f)) / r;
        float d2 = dot(q, q);
        if (d2 > 9.0f) continue;
        float fade = b.bounds.w * (1.0f - age) * (1.0f - age);
        float bell = exp(-1.45f * d2) * fade;
        float mode = b.details.w;
        if (mode <= 1.0f) {
            // A translating dipole aligned with the drag or, for a tap, a pair of eddies.
            float2 v = b.details.xy / max(320.0f, length(b.details.xy));
            // Mode 0 marks a tap explicitly, even a stationary drag stays a drag.
            float stream = mode == 0.0f ? -q.y : dot(q, float2(-v.y, v.x));
            psi += stream * r * 0.85f * bell;
            impulse += stream * 38.0f * bell;
            injection += 0.85f * bell;
        } else if (mode == 2.0f) {
            injection += 9.0f * bell;
            impulse += 28.0f * bell * sin(t * 3.0f + q.y * 3.0f);
        } else if (mode == 3.0f) {
            float dist = sqrt(d2);
            float front = (dist - 0.25f - age * 2.2f) * 4.0f;
            float ring = fade * exp(-front * front);
            psi -= r * q.y * (0.92f * bell + 0.58f * ring);
            injection += 3.2f * ring;
            impulse -= 28.0f * ring * q.y;
        } else {
            // Rotational velocity comes from the perpendicular gradient of a Gaussian.
            psi += r * 0.93f * bell;
            impulse += 68.0f * bell;
            injection += bell * (0.7f + 0.6f * cos(atan2(q.y, q.x) * 3.0f + d2 * 8.0f - age * 8.0f));
        }
    }

    for (uint i = 0; i < uint(u.settings.z); ++i) {
        Body b = bodies[i];
        float2 delta = p - b.bounds.xy;
        float radius = b.properties.x;
        float kind = b.properties.y;
        float strength = b.properties.z;
        float r = max(6.0f, min(b.bounds.z, b.bounds.w));
        if (kind == 0.0f) {
            float2 local = delta;
            float extent = b.bounds.z;
            if (b.basis.y != 0.0f || b.basis.z != 0.0f) {
                local = bodyLocal(delta, b.basis);
                extent = dot(abs(b.basis.xz), b.bounds.zw - radius) + radius;
            }
            float d = roundedBox(local, b.bounds.zw, radius) - 1.0f;
            float weight = r / (r + max(0.0f, d));
            weight *= weight;
            // Interpolate between neighboring solids. Selecting the nearest
            // one would introduce a seam where their distances coincide.
            float influence = weight / max(0.001f, 1.0f - weight);
            obstacleWeight += influence;
            boundarySum += influence * ambient(b.bounds.xy, t, u);
            solid = max(solid, 1.0f - smoothstep(-1.5f, 1.5f, d));
            float downstream = max(0.0f, delta.x - extent);
            float wake = smoothstep(0.0f, 1.0f, downstream / r)
                       * exp(-downstream / (r * 5.0f) - abs(delta.y) / (r * 1.7f));
            psi += turbulence * r * 0.68f * wake * sin(downstream * 1.8f / r - t * 3.0f);
            impulse -= b.properties.w * weight * 42.0f;
            injection += abs(b.properties.w) * weight * 1.6f;
        } else if (kind < 3.0f) {
            float2 q = delta / r;
            if (kind == 1.0f) {
                float falloff = exp(-dot(q, q));
                injection += strength * falloff * (2.7f + 1.6f * sin(t * 4.0f + q.y * 4.0f));
                impulse += 38.0f * strength * falloff * sin(t * 4.8f + q.x * 1.5f);
            } else {
                float lens = exp(-dot(q, q) * 0.12f);
                psi += strength * delta.y * lens * 0.68f;
            }
        }
    }
    // Store values relative to the centerline to retain subpoint precision.
    float stream = (psi + boundarySum) / (1.0f + obstacleWeight);
    field.write(float4(stream - 0.5f * u.viewport.y, injection, impulse, solid), index);
}

// Solve for two displacement components around the strokes. Ink pixels keep
// their component's anchor. Open pixels exchange offsets with their neighbors.
// Coarse passes spread the bend; fine passes recover small gaps and counters.
kernel void relaxContours(texture2d<float, access::read> source [[texture(0)]],
                        texture2d<float, access::write> target [[texture(1)]],
                        constant uint &stride [[buffer(0)]],
                        uint2 p [[thread_position_in_grid]]) {
    if (p.x >= source.get_width() || p.y >= source.get_height()) return;
    float4 texel = source.read(p);
    if (texel.z == 0.0f) {
        uint2 last = uint2(source.get_width(), source.get_height()) - 1;
        uint2 lo = max(p, uint2(stride)) - stride;
        uint2 hi = min(p + stride, last);
        float4 sum = source.read(uint2(lo.x, p.y)) + source.read(uint2(hi.x, p.y))
                   + source.read(uint2(p.x, lo.y)) + source.read(uint2(p.x, hi.y));
        float edge = float(min(min(p.x, last.x - p.x), min(p.y, last.y - p.y)));
        texel = (texel * 0.2f + sum * 0.2f) * smoothstep(0.0f, 10.0f, edge);
        texel.z = 0.0f;
    }
    target.write(texel, p);
}

kernel void applyContours(texture2d<float, access::read> field [[texture(0)]],
                        texture2d<float> contours [[texture(1)]],
                        texture2d<float, access::write> output [[texture(2)]],
                        constant Uniforms &u [[buffer(0)]],
                        constant Body &b [[buffer(1)]],
                        uint2 index [[thread_position_in_grid]]) {
    if (index.x >= field.get_width() || index.y >= field.get_height()) return;
    float2 p = (float2(index) + 0.5f) * u.viewport.xy / float2(field.get_width(), field.get_height());
    float2 delta = p - b.bounds.xy;
    float2 local = bodyLocal(delta, b.basis);
    float2 extent = 2.0f * b.bounds.zw;
    float2 pixels = float2(contours.get_width(), contours.get_height());
    float2 scale = extent / (pixels - 2.0f * b.properties.x);
    float2 uv = local / (scale * pixels) + 0.5f;
    float4 cell = field.read(index);
    if (any(uv < 0.0f) || any(uv > 1.0f)) {
        output.write(cell, index);
        return;
    }
    float4 contour = contours.sample(linearSampler, uv);
    if (contour.w <= 0.0f) {
        output.write(cell, index);
        return;
    }

    float2 offset = contour.xy * scale;
    float2 warped = p + (offset.x * b.basis.xy + offset.y * b.basis.zw);
    float t = u.viewport.z * 0.009f;
    float base = ambient(p, t, u) - u.viewport.y * 0.5f;
    cell.x = ambient(warped, t, u) - u.viewport.y * 0.5f
           + (cell.x - base) * (1.0f - contour.w);
    cell.y += abs(b.properties.w) * contour.w * 1.6f;
    cell.z -= b.properties.w * contour.w * 42.0f;
    cell.w = max(cell.w, contour.z);
    output.write(cell, index);
}

// Semi-Lagrangian transport of dye and lateral displacement. Backtrace in
// point units, then sample the previous frame. Input/output never alias.
kernel void advect(texture2d<float, access::read> field [[texture(0)]],
                   texture2d<float> history [[texture(1)]],
                   texture2d<float, access::write> output [[texture(2)]],
                   constant Uniforms &u [[buffer(0)]],
                   uint2 index [[thread_position_in_grid]]) {
    if (index.x >= field.get_width() || index.y >= field.get_height()) return;
    uint2 last = uint2(field.get_width(), field.get_height()) - 1;
    float2 uv = (float2(index) + 0.5f) / float2(last + 1);
    float2 step = u.viewport.xy / float2(last + 1);
    uint2 lo = max(index, uint2(1)) - 1;
    uint2 hi = min(index + 1, last);
    float dx = field.read(uint2(hi.x, index.y)).x - field.read(uint2(lo.x, index.y)).x;
    float dy = field.read(uint2(index.x, hi.y)).x - field.read(uint2(index.x, lo.y)).x;
    float2 grad = float2(dx, dy) / (step * float2(hi - lo));
    float2 velocity = float2(grad.y, -grad.x) * u.settings.x;
    float dt = u.viewport.w;
    float2 from = uv - velocity * dt / u.viewport.xy;
    float2 material = 0.0f;
    if (u.settings.w == 0.0f && all(from >= 0.0f) && all(from <= 1.0f)) {
        material = history.sample(linearSampler, from).rg;
    }
    float4 cell = field.read(index);
    material = material * exp(-float2(0.95f, 2.05f) * dt) + cell.yz * dt;
    material = clamp(material, float2(0, -10), float2(1.6f, 10)) * (1.0f - cell.w);
    output.write(float4(material, 0, 1), index);
}

struct Vertex {
    float4 position [[position]];
    float2 uv;
};

vertex Vertex fullscreen(uint i [[vertex_id]]) {
    float2 uv = float2(i == 1 ? 2 : 0, i == 2 ? 2 : 0);
    return { float4(uv * float2(2, -2) + float2(-1, 1), 0, 1), uv };
}

float hash(float x) {
    x = fract(x * 0.1031f);
    x *= x + 33.33f;
    return fract(x * (x + x));
}

float3 palette(float v, constant Uniforms &u) {
    v = saturate(v) * 3.0f;
    return v < 1.0f ? mix(u.c0.rgb, u.c1.rgb, v) :
           v < 2.0f ? mix(u.c1.rgb, u.c2.rgb, v - 1.0f) : mix(u.c2.rgb, u.c3.rgb, v - 2.0f);
}

// A narrow filament plus its softer halo. Use screen-space derivatives to
// keep the bands from shimmering when the field compresses around a body.
float filament(float lane, float x, float travel) {
    float id = floor(lane);
    float seed = hash(id + 41.3f);
    float d = abs(fract(lane) - 0.5f);
    float width = min(0.5f, max(0.033f, fwidth(lane) * 0.53f));
    float core = (1.0f - smoothstep(0.0f, width + 0.105f, d)) * min(1.0f, 0.15f / width);
    float gleam = fract((x - travel * (0.7f + 0.6f * seed)) / (120.0f + seed * 175.0f) + hash(id));
    float streak = smoothstep(0.68f, 0.95f, gleam) * (1.0f - smoothstep(0.95f, 1.0f, gleam));
    return (core + 0.20f * exp(-d * d * 18.0f)) * (0.21f + 0.46f * seed + streak * 1.4f);
}

// Mix the lattice coordinates as integers. Float IDs lose neighboring
// corners after hours of travel, especially in the finer noise octaves.
// The two odd multipliers scramble the bits before scaling to [0, 1].
float noiseHash(uint id) {
    uint v = id * 0x7feb352du;
    v = (v ^ (v >> 16)) * 0x846ca68bu;
    return float(v) * 0x1p-32f;
}

float valueNoise(float2 p) {
    float2 cell = floor(p), f = fract(p);
    f = f * f * (3.0f - 2.0f * f);
    uint2 c = as_type<uint2>(int2(cell));
    uint id = c.x + c.y * 317u;
    return mix(mix(noiseHash(id), noiseHash(id + 1u), f.x),
               mix(noiseHash(id + 317u), noiseHash(id + 318u), f.x), f.y);
}

float plume(float2 p) {
    float value = 0.0f;
    float gain = 0.55f;
    for (int octave=0; octave<4; ++octave) {
        value += valueNoise(p) * gain;
        p = float2(1.6f*p.x - 1.2f*p.y, 1.2f*p.x + 1.6f*p.y) + 21.0f;
        gain *= 0.5f;
    }
    return value;
}

float isoline(float phase, float width) {
    float d = abs(fract(phase + 0.5f) - 0.5f);
    float aa = max(0.0001f, fwidth(phase));
    return (1.0f - smoothstep(width-aa, width+aa, d)) * saturate(width * 2.0f / aa);
}

// Evaluate the low-frequency noise once per grid cell. Keep this texture
// in unwarped stream coordinates so compressed edges stay sharp on screen.
kernel void pigmentDensity(texture2d<float, access::write> density [[texture(3)]],
                           constant Uniforms &u [[buffer(0)]],
                           uint2 index [[thread_position_in_grid]]) {
    if (index.x >= density.get_width() || index.y >= density.get_height()) return;
    float2 uv = (float2(index)+0.5f) / float2(density.get_width(), density.get_height());
    float2 p = uv * u.viewport.xy;
    float travel = u.viewport.z;
    p.x -= travel;
    float n;
    if (u.motion.x == 1.0f) {
        p *= float2(0.008f, 0.023f);
        n = plume(p + 2.3f * plume(p * 0.6f + 17.0f));
    } else {
        p *= float2(0.010f, 0.015f);
        n = plume(p + 2.8f*float2(plume(p*0.77f + travel*0.0013f),
                                 plume(p*0.65f + 7.0f - travel*0.0015f)));
    }
    density.write(float4(n), index);
}

// The source is uploaded once, in the same top-left row order as the drawable.
float4 refractImage(texture2d<float> picture, float2 screenUV, float2 uv,
                    float4 f, float ink, constant Uniforms &u) {
    float x = uv.x * u.viewport.x;
    float z = u.viewport.z;
    float wave = sin(f.x * 0.128f + x * 0.04f - z * 0.033f);
    float phase = (x - z) * 0.063f + sin(f.x * 0.066f + z * 0.018f) * 2.2f;
    float bend = clamp(f.x - uv.y * u.viewport.y, -38.0f, 38.0f);
    float2 shift = float2(sin(phase) * 6.0f + wave * 2.0f,
                          bend * 0.38f + wave * 4.0f + cos(phase * 1.5f) * 2.0f + ink * 8.0f);
    shift *= u.optics.y * (1.0f - f.w) / u.viewport.xy;
    float2 warped = screenUV + shift.x * u.basis.xy + shift.y * u.basis.zw;
    float4 image = picture.sample(linearSampler, warped, level(0.0f));
    float progress = u.optics.z;
    if (progress <= 0.0f) return 0.0f;
    if (progress < 1.0f) {
        float ripple = 0.12f * (plume(float2(f.x * 0.046f, progress * 4.1f)) - 0.5f);
        float edge = progress + sin(progress * M_PI_F) *
            (ripple + wave * 0.014f + 0.055f * sin(f.x * 0.075f + progress * 11.0f)
             - 0.08f * f.w + 0.08f * ink);
        image *= smoothstep(-0.018f, 0.018f, edge - uv.x);
    }
    return image;
}

fragment float4 shade(Vertex vertexIn [[stage_in]],
                      constant Uniforms &u [[buffer(0)]],
                      texture2d<float> field [[texture(0)]],
                      texture2d<float> dye [[texture(1)]],
                      texture2d<float> picture [[texture(2)]],
                      texture2d<float> density [[texture(3)]]) {
    float2 centered = vertexIn.uv - 0.5f;
    float2 uv = float2(dot(centered, u.basis.xy), dot(centered, u.basis.zw)) + 0.5f;
    float4 f = field.sample(linearSampler, uv);
    f.x += 0.5f * u.viewport.y;
    float ink = dye.sample(linearSampler, uv).r;
    float v = f.x / u.viewport.y;
    float x = uv.x * u.viewport.x;
    float travel = u.viewport.z;
    float band = smoothstep(0.016f, 0.245f, min(v, 1.0f - v));
    if (u.optics.x == 2.0f) return refractImage(picture, vertexIn.uv, uv, f, ink, u);
    float3 tint = palette((v - 0.12f) * 1.32f, u);
    float3 bg = float3(0.026f, 0.038f, 0.092f);
    float style = u.motion.x;
    float3 pigment = tint;
    float strength;
    if (style == 0.0f) {
        float stripe = f.x + 0.8f * sin(f.x * 0.31f);
        float lanes = filament(stripe / 4.4f, x, travel)
                    + 0.48f * filament((f.x + 1.5f) / 2.65f, x, travel * 0.8f);
        strength = 0.15f + 0.9f * lanes + 0.06f * sin(v * 33.0f);
    } else if (style == 1.0f) {
        // Pools of pigment with fine folded veins along their edges.
        float n = density.sample(linearSampler, float2(uv.x, v)).r;
        float marbling = 0.5f + 0.5f * sin(14.0f*n + f.x*0.113f);
        float ridge = pow(marbling, 12.0f);
        pigment = mix(palette(v + 0.24f * (n - 0.5f), u), float3(0.86f, 0.98f, 1.0f), 0.35f * ridge);
        strength = 0.09f + 0.81f * smoothstep(0.21f, 0.75f, n) * (0.33f + 0.67f*marbling) + ridge * 0.33f;
    } else if (style == 2.0f) {
        float fold = f.x * 0.091f + 2.7f * sin(f.x*0.038f + (x-travel)*0.009f)
                   + 0.57f * cos(f.x*0.137f - travel*0.014f);
        float sheen = pow(saturate(cos(fold)), 9.0f);
        float weave = 0.045f * sin(fold * 18.0f) * (1.0f - smoothstep(0.04f,0.15f,fwidth(fold)));
        strength = 0.35f + 0.28f * sin(fold) + 0.32f * sheen + weave;
        pigment = mix(tint, float3(1), 0.44f * sheen);
    } else if (style == 3.0f) {
        strength = 0.065f + 0.04f * sin(f.x * 0.069f);
    } else if (style == 4.0f) {
        float n = density.sample(linearSampler, float2(uv.x, v)).r;
        float vapor = smoothstep(0.25f, 0.89f, n);
        strength = vapor * (0.31f + 0.7f*vapor) + 0.24f * pow(max(0.0f, 1.0f - abs(0.62f-n)*12.0f), 3.0f);
        pigment = mix(tint, float3(0.86f,0.93f,1.0f), 0.5f * vapor);
    } else {
        float level = f.x / 9.5f;
        float major = isoline(level / 5.0f, 0.019f);
        float minor = isoline(level, 0.041f);
        strength = 0.07f + 0.09f * fract(floor(level) / 5.0f)
                 + minor * 0.53f + major * 0.54f;
        pigment = mix(tint, float3(0.84f,0.96f,1.0f), 0.32f * major);
    }
    // A soft shoulder preserves color during rapid, overlapping touch samples.
    float glow = ink * 1.2f + 0.08f * f.y;
    glow /= 1.0f + glow * (style == 3.0f ? 2.2f : 0.92f);
    float3 light = pigment * (band * strength) + (tint * 0.75f + 0.25f) * glow;
    float4 color = float4(bg + light * (1.0f - f.w), 1);
    if (u.optics.x == 1.0f) {
        float4 image = refractImage(picture, vertexIn.uv, uv, f, ink, u);
        return image + color * (1.0f - image.a);
    }
    return color;
}

// One particle per thread, with no inter-thread dependencies. A finite lifetime
// redistributes particles that collect in slow regions behind an obstacle.
kernel void moveParticles(texture2d<float, access::read> field [[texture(0)]],
                          constant Uniforms &u [[buffer(0)]],
                          device float4 *state [[buffer(1)]],
                          constant uint2 &params [[buffer(2)]],
                          uint i [[thread_position_in_grid]]) {
    if (i >= params.x) return;
    float id = float(i) + 1.0f;
    bool reset = i >= params.y || u.settings.w != 0.0f;
    if (!reset && u.viewport.w == 0.0f) return;
    float4 old = reset ? float4(0.0f) : state[i];
    float2 uv = old.xy;
    float ttl = old.z - u.viewport.w;
    if (reset || ttl <= 0.0f || any(uv < 0.0f) || any(uv >= 1.0f)) {
        float seed = id + floor(u.viewport.z) * 0.125f;
        uv = float2(hash(seed), hash(seed * 1.97f + 47.31f));
        ttl = 0.5f + 3.25f*hash(seed+2.0f);
    }
    uint2 last = uint2(field.get_width(), field.get_height()) - 1;
    uint2 cell = min(uint2(uv*float2(last+1)), last);
    uint2 lo = max(cell,uint2(1))-1, hi = min(cell+1,last);
    float dx = field.read(uint2(hi.x, cell.y)).x - field.read(uint2(lo.x, cell.y)).x;
    float dy = field.read(uint2(cell.x, hi.y)).x - field.read(uint2(cell.x, lo.y)).x;
    float2 grad = float2(dx,dy) * float2(last+1) / (u.viewport.xy * float2(hi-lo));
    float2 vel = float2(grad.y, -grad.x) * u.settings.x;
    vel *= min(1.0f, 540.0f / max(1.0f, length(vel)));
    uv += vel * u.viewport.w / u.viewport.xy;
    float light = smoothstep(0.0f, 0.32f, ttl);
    state[i] = float4(uv,ttl,light);
}

struct Motepoint {
    float4 position [[position]];
    float size [[point_size]];
    float4 tint;
};

vertex Motepoint pointVertex(uint i [[vertex_id]], constant Uniforms &u [[buffer(0)]],
                             device const float4 *state [[buffer(1)]], constant float &scale [[buffer(2)]],
                             texture2d<float> field [[texture(0)]],
                             texture2d<float> dye [[texture(1)]],
                             texture2d<float> picture [[texture(2)]]) {
    float4 point = state[i];
    float2 pos = (point.x-0.5f)*u.basis.xy + (point.y-0.5f)*u.basis.zw;
    // Resample visibility after integration, including paused layout updates.
    float4 f = field.sample(linearSampler, point.xy, level(0.0f));
    point.w *= 1.0f - f.w;
    if (u.optics.x == 1.0f) {
        f.x += 0.5f * u.viewport.y;
        float ink = dye.sample(linearSampler, point.xy, level(0.0f)).r;
        point.w *= 1.0f - refractImage(picture, pos + 0.5f, point.xy, f, ink, u).a;
    }
    float size = hash(float(i) + 71.0f);
    float3 color = mix(palette(point.y, u), float3(1), size*size*0.45f);
    return { float4(pos * float2(2,-2),0,1), (1.3f + 3.6f * size*size) * scale,
             float4(color,point.w * (0.33f + 0.67f*size)) };
}

fragment float4 pointShade(Motepoint point [[stage_in]], float2 coord [[point_coord]]) {
    float2 d = coord - 0.5f;
    float a = (1.0f - smoothstep(0.03f,0.25f,dot(d,d))) * point.tint.a;
    return float4(point.tint.rgb, a);
}

// One thread per requested point. Read the final stream function, including
// every contour pass, and return a vector in SwiftUI points per second.
kernel void sampleVelocities(texture2d<float> field [[texture(0)]],
                             constant Uniforms &u [[buffer(0)]],
                             device float2 *samples [[buffer(1)]],
                             constant uint &count [[buffer(2)]],
                             uint i [[thread_position_in_grid]]) {
    if (i >= count) return;
    float2 p = samples[i] - 0.5f;
    float2 uv = float2(dot(p, u.basis.xy), dot(p, u.basis.zw)) + 0.5f;
    float2 cell = 1.0f / float2(field.get_width(), field.get_height());
    uv = clamp(uv, 0.5f * cell, 1.0f - 0.5f * cell);
    float2 lo = max(uv - cell, 0.5f * cell);
    float2 hi = min(uv + cell, 1.0f - 0.5f * cell);
    float dx = field.sample(linearSampler, float2(hi.x, uv.y), level(0)).x
             - field.sample(linearSampler, float2(lo.x, uv.y), level(0)).x;
    float dy = field.sample(linearSampler, float2(uv.x, hi.y), level(0)).x
             - field.sample(linearSampler, float2(uv.x, lo.y), level(0)).x;
    float2 gradient = float2(dx, dy) / ((hi - lo) * u.viewport.xy);
    float solid = field.sample(linearSampler, uv, level(0)).w;
    samples[i] = (gradient.y * u.basis.xy - gradient.x * u.basis.zw)
               * (u.settings.x * (1.0f - saturate(solid)));
}
