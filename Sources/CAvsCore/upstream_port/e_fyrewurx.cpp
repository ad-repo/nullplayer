/*
  Copyright (c) 2026 Jimmy Cassis

  Redistribution and use in source and binary forms, with or without
  modification, are permitted provided that the following conditions are met:

  1. Redistributions of source code must retain the above copyright notice,
     this list of conditions and the following disclaimer.

  2. Redistributions in binary form must reproduce the above copyright notice,
     this list of conditions and the following disclaimer in the documentation
     and/or other materials provided with the distribution.

  3. Neither the name of the copyright holder nor the names of its
     contributors may be used to endorse or promote products derived from
     this software without specific prior written permission.

  THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
  AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
  IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
  DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
  FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
  DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
  SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
  CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
  OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
  OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
*/

// NullPlayer: ported from foo_vis_avs's r_fyrewurx.cpp (see e_fyrewurx.h). Changes:
// libavs's effect class, `timer_ms` for `timeGetTime`, the component's enabled flag for the
// APE's, a thread-local random state, and no Win32 dialog.

#include "e_fyrewurx.h"

#include "platform.h"

#include <cmath>
#include <cstring>

constexpr Parameter FyrewurX_Info::parameters[];

namespace fyrewurx {

constexpr int NUM_ANGLES = 2048;

// Settings the APE hard-codes when it creates its emitter, analyzer and particle pool.
constexpr int SENSITIVITY = 100;
constexpr uint32_t PARTICLE_SIZE = 3;
constexpr int BURST_SCALE = 100;
constexpr int MAX_BURST = 300;
constexpr int SPEED = 18;
constexpr uint32_t LIFETIME_MS = 1000;
constexpr uint32_t LIFETIME_RANGE_MS = 500;
constexpr uint32_t PEAK_SCALE = 100;
constexpr uint32_t PEAK_FALLOFF = 10;
constexpr uint32_t BURST_INTERVAL_MS = 100;
constexpr uint32_t MAX_BURST_CREDIT_MS = 2000;

// The APE links the single-threaded CRT, so every instance shares one `rand()` seeded with
// 1. Thread-local keeps that within a render thread without a race between AVS engines.
thread_local uint32_t rand_seed = 1;

static int crt_rand() {
    rand_seed = rand_seed * 214013 + 2531011;
    return static_cast<int>((rand_seed >> 16) & 0x7fff);
}

// Wraps like the APE's 32-bit `timeGetTime`.
static uint32_t now_ms() { return static_cast<uint32_t>(timer_ms()); }

// Direction table in 1/128 units: angle = i * 2 * 3.1412789821624756f / 2048 (the APE's
// slightly short pi), values truncated like `__ftol`.
struct DirectionTable {
    int sin[NUM_ANGLES];
    int cos[NUM_ANGLES];
    DirectionTable() {
        for (int i = 0; i < NUM_ANGLES; i++) {
            const double angle =
                static_cast<double>(i * 2) * 3.1412789821624756f * (1.0f / 2048.0f);
            sin[i] = static_cast<int>(::sin(angle) * 128.0);
            cos[i] = static_cast<int>(::cos(angle) * 128.0);
        }
    }
};

static const DirectionTable& directions() {
    static const DirectionTable table;
    return table;
}

struct SpectrumTables {
    uint32_t weight[NUM_BINS];
    uint8_t curve[256];
    SpectrumTables() {
        // i * ln(i + 1), truncated and stored in a byte: the values wrap above i = 61, as
        // in the APE.
        for (int i = 0; i < 256; i++) {
            curve[i] = static_cast<uint8_t>(static_cast<int64_t>(i * log(i + 1.0)));
        }
        for (int i = 0; i < NUM_BINS; i++) {
            weight[i] = static_cast<uint32_t>(sqrt(static_cast<double>(i))
                                              * static_cast<double>((PEAK_SCALE + 1) << 8));
        }
    }
};

static const SpectrumTables& spectrum_tables() {
    static const SpectrumTables tables;
    return tables;
}

void SpectrumTracker::update(const char visdata[2][2][NUM_BINS]) {
    memcpy(previous, level, sizeof(level));

    const uint32_t now = now_ms();
    if (!last_time) {
        last_time = now;
    }
    const uint32_t falloff = (now - last_time) * PEAK_FALLOFF * 40 / 1000;
    for (int ch = 0; ch < 2; ch++) {
        for (int i = 0; i < NUM_BINS; i++) {
            level[ch][i] = level[ch][i] < falloff ? 0 : level[ch][i] - falloff;
        }
    }
    last_time += falloff * 1000 / (PEAK_FALLOFF * 40);

    const SpectrumTables& t = spectrum_tables();
    for (int i = 0; i < NUM_BINS; i++) {
        for (int ch = 0; ch < 2; ch++) {
            uint32_t value = t.curve[static_cast<uint8_t>(visdata[0][ch][i])] * t.weight[i] >> 8;
            if (value > 0xff00) {
                value = 0xff00;
            }
            if (value > level[ch][i]) {
                level[ch][i] = value;
            }
        }
    }
}

ParticlePool::ParticlePool() {
    for (int i = 0; i < NUM_PARTICLES; i++) {
        particles[i].next = free;
        free = i;
    }
}

Particle* ParticlePool::spawn() {
    if (free < 0) {
        return nullptr;
    }
    const int i = free;
    Particle& p = particles[i];
    free = p.next;
    p.next = active;
    p.prev = -1;
    if (active >= 0) {
        particles[active].prev = i;
    }
    active = i;
    return &p;
}

void ParticlePool::release(int i) {
    Particle& p = particles[i];
    if (p.prev < 0) {
        active = p.next;
    } else {
        particles[p.prev].next = p.next;
    }
    if (p.next >= 0) {
        particles[p.next].prev = p.prev;
    }
    p.next = free;
    free = i;
}

// Moves the particles and adds a random +-0.5 pixel jitter. The APE passes a damping
// factor of 0.99, which its `< 0.99` check never applies, and its particles never
// accelerate.
void ParticlePool::update() {
    const uint32_t now = now_ms();
    if (!last_time) {
        last_time = now;
    }
    const uint32_t elapsed = now - last_time;
    const float seconds = static_cast<float>(static_cast<double>(elapsed) * 0.001f);
    last_time = now;
    for (int i = active; i >= 0;) {
        Particle& p = particles[i];
        const int next = p.next;
        // A particle that has outlived its life is released without moving: after a long gap
        // (the component was disabled, so `last_time` is stale) its displacement can exceed
        // `int`. Its jitter draws still happen so the random sequence matches the APE's.
        if (elapsed < p.life - p.age) {
            p.x += static_cast<int>(static_cast<double>(p.vx) * seconds);
            p.y += static_cast<int>(static_cast<double>(p.vy) * seconds);
        }
        p.x += (crt_rand() % 3 - 1) * 128;
        p.y += (crt_rand() % 3 - 1) * 128;
        p.age += elapsed;
        if (p.age >= p.life) {
            release(i);
        }
        i = next;
    }
}

// Draws each particle as a PARTICLE_SIZE square (clipped one short of the right and bottom
// edges), added with saturation and fading out over its life.
void ParticlePool::draw(uint32_t* framebuffer, uint32_t w, uint32_t h) const {
    for (int i = active; i >= 0; i = particles[i].next) {
        const Particle& p = particles[i];
        if (!p.life) {
            continue;
        }
        const uint32_t px = static_cast<uint32_t>(p.x) >> 8;
        const uint32_t py = static_cast<uint32_t>(p.y) >> 8;
        uint32_t faded = p.age * 255 / p.life;
        if (faded > 255) {
            faded = 255;
        }
        const uint32_t intensity = 255 - faded;
        if (px >= w || py >= h || !intensity) {
            continue;
        }
        const uint32_t x2 = umin(PARTICLE_SIZE + px, w - 1);
        const uint32_t y2 = umin(PARTICLE_SIZE + py, h - 1);
        const uint32_t add_b = p.b * intensity >> 8;
        const uint32_t add_g = p.g * intensity >> 8;
        const uint32_t add_r = p.r * intensity >> 8;
        for (uint32_t y = py; y < y2; y++) {
            uint32_t* row = framebuffer + y * w;
            for (uint32_t x = px; x < x2; x++) {
                const uint32_t c = row[x];
                const uint32_t b = umin((c & 0xff) + add_b, 0xff);
                const uint32_t g = umin(((c >> 8) & 0xff) + add_g, 0xff);
                const uint32_t r = umin(((c >> 16) & 0xff) + add_r, 0xff);
                row[x] = (c & 0xff000000) | (r << 16) | (g << 8) | b;
            }
        }
    }
}

}  // namespace fyrewurx

