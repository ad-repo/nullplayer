// beat_tracker.cpp - see beat_tracker.h
//
// Phase 17 M2 (ported from phase 16): pipeline per 100 Hz grid tick (frames are resampled onto the grid by holding the last
// band values):
//   onset   = 2*d(log bass) + d(log mid) + d(log treb), positive parts only
//   tempo   = normalised autocorrelation of the last 8 s of onsets, every 0.25 s; the score of a
//             lag also counts its double (so the beat beats the half-beat), weighted by a broad
//             prior around 120 BPM; the winner is folded by octaves into 70..180 BPM. Two measures
//             keep the frame grid from biasing the lag choice: an onset is placed between two ticks
//             by the time its frame started (sub-tick placement), and the lags are scored on r
//             smoothed by a triangle about one frame wide (a beat that is not a whole number of
//             frames smears over neighbouring lags; one that is would otherwise win on sharpness)
//             Known limits (M4): 170-175 BPM with strong off-beats reads 2/3 of the tempo (above every
//             style range); kick + triplet hats at 70 BPM reads ~1.5x at 30 fps (fine at 60 fps).
//   phase   = period folding: at every tempo refresh the 8 s onset ring is folded at the current
//             beat period into 32 phase bins (recent samples weigh more); the strongest bin, refined
//             by the onset-weighted circular mean of the samples within +-3.5 bins of it, gives the
//             beat anchor, which is smoothed over refreshes (tau ~0.7 s) and re-taken at once when
//             the tempo moves by more than 5 %. Off-beat onsets fold into their own bin half a beat
//             away and cannot pull the anchor while the kick bin is the strongest.
//   silence = fast energy (tau 50 ms) under max(1.5x noise floor, 3% of the long-term reference
//             level) for >= 1.5 s. The reference is a slow peak tracker (decay tau 60 s); the
//             floor is a fast-falling, slow-rising minimum limited to 5% of the reference, so
//             a steady signal is never silent by design, whatever its absolute level. Until the
//             tracker has 1.5 s of history it reports silent (a fresh start is not music yet).
//   Scale: the input is raw imm of arbitrary scale. There are no absolute level constants
//   except a digital-zero epsilon; everything is relative to the reference level.
//   drop    = the loudness (tau 1 s) returns to 0.7x the level before a quiet part (under 0.5x for >= 2 s at a
//             stretch, down to 0.35x at least once), at most 16 s after it ended (a build-up may come between);
//             the flag stays up for 1 s.

#include "dance/beat_tracker.h"
#include "dance/frame.h"
#include <math.h>

