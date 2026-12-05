// beat_tracker.h
//
// Phase 17 M2: beat tracker for the dance engine (spec section 11), re-implemented from the
// phase 16 tracker. Turns MilkDrop's per-frame bass/mid/treb levels into tempo (BPM folded into
// 70..180), confidence (0..1), energy, a silence flag, a "drop" level and the beat phase.
// All buffers are fixed-size members: no heap use, no exceptions, no file access.

#pragma once

#include "dance/music.h"

namespace dance {

class BeatTracker {
public:
    // Raw band levels (imm, not *_rel) of any scale: the tracker is scale-invariant.
    // dtSec is the frame time; it may vary per call. NaN / Inf / negative inputs are ignored or clamped.
    void Add(float bass, float mid, float treb, float dtSec);
    // The snapshot describes "now": beatPhase = frac((t_now - t_phase0) / period), where t_now is the
    // whole grid ticks plus the sub-tick residual of the time added so far (m_acc), so it is exact to
    // < 1 tick, and t_phase0 is the beat anchor found by period folding (see UpdatePhase).
    // beatPhase is shifted by latencyMs * bpm / 60000 and wrapped to [0,1).
    // (Deferred m-3: the shift uses the raw tracker bpm, not the clock's smoothed bpmS of spec 11.)
    MusicSnapshot Snapshot(float latencyMs) const;
    void Reset();

    static const int kRate    = 100;   // onset grid, samples per second
    static const int kRingLen = 800;   // 8 s
    static const int kMinLag  = 20;    // 300 BPM
    static const int kMaxLag  = 172;   // ~35 BPM
    static const int kPhaseBins = 32;  // period folding resolution (1/32 beat)

private:
    friend struct BeatTrackerTestAccess;   // tests read the onset ring
    void Tick(float frac, bool rebase);   // frac: sub-tick start of new levels (see Add); rebase: no onset (hitch)
    void UpdateTempo();
    void AcceptTempo(float bpm);
    void UpdatePhase();

    // inputs held between frames (zero-order hold onto the 100 Hz grid)
    float m_in[3] = {0, 0, 0};
    float m_prevLog[3] = {0, 0, 0};
    double m_acc = 0.0;
    bool  m_started = false;

    // onset ring
    float m_ring[kRingLen] = {};
    int   m_head = 0;                 // next write index
    int   m_count = 0;                // valid samples, <= kRingLen
    long  m_tick = 0;                 // absolute grid tick
    float m_carry = 0.f;              // onset share placed on the next tick (sub-tick placement)
    float m_frameTicks = 1.f;         // smoothed frame duration in ticks (lag-score smoothing width)
    float m_work[kRingLen] = {};      // linearised, mean-removed copy used by UpdateTempo

    // beat phase by period folding (refreshed with the tempo)
    double m_phase0 = 0.0;            // tick time of a beat (the anchor), kept within the last period
    bool   m_phaseValid = false;
    float  m_phaseBpm = 0.f;          // the tempo the anchor was last updated at

    // tempo result (refreshed every 25 ticks)
    float m_bpm = 0.f, m_conf = 0.f;
    float m_candBpm = 0.f;            // octave guard: a pending 2x / 0.5x tempo
    float m_candSec = 0.f;            // how long it has persisted

    // loudness, energy, silence, drop
    float m_loud = 0.f;               // tau 1 s
    float m_peak30 = 0.f;             // rises at once, decays with tau 30 s
    float m_fast = 0.f;               // tau 0.05 s (silence)
    float m_ref = 0.f;                // slow peak tracker of m_fast (reference level)
    float m_floor = 0.f;              // fast-falling, slow-rising minimum of m_fast
    float m_quietSec = 0.f;
    float m_quietLoudSec = 0.f;       // drop: how long m_loud has been under 0.5x the level before it
    float m_quietMin = 0.f;           // drop: the lowest m_loud of that quiet part
    float m_fullLevel = 0.f;          // drop: m_peak30 when that quiet part began
    float m_armedSec = -1.f;          // drop: seconds since a quiet part of 2 s+ ended (-1 = none)
    float m_dropSec = 0.f;
    bool  m_silent = true;            // no history yet reads as silence
    bool  m_drop = false;
};

}  // namespace dance
