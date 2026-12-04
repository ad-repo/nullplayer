// seeded_random.cpp
#include "dance/seeded_random.h"

namespace dance {

uint64_t SplitMix64Next(uint64_t* state)
{
    uint64_t z = (*state += 0x9E3779B97F4A7C15ull);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
}

static inline uint32_t Rotl32(uint32_t x, int k)
{
    return (x << k) | (x >> (32 - k));
}

SeededRandom::SeededRandom(uint64_t seed)
{
    uint64_t st = seed;
    const uint64_t a = SplitMix64Next(&st);
    const uint64_t b = SplitMix64Next(&st);
    m_s[0] = (uint32_t)(a & 0xFFFFFFFFu);
    m_s[1] = (uint32_t)(a >> 32);
    m_s[2] = (uint32_t)(b & 0xFFFFFFFFu);
    m_s[3] = (uint32_t)(b >> 32);
    if ((m_s[0] | m_s[1] | m_s[2] | m_s[3]) == 0)
        m_s[0] = 1;
}

SeededRandom SeededRandom::FromState(uint32_t s0, uint32_t s1, uint32_t s2, uint32_t s3)
{
    SeededRandom r;
    r.m_s[0] = s0;
    r.m_s[1] = s1;
    r.m_s[2] = s2;
    r.m_s[3] = s3;
    return r;
}

uint32_t SeededRandom::Next32()
{
    const uint32_t result = Rotl32(m_s[1] * 5u, 7) * 9u;
    const uint32_t t = m_s[1] << 9;
    m_s[2] ^= m_s[0];
    m_s[3] ^= m_s[1];
    m_s[1] ^= m_s[2];
    m_s[0] ^= m_s[3];
    m_s[2] ^= t;
    m_s[3] = Rotl32(m_s[3], 11);
    return result;
}

double SeededRandom::NextUnit()
{
    return Next32() / 4294967296.0;
}

} // namespace dance