namespace dance {

namespace {
const float kDt = 1.0f / BeatTracker::kRate;
const float kZero = 1e-6f;                // digital zero
const int   kMinHistory = 200;            // 2 s
const int   kMinJudgeTicks = 150;         // 1.5 s: silent until the tracker has this much history
const int   kTempoEvery = 25;             // ticks between autocorrelation runs
const int   kCorrLen = 2 * BeatTracker::kMaxLag + 2;
const int   kMaxSmooth = 4;               // half-width cap (ticks) of the lag-score smoothing
const int   kCorrLo = BeatTracker::kMinLag - 1 - kMaxSmooth;   // r[] is computed on [kCorrLo, kCorrHi]
const int   kCorrHi = kCorrLen + kMaxSmooth;
const float kFrameAlpha = 0.05f;          // per-frame smoothing of the frame duration

float Alpha(float tau) { return 1.0f - expf(-kDt / tau); }
float Pos(float x) { return x > 0.f ? x : 0.f; }
}

void BeatTracker::Reset() {
    *this = BeatTracker();
}

void BeatTracker::Add(float bass, float mid, float treb, float dtSec) {
    const bool hitch = dtSec > kMaxFrameDt;     // a hitch frame (also +inf); NaN and negative fail this test
    dtSec = SanitizeDt(dtSec);                  // spec 13.1: bad -> 0, long -> 0.25 s
    if (dtSec <= 0.f) return;
    m_in[0] = Pos(bass); m_in[1] = Pos(mid); m_in[2] = Pos(treb);
    for (int i = 0; i < 3; i++) if (!(m_in[i] < 1e30f)) m_in[i] = 0.f;   // inf / NaN

    if (!m_started) {
        m_started = true;
        float e = m_in[0] + m_in[1] + m_in[2];
        // the silence tracker starts from zero so a single first (click) sample cannot inflate
        // the reference level
        // loudness (and so its 30 s peak) climbs from zero: a first click sample must not set a
        // peak that the steady level then never reaches
        m_fast = m_ref = m_floor = 0.f;
        float eps = 0.02f * e / 3.0f + kZero;
        for (int i = 0; i < 3; i++) m_prevLog[i] = logf(m_in[i] + eps);
    }

    if (!hitch) m_frameTicks += (dtSec * kRate - m_frameTicks) * kFrameAlpha;   // a hitch is not a frame duration
    // The new levels start m_acc into the current tick interval; the first tick that sees them places
    // the onset by that fraction (the rest of it goes to the next tick), so an onset's position in the
    // ring keeps its sub-tick time instead of snapping to the next tick.
    float frac = (float)(m_acc * kRate);
    if (!(frac > 0.f)) frac = 0.f;
    if (frac > 1.f) frac = 1.f;
    m_acc += dtSec;
    while (m_acc >= (double)kDt) {
        m_acc -= (double)kDt;
        Tick(frac, hitch);
        frac = 0.f;
    }
}

void BeatTracker::Tick(float frac, bool rebase) {
    // --- onset ---
    float onset = 0.f;
    static const float kW[3] = { 2.f, 1.f, 1.f };
    const float eps = 0.02f * m_ref / 3.0f + kZero;   // log floor relative to the level
    for (int i = 0; i < 3; i++) {
        float l = logf(m_in[i] + eps);
        onset += kW[i] * Pos(l - m_prevLog[i]);
        m_prevLog[i] = l;
    }
    // A hitch frame: the levels after it are not a step that happened inside it, so the call adds no onset; the log
    // levels above are re-based to the current input instead (ruling 19).
    if (rebase) onset = 0.f;
    // sub-tick placement: an onset whose levels began 'frac' of a tick before the previous tick ended
    // sits at (this tick + frac); split it linearly between this tick and the next (a whole tick of
    // delay, as for an onset that starts exactly on a tick)
    m_ring[m_head] = m_carry + (1.f - frac) * onset;
    m_carry = frac * onset;
    m_head = (m_head + 1) % kRingLen;
    if (m_count < kRingLen) m_count++;

    m_tick++;

    // --- loudness, silence ---
    float e = m_in[0] + m_in[1] + m_in[2];
    m_loud += (e - m_loud) * Alpha(1.0f);
    m_peak30 *= 1.0f - Alpha(30.0f);
    if (m_loud > m_peak30) m_peak30 = m_loud;
    m_fast += (e - m_fast) * Alpha(0.05f);
    m_ref *= 1.0f - Alpha(60.0f);
    if (m_fast > m_ref) m_ref = m_fast;
    if (m_fast < m_floor) m_floor = m_fast;
    else m_floor += (m_fast - m_floor) * Alpha(120.0f);
    float fl = m_floor < 0.05f * m_ref ? m_floor : 0.05f * m_ref;
    float thr = 1.5f * fl;
    if (thr < 0.03f * m_ref) thr = 0.03f * m_ref;
    if (thr < kZero) thr = kZero;
    if (m_fast <= thr) m_quietSec += kDt; else m_quietSec = 0.f;
    // no history yet counts as silence; 1.499 because the float sum of 150 ticks is just under 1.5
    m_silent = m_tick < kMinJudgeTicks || m_quietSec >= 1.499f;

    // --- drop ---
    // user 2026-11-28: the quiet part is judged on the 1 s loudness against the level before it (the 30 s peak when
    // it began), not on the 0.25 s energy against its own 4 s mean - in rhythmic music the gaps between kicks added up
    // to the "2 s below" and any loud kick fired a Peak (03-hiphop-92: 7 a minute with loud == its 30 s peak); a
    // build-up after the breakdown no longer cancels the drop (08: the drop after the build-up was missed)
    if (m_dropSec > 0.f) m_dropSec -= kDt;
    const float full = m_quietLoudSec > 0.f ? m_fullLevel : m_peak30;
    if (m_loud < 0.5f * full && full > 0.02f * m_ref) {
        if (m_quietLoudSec <= 0.f) { m_fullLevel = m_peak30; m_quietMin = m_loud; }   // the level before the quiet part
        m_quietLoudSec += kDt;
        if (m_loud < m_quietMin) m_quietMin = m_loud;
    } else {
        // a quiet part of 2 s+ that went deep (a breakdown or a short silence reaches 0.1-0.15x; a softer passage at
        // ~0.45x of the user's 135 BPM song is no breakdown) just ended: a build-up may follow
        if (m_quietLoudSec >= 2.0f && m_quietMin <= 0.35f * m_fullLevel) m_armedSec = 0.f;
        m_quietLoudSec = 0.f;
    }
    if (m_armedSec >= 0.f && (m_armedSec += kDt) > 16.0f) m_armedSec = -1.f;   // a build-up lasts up to 16 s
    if (m_armedSec >= 0.f && m_loud > 0.7f * m_fullLevel) {   // back near the level before the quiet part
        m_dropSec = 1.0f;
        m_armedSec = -1.f;
    }
    m_drop = m_dropSec > 0.f;

    // --- tempo ---
    if (m_count >= kMinHistory && (m_tick % kTempoEvery) == 0) UpdateTempo();
}

void BeatTracker::UpdateTempo() {
    const int n = m_count;
    int idx = (m_head - n + kRingLen) % kRingLen;
    // linearise, smooth with [.25 .5 .25] (tolerates one tick of jitter in the beat spacing),
    // remove the mean
    float prev = m_ring[idx], cur = prev;
    double sum = 0.0;
    for (int i = 0; i < n; i++) {
        int nx = (idx + i + 1) % kRingLen;
        float next = (i + 1 < n) ? m_ring[nx] : cur;
        m_work[i] = 0.25f * prev + 0.5f * cur + 0.25f * next;
        sum += m_work[i];
        prev = cur; cur = next;
    }
    float mean = (float)(sum / n);
    double energy = 0.0;
    for (int i = 0; i < n; i++) { m_work[i] -= mean; energy += (double)m_work[i] * m_work[i]; }
    if (energy < 1e-6) { m_bpm = 0.f; m_conf = 0.f; m_candBpm = m_candSec = 0.f; m_phaseValid = false; return; }

    // normalised autocorrelation
    float r[kCorrHi + 1];
    for (int L = 0; L <= kCorrHi; L++) r[L] = 0.f;
    for (int L = kCorrLo; L <= kCorrHi; L++) {
        int m = n - L;
        if (m < 60) break;
        double s = 0.0, a = 0.0, b = 0.0;
        for (int i = 0; i < m; i++) {
            float x = m_work[i], y = m_work[i + L];
            s += (double)x * y; a += (double)x * x; b += (double)y * y;
        }
        double d = sqrt(a * b);
        r[L] = d > 1e-9 ? (float)(s / d) : 0.f;
    }

    // Lag scores use r smoothed by a triangle of half-width ~one frame (in ticks, 1..kMaxSmooth). The frame
    // grid quantises onset times to whole frames, so a beat that is not a whole number of frames spreads
    // its correlation over the neighbouring lags while a lag that is (at 60 fps, 1.5 beats of 128 BPM are
    // exactly 42 frames = 70 ticks) stays sharp and wins on height alone; the smoothing compares the
    // peaks by their mass instead. Refinement and confidence below still use the raw r.
    int h = (int)(m_frameTicks + 0.5f);
    if (h < 1) h = 1;
    if (h > kMaxSmooth) h = kMaxSmooth;
    float rs[kCorrLen + 1];
    for (int L = 0; L <= kCorrLen; L++) rs[L] = 0.f;
    for (int L = kMinLag - 1; L <= kCorrLen; L++) {
        float acc = 0.f, wsum = 0.f;
        for (int k = -h; k <= h; k++) {
            const float w = (float)(h + 1 - (k < 0 ? -k : k));
            acc += w * r[L + k]; wsum += w;
        }
        rs[L] = acc / wsum;
    }

    // best lag: own peak plus half of the peak at the double lag, times a broad tempo prior
    int bestL = 0; float bestScore = 0.f;
    for (int L = kMinLag; L <= kMaxLag; L++) {
        float d2 = rs[2 * L - 1];
        if (rs[2 * L] > d2) d2 = rs[2 * L];
        if (rs[2 * L + 1] > d2) d2 = rs[2 * L + 1];
        float s = rs[L] + 0.5f * Pos(d2);
        float oct = log2f((6000.0f / L) / 120.0f) / 1.5f;
        s *= expf(-0.5f * oct * oct);
        if (s > bestScore) { bestScore = s; bestL = L; }
    }
    if (bestL == 0) { m_bpm = 0.f; m_conf = 0.f; m_candBpm = m_candSec = 0.f; m_phaseValid = false; return; }

    // refine: local maximum of r near bestL, parabolic interpolation
    int pk = bestL;
    if (r[pk - 1] > r[pk]) pk = pk - 1;
    if (r[bestL + 1] > r[pk]) pk = bestL + 1;
    if (pk < kMinLag) pk = kMinLag;
    if (pk > kMaxLag) pk = kMaxLag;
    float lag = (float)pk;
    float a = r[pk - 1], b = r[pk], c = r[pk + 1];
    float den = a - 2.f * b + c;
    if (den < -1e-6f) {
        float off = 0.5f * (a - c) / den;
        if (off > 0.5f) off = 0.5f;
        if (off < -0.5f) off = -0.5f;
        lag += off;
    }
    float bpm = 6000.0f / lag;
    while (bpm < 70.f) bpm *= 2.f;
    while (bpm > 180.f) bpm *= 0.5f;
    m_conf = b < 0.f ? 0.f : (b > 1.f ? 1.f : b);
    AcceptTempo(bpm);
    UpdatePhase();
}

// Beat phase by period folding: two O(ring) passes per tempo refresh, fixed-size buffers only.
// A ring sample written at tick j stands for the time j (in ticks); relative to now it sits at beat
// phase frac((j - now) / period). The anchor m_phase0 is a tick time where a beat (the kick) falls.
void BeatTracker::UpdatePhase() {
    if (!(m_bpm > 0.f) || m_count <= 0) return;
    const double period = 6000.0 / m_bpm;                   // ticks per beat
    const int n = m_count;
    const long ago = n;                                     // the oldest sample is n ticks before now
    const int start = (m_head - n + kRingLen) % kRingLen;
    // pass 1: fold into bins (recent samples weigh more, so an older tempo fades out)
    float bins[kPhaseBins];
    for (int k = 0; k < kPhaseBins; k++) bins[k] = 0.f;
    for (int i = 0, idx = start; i < n; i++, idx = (idx + 1 == kRingLen) ? 0 : idx + 1) {
        const float v = m_ring[idx];
        if (!(v > 0.f)) continue;
        double ph = (double)(i - ago) / period;
        ph -= floor(ph);
        int b = (int)(ph * kPhaseBins + 0.5);               // nearest bin centre
        if (b >= kPhaseBins) b -= kPhaseBins;
        bins[b] += v * (0.25f + 0.75f * (float)(i + 1) / (float)n);
    }
    // the strongest bin (a [1 2 1] circular smoothing keeps a beat split over two bins in one piece)
    int best = -1; float bestV = 0.f;
    for (int k = 0; k < kPhaseBins; k++) {
        const float v = bins[(k + kPhaseBins - 1) % kPhaseBins] + 2.f * bins[k] + bins[(k + 1) % kPhaseBins];
        if (v > bestV) { bestV = v; best = k; }
    }
    if (best < 0) return;
    // pass 2: onset-weighted circular mean of the samples within +-3.5 bins of the strongest bin
    // (exact, not limited to the bin grid); the off-beat, half a beat away, is outside the window
    const double centre = (double)best / kPhaseBins, half = 3.5 / kPhaseBins;
    double sw = 0.0, sd = 0.0;
    for (int i = 0, idx = start; i < n; i++, idx = (idx + 1 == kRingLen) ? 0 : idx + 1) {
        const float v = m_ring[idx];
        if (!(v > 0.f)) continue;
        double d = (double)(i - ago) / period - centre;
        d -= floor(d + 0.5);                                // wrap into [-0.5, 0.5)
        if (d < -half || d > half) continue;
        const double w = v * (0.25 + 0.75 * (double)(i + 1) / (double)n);
        sw += w; sd += w * d;
    }
    double est = centre + (sw > 0.0 ? sd / sw : 0.0);       // phase of the beats, relative to now
    est -= floor(est);
    // the latest beat at or before now: now + (est - 1) * period
    const double now = (double)m_tick;
    const double cand = now + (est - 1.0) * period;
    // a new tempo (more than 5 % away from the one the anchor was found at) makes the old anchor
    // meaningless: take the new one at once
    const bool newTempo = !(fabsf(m_bpm / m_phaseBpm - 1.f) <= 0.05f);
    m_phaseBpm = m_bpm;
    if (!m_phaseValid || newTempo) { m_phase0 = cand; m_phaseValid = true; return; }
    // pull the old anchor towards the candidate (modulo whole periods), then keep it within the
    // last period so it never grows far from now
    double e = (cand - m_phase0) / period;
    e -= floor(e + 0.5);                                    // wrap into [-0.5, 0.5) beats
    const double kPull = 0.3;                               // per refresh (0.25 s): tau ~0.75 s
    m_phase0 += kPull * e * period;
    m_phase0 += floor((now - m_phase0) / period) * period;
}

// Octave guard (spec 11): a tempo about 2x or 0.5x the reported one (+-5 %) is accepted only after
// it has persisted for 4 s; until then the old value stays. Other changes are taken at once.
void BeatTracker::AcceptTempo(float bpm) {
    if (m_bpm <= 0.f) { m_bpm = bpm; m_candBpm = m_candSec = 0.f; return; }
    float ratio = bpm / m_bpm;
    bool octave = (ratio >= 1.9f && ratio <= 2.1f) || (ratio >= 0.475f && ratio <= 0.525f);
    if (!octave) { m_bpm = bpm; m_candBpm = m_candSec = 0.f; return; }
    if (m_candBpm > 0.f && fabsf(bpm / m_candBpm - 1.f) <= 0.05f) m_candSec += (float)kTempoEvery * kDt;
    else { m_candBpm = bpm; m_candSec = 0.f; }
    if (m_candSec >= 4.0f - 1e-3f) { m_bpm = bpm; m_candBpm = m_candSec = 0.f; }
}

MusicSnapshot BeatTracker::Snapshot(float latencyMs) const {
    MusicSnapshot s;
    s.bpm = m_bpm;
    s.confidence = m_conf;
    s.silent = m_silent;
    s.drop = m_drop;
    float en = 0.f;
    if (!m_silent && m_peak30 > kZero) en = m_loud / m_peak30;
    s.energy = en > 1.f ? 1.f : (en > 0.f ? en : 0.f);     // also maps NaN to 0
    s.beatPhase = 0.f;
    if (m_bpm > 0.f && m_phaseValid) {
        const double period = 6000.0 / m_bpm;           // ticks per beat
        // whole ticks plus the time added since the last tick: the phase is "now"
        double ph = ((double)m_tick + m_acc * kRate - m_phase0) / period;
        if (latencyMs == latencyMs && fabsf(latencyMs) < 1e6f) ph += latencyMs * m_bpm / 60000.0;
        ph -= floor(ph);
        float f = (float)ph;
        if (!(f >= 0.f && f < 1.f)) f = 0.f;              // NaN, or a value that rounds up to 1
        s.beatPhase = f;
    }
    return s;
}

}  // namespace dance