using namespace fyrewurx;

E_FyrewurX::E_FyrewurX(AVS_Instance* avs) : Configurable_Effect(avs) {
    // Sequence alignment: the APE draws once when it creates its emitter, so this draw keeps
    // every later random value in step with the APE's.
    crt_rand();
}

// The low spectrum bins whose rise sets a burst's strength: the APE's hard-coded range.
constexpr int SPECTRUM_LOW = 0;
constexpr int SPECTRUM_HIGH = 100;

// How much the channel's peaks in the low spectrum rose relative to the previous frame.
float E_FyrewurX::rise(int ch) const {
    int current = 0;
    int previous = 0;
    for (int i = SPECTRUM_LOW; i <= SPECTRUM_HIGH; i++) {
        current += static_cast<int>(spectrum.level[ch][i]);
        previous += static_cast<int>(spectrum.previous[ch][i]);
    }
    double ratio = static_cast<double>(current - (SPECTRUM_HIGH - SPECTRUM_LOW) * 0xe00)
                   / (previous ? previous : 1);
    if (ratio < 0.0) {
        ratio = 0.0;
    }
    return static_cast<float>(SENSITIVITY * ratio * 0.0078125f);
}

// Both channels' rise, summed; below 0.5 is a quiet frame.
float E_FyrewurX::strength() const {
    return static_cast<float>(static_cast<double>(rise(0)) + rise(1));
}

