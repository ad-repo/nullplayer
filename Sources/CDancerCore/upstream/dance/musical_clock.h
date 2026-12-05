// musical_clock.h
//
// Phase 17 M2: the dance engine's musical clock (spec 8.1) and timing modes (spec 8.2).
// beatPosition is a monotonic beat counter driven by the smoothed tempo and a phase-locked loop on the tracker's
// beatPhase. Pure maths: no D3D, no Win32, no allocation, no exceptions.
//
// Time convention: Update(snap, dt) is called once per frame after tracker.Add(levels, dt), with a
// snapshot that describes "now", the end of the dt interval. After the update, BeatPosition() also
// describes "now": the phase lock compares snap.beatPhase with frac(beat + bpmS/60 * dt), the
// feed-forward position at the end of the frame, so in steady state the clock neither leads nor
// lags by a frame at any frame rate.

#pragma once
#include "dance/content.h"
#include "dance/music.h"

namespace dance {

enum class TimingMode : int { Locked, Soft, Held, FreeRun };

const char* TimingModeName(TimingMode m);   // "locked", "soft", "held", "free-run"

class MusicalClock {
public:
    explicit MusicalClock(const TimingTuning& t = TimingTuning());

    void Reset();                           // beatPosition 0, bpmS 0, mode Held (no tempo yet)
    void Update(const MusicSnapshot& m, float dtSec);

    double     BeatPosition() const { return m_beat; }       // monotonic
    // Low-pass (tau 2 s) of the tracker's tempo in locked/soft; held keeps it; free-run approaches
    // freeRunBpm. Leaving free-run (directly, or through held) or held with no tempo yet for locked/soft
    // snaps it to the tracker's tempo.
    float      SmoothedBpm() const { return (float)m_bpmS; }
    TimingMode Mode() const { return m_mode; }
    float      IntensityFactor() const;     // raw mode value: 1 locked, 0.8 soft, 0.8 held, 0.5 free-run
    // One-pole low-pass (tau 1 s) of IntensityFactor(), starting at the first value after Reset; this is
    // the spec 10.4 modeFactor that M3a uses, so confidence flicker at lockConf cannot step the intensity.
    float      IntensityFactorSmoothed() const;
    float      PllGain() const;             // 2.0 locked, 0.5 soft, 0 held/free-run

private:
    TimingTuning m_tune;
    double m_beat;
    double m_bpmS;
    TimingMode m_mode;
    double m_heldSec;       // continuous time in held
    double m_recoverSec;    // continuous time with confidence >= recoverConf while in free-run
    bool   m_snapPending;   // left free-run, bpmS not yet snapped to the tracker's tempo
    double m_intensityS;    // smoothed IntensityFactor()
    bool   m_intensityInit; // m_intensityS holds a value
};

}  // namespace dance
