#pragma once

// NullPlayer: FunkyFX's FyrewurX APE ("FunkyFX FyrewurX v1"), ported onto libavs's effect
// framework from Jimmy Cassis's BSD-3 reimplementation in foo_vis_avs (r_fyrewurx.cpp,
// issue #974). Win32 timing and the config dialog are replaced; the behaviour is unchanged.
// Random draws use the APE's own LCG (e_fyrewurx.cpp), not libc rand(): the APE's bursts
// follow its sequence, and libc rand() is process-wide and differs between platforms.

#include "vis_avs/effect.h"
#include "vis_avs/effect_info.h"

#include <cstdint>

struct FyrewurX_Config : public Effect_Config {
    uint64_t color = 0x285080;
};

struct FyrewurX_Info : public Effect_Info {
    static constexpr char const* group = "Render";
    static constexpr char const* name = "FyrewurX";
    static constexpr char const* help =
        "On beats, fires bursts of particles from a random spot, sized by how much\n"
        "the low end of the spectrum rose.";
    static constexpr int32_t legacy_id = -1;
    static constexpr char const* legacy_ape_id = "FunkyFX FyrewurX v1";

    static constexpr uint32_t num_parameters = 1;
    static constexpr Parameter parameters[num_parameters] = {
        P_COLOR(offsetof(FyrewurX_Config, color), "Color"),
    };

    EFFECT_INFO_GETTERS;
};

namespace fyrewurx {

constexpr int NUM_PARTICLES = 1000;
constexpr int NUM_BINS = 576;

// Per-bin spectrum peaks for both channels, falling off over time.
struct SpectrumTracker {
    uint32_t level[2][NUM_BINS] = {};
    uint32_t previous[2][NUM_BINS] = {};
    uint32_t last_time = 0;
    void update(const char visdata[2][2][NUM_BINS]);
};

// Positions and velocities are 24.8 fixed point; `age` and `life` are in milliseconds.
struct Particle {
    int next;
    int prev;
    int x;
    int y;
    int vx;
    int vy;
    uint32_t age;
    uint32_t life;
    uint8_t r;
    uint8_t g;
    uint8_t b;
};

// Live particles in a list, newest first, dead ones recycled LIFO. The order matters
// because each live particle draws from the random sequence every frame.
struct ParticlePool {
    Particle particles[NUM_PARTICLES];
    int active = -1;
    int free = -1;
    uint32_t last_time = 0;
    ParticlePool();
    Particle* spawn();
    void release(int i);
    void update();
    void draw(uint32_t* framebuffer, uint32_t w, uint32_t h) const;
};

}  // namespace fyrewurx

class E_FyrewurX : public Configurable_Effect<FyrewurX_Info, FyrewurX_Config> {
   public:
    E_FyrewurX(AVS_Instance* avs);
    virtual ~E_FyrewurX() = default;
    virtual int render(char visdata[2][2][fyrewurx::NUM_BINS],
                       int is_beat,
                       int* framebuffer,
                       int* fbout,
                       int w,
                       int h);
    virtual void load_legacy(unsigned char* data, int len);
    virtual int save_legacy(unsigned char* data);
    virtual E_FyrewurX* clone() { return new E_FyrewurX(*this); }

   private:
    float rise(int ch) const;
    float strength() const;
    void emit(float strength, uint32_t w, uint32_t h);
    void fire(uint32_t w, uint32_t h);

    fyrewurx::SpectrumTracker spectrum;
    fyrewurx::ParticlePool pool;
    uint32_t last_burst = 0;
};
