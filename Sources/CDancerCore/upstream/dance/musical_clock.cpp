// musical_clock.cpp - see musical_clock.h

#include "dance/musical_clock.h"
#include "dance/frame.h"
#include <cmath>

namespace dance {

static const double kTempoTau = 2.0;     // seconds, for the bpm low-pass and the free-run approach
static const double kIntensityTau = 1.0; // seconds, for IntensityFactorSmoothed

// SURI (spike): tempo memory. In held, a tracker tempo that matches the remembered tempo or one of its musical
// ratios (the tracker's usual confusions on dense music: 1/2, 2/3, 3/4, 4/3, 3/2, 2) is evidence that the music
// has not changed, so it does not count toward free-run.
static const double kAgreeTol = 0.04;
static bool TempoAgrees(double bpm, double remembered) {
    if (!(bpm > 0.0) || !(remembered > 0.0)) return false;
    static const double kRatios[] = { 1.0, 0.5, 2.0, 2.0 / 3.0, 1.5, 0.75, 4.0 / 3.0 };
    for (double r : kRatios)
        if (std::fabs(bpm / (remembered * r) - 1.0) <= kAgreeTol) return true;
    return false;
}

const char* TimingModeName(TimingMode m) {
    switch (m) {
        case TimingMode::Locked:  return "locked";
        case TimingMode::Soft:    return "soft";
        case TimingMode::Held:    return "held";
        case TimingMode::FreeRun: return "free-run";
    }
    return "held";
}

MusicalClock::MusicalClock(const TimingTuning& t) : m_tune(t) { Reset(); }

void MusicalClock::Reset() {
    m_beat = 0.0;
    m_bpmS = 0.0;
    m_mode = TimingMode::Held;
    m_heldSec = 0.0;
    m_recoverSec = 0.0;
    m_snapPending = false;
    m_intensityS = 0.0;
    m_intensityInit = false;
}

float MusicalClock::IntensityFactor() const {
    switch (m_mode) {
        case TimingMode::Locked:  return 1.0f;
        case TimingMode::Soft:    return 0.8f;
        case TimingMode::Held:    return 0.8f;
        case TimingMode::FreeRun: return 0.5f;
    }
    return 0.8f;
}

float MusicalClock::IntensityFactorSmoothed() const {
    return m_intensityInit ? (float)m_intensityS : IntensityFactor();
}

float MusicalClock::PllGain() const {
    switch (m_mode) {
        case TimingMode::Locked: return 2.0f;
        case TimingMode::Soft:   return 0.5f;
        default:                 return 0.0f;
    }
}

void MusicalClock::Update(const MusicSnapshot& m, float dtSec) {
    // Input guards (spec 13.1).
    double dt = (double)SanitizeDt(dtSec);

    double bpm = (double)m.bpm;
    if (!std::isfinite(bpm) || bpm <= 0.0 || bpm > 300.0) bpm = 0.0;

    double conf = (double)m.confidence;
    if (!std::isfinite(conf)) conf = 0.0;
    if (conf < 0.0) conf = 0.0;
    if (conf > 1.0) conf = 1.0;
    if (m.silent) conf = 0.0;

    bool phaseOk = std::isfinite(m.beatPhase) && m.beatPhase >= 0.0f && m.beatPhase <= 1.0f;

    // Timing mode (spec 8.2).
    const TimingMode prevMode = m_mode;
    if (m_mode == TimingMode::FreeRun) {
        if (conf >= m_tune.recoverConf) m_recoverSec += dt; else m_recoverSec = 0.0;
        if (m_recoverSec >= m_tune.recoverSec) {
            m_recoverSec = 0.0;
            m_heldSec = 0.0;
            m_mode = conf >= m_tune.lockConf ? TimingMode::Locked
                   : conf >= m_tune.softConf ? TimingMode::Soft : TimingMode::Held;
            // bpmS is still the synthetic free-run tempo until the first locked/soft frame with a valid
            // tempo snaps it. A profile with recoverConf < softConf can recover into held first.
            m_snapPending = true;
        }
    } else {
        if (conf >= m_tune.lockConf) { m_mode = TimingMode::Locked; m_heldSec = 0.0; }
        else if (conf >= m_tune.softConf) { m_mode = TimingMode::Soft; m_heldSec = 0.0; }
        else {
            m_mode = TimingMode::Held;
            // SURI (spike): tempo memory - only time without an agreeing tempo counts toward free-run
            if (m.silent || !TempoAgrees(bpm, m_bpmS)) m_heldSec += dt;   // silence never agrees
            if (m_heldSec >= m_tune.freeRunAfterSec) { m_mode = TimingMode::FreeRun; m_recoverSec = 0.0; }
        }
    }

    // Smoothed intensity factor (spec 10.4 modeFactor): starts at the first value, then tau 1 s.
    const double raw = (double)IntensityFactor();
    if (!m_intensityInit) { m_intensityS = raw; m_intensityInit = true; }
    else m_intensityS += (raw - m_intensityS) * (1.0 - std::exp(-dt / kIntensityTau));

    // Smoothed tempo (spec 8.1).
    double alpha = 1.0 - std::exp(-dt / kTempoTau);
    if (m_mode == TimingMode::Locked || m_mode == TimingMode::Soft) {
        // Leaving free-run (or held with no tempo yet) takes the tracker's tempo at once: the
        // synthetic free-run tempo must not ramp back over seconds.
        // The same holds after free-run -> held (held kept the free-run tempo), and m_snapPending stays
        // set until the snap happens, so a first locked/soft frame without a valid tempo does not lose it.
        const bool recovering = prevMode == TimingMode::FreeRun || m_snapPending ||
                                (prevMode == TimingMode::Held && m_bpmS <= 0.0);
        if (bpm > 0.0) {
            if (m_bpmS <= 0.0 || recovering) { m_bpmS = bpm; m_snapPending = false; }
            else m_bpmS += (bpm - m_bpmS) * alpha;
        }
    } else if (m_mode == TimingMode::FreeRun) {
        m_bpmS += (m_tune.freeRunBpm - m_bpmS) * alpha;
    }

    // Advance: feed-forward plus phase lock, never slower than a quarter of the feed-forward.
    if (m_bpmS > 0.0) {
        // The snapshot's phase describes "now" (the end of this frame), so it is compared with the
        // feed-forward position at the end of the frame, not with the position at its start.
        double rate = m_bpmS / 60.0;
        double inc = rate * dt;
        double gain = (double)PllGain();
        if (gain > 0.0 && phaseOk) {
            double ahead = m_beat + inc;
            double err = (double)m.beatPhase - (ahead - std::floor(ahead));
            err -= std::floor(err + 0.5);                 // wrap into [-0.5, 0.5)
            inc += gain * err * dt;
        }
        double floorInc = 0.25 * rate * dt;
        if (!(inc >= floorInc)) inc = floorInc;
        m_beat += inc;
    }
}

}  // namespace dance
