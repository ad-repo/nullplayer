// seeded_random.h
//
// Phase 17 M0: deterministic PRNG for the dance planner.
// splitmix64 seeds xoshiro128**. No globals, no static state.
#pragma once
#include <stdint.h>

namespace dance {

// Advances *state and returns the next splitmix64 output.
uint64_t SplitMix64Next(uint64_t* state);

class SeededRandom {
public:
    // State = {lo32(a), hi32(a), lo32(b), hi32(b)} from two SplitMix64Next outputs.
    // An all-zero state is replaced by m_s[0] = 1.
    explicit SeededRandom(uint64_t seed);
    static SeededRandom FromState(uint32_t s0, uint32_t s1, uint32_t s2, uint32_t s3);

    uint32_t Next32();   // xoshiro128**
    double   NextUnit(); // Next32() / 2^32, in [0, 1)

private:
    SeededRandom() : m_s{0, 0, 0, 0} {}
    uint32_t m_s[4];
};

} // namespace dance