// Spawns one burst at a random spot. Callers have checked the strength and the rate limit.
void E_FyrewurX::emit(float strength, uint32_t w, uint32_t h) {
    const int x = static_cast<int>(static_cast<uint32_t>(crt_rand()) % w << 8);
    const int y = static_cast<int>(static_cast<uint32_t>(crt_rand()) % h << 8);
    int count = static_cast<int>(static_cast<double>(BURST_SCALE) * strength);
    if (count == 0) {
        count = 1;
    } else if (count > MAX_BURST) {
        count = MAX_BURST;
    }

    const DirectionTable& dir = directions();
    const uint32_t color = static_cast<uint32_t>(this->config.color);
    for (int n = 0; n < count; n++) {
        Particle* p = pool.spawn();
        if (!p) {
            return;
        }
        const int angle = crt_rand() & (NUM_ANGLES - 1);
        const int speed = crt_rand() % (SPEED * 20);
        p->x = x;
        p->y = y;
        p->vx = dir.sin[angle] * speed;
        p->vy = dir.cos[angle] * speed;
        p->r = static_cast<uint8_t>(color >> 16);
        p->g = static_cast<uint8_t>(color >> 8);
        p->b = static_cast<uint8_t>(color);
        p->age = 0;
        const int life = static_cast<int>(LIFETIME_MS)
                         + static_cast<int>(static_cast<uint32_t>(crt_rand())
                                                % LIFETIME_RANGE_MS
                                            - LIFETIME_RANGE_MS / 2);
        p->life = static_cast<uint32_t>(life < 1 ? 1 : life);
    }
}

// Bursts are rate limited to one per 100 ms, with up to 2 seconds of unused time saved up.
// A burst spends its credit even when the pool is full and it spawns nothing.
void E_FyrewurX::fire(uint32_t w, uint32_t h) {
    const uint32_t now = now_ms();
    if (now - last_burst > MAX_BURST_CREDIT_MS) {
        last_burst = now - MAX_BURST_CREDIT_MS;
    }
    if (now - last_burst < BURST_INTERVAL_MS) {
        return;
    }
    const float amount = strength();
    if (amount < 0.5f) {
        return;
    }
    emit(amount, w, h);
    last_burst += BURST_INTERVAL_MS;
}

// Like the APE, the 0x80000000 "no render" flag in `is_beat` is not masked: it counts as a
// beat.
int E_FyrewurX::render(char visdata[2][2][NUM_BINS],
                       int is_beat,
                       int* framebuffer,
                       int* fbout,
                       int w,
                       int h) {
    (void)fbout;
    // A zero-size frame has nowhere to burst, and `%` by the size would divide by zero.
    if (!this->enabled || w <= 0 || h <= 0) {
        return 0;
    }
    spectrum.update(visdata);
    pool.update();
    if (is_beat) {
        fire(static_cast<uint32_t>(w), static_cast<uint32_t>(h));
    }
    pool.draw(reinterpret_cast<uint32_t*>(framebuffer),
              static_cast<uint32_t>(w),
              static_cast<uint32_t>(h));
    return 0;
}

// The APE's 8-byte record: its enabled flag, then the colour.
void E_FyrewurX::load_legacy(unsigned char* data, int len) {
    int32_t enabled = 1;
    uint32_t color = static_cast<uint32_t>(FyrewurX_Config().color);
    if (len >= 4) {
        memcpy(&enabled, data, 4);
    }
    if (len >= 8) {
        memcpy(&color, data + 4, 4);
    }
    this->enabled = enabled != 0;
    this->config.color = color;
}

int E_FyrewurX::save_legacy(unsigned char* data) {
    const int32_t enabled = this->enabled ? 1 : 0;
    const uint32_t color = static_cast<uint32_t>(this->config.color);
    memcpy(data, &enabled, 4);
    memcpy(data + 4, &color, 4);
    return 8;
}

Effect_Info* create_FyrewurX_Info() { return new FyrewurX_Info(); }
Effect* create_FyrewurX(AVS_Instance* avs) { return new E_FyrewurX(avs); }
void set_FyrewurX_desc(char* desc) { E_FyrewurX::set_desc(desc); }
