// planner.h
//
// Phase 17 M4 Task 5: the deterministic planner (spec 8.3, 10, 13.2). Pure functions plus a small history ring;
// no globals. The only randomness is the SeededRandom passed in.
#pragma once

#include "dance/bind.h"
#include "dance/content.h"
#include "dance/seeded_random.h"

namespace dance {

// What the planner decides for one run.
//   phrase     registry phrase index, or -1 for the safe motion (and for Neutral)
//   countRate  the bpmFit's r (1 for the safe motion and Neutral)
//   plays      how many times the phrase plays in a row (RunPlays; 1 for the safe motion)
//   safeMotion registry motion index played as a one-layer, 8-count primary phrase when phrase == -1; else -1
struct RunPlan { int phrase; float countRate; int plays; int safeMotion; int flowPiece = -1; };   // flowPiece: SURI flow dance

// 8.3: min + round((max - min) * (1 - activity)); activity clamped to 0..1; rounds half away from zero.
int RunPlays(const Phrase& p, float activity);

float Fit(float x, float lo, float hi);                                       // 10.2
struct BpmFit { float value; float countRate; };
// max over s.countRates (empty = [1]) of Fit(bpmS * r, bpmMin, bpmMax) * (r == 1 ? 1 : 0.8); ties keep the first r.
// bpmS <= 0 gives {0.5, 1}.
BpmFit PhraseBpmFit(const Style& s, float bpmS);
float EnergyFit(float energy, float target, float width);                     // exp(-(((e - t) / w)^2))
float ActivityFit(float phraseIntensity, float activity);                     // max(0.2, 1 - 0.8 * |i - a|)

// The last 8 runs' phrases (a ring; it never grows).
class RunHistory {
public:
    RunHistory() : n_(0), head_(0) { for (int i = 0; i < 8; i++) ring_[i] = -1; }
    void Push(int phrase);
    float Novelty(int phrase) const;   // 0.3 if one of the last 2 runs, 0.6 if one of runs 3..8, else 1
    // Hard rule on top of the weights (controller ruling, PL3): true when `phrase` was BOTH of the last 2 runs.
    // PickPhrase then gives it novelty 0 (no third run in a row), unless it is the only phrase with a score > 0, so
    // novelty alone never makes the planner fall back.
    bool RepeatedTwice(int phrase) const;
    void Clear() { n_ = 0; head_ = 0; }
private:
    int ring_[8];
    int n_, head_;   // n_ = stored count (<= 8), head_ = next write slot
};

float PhraseScore(const Phrase& p, float poolWeight, float bpmFit, float energy, float activity, float novelty);

// Draws from the style's pool (only usable phrases, optionally only those carrying `tag`; tag may be nullptr).
// Fills out->phrase, countRate (the style's bpmFit r), plays (RunPlays) and safeMotion = -1.
// Returns false, without touching the PRNG or *out, when no phrase has a positive score.
bool PickPhrase(const Registry& reg, const BoundCharacter& bc, int style, const char* tag, float bpmS, float energy,
                float activity, const RunHistory& h, SeededRandom* rng, RunPlan* out);

float StyleScore(const Style& s, float bpmS, float energy, float confidence);   // 10.3
// sBest >= sCurrent * styleSwitchRatio + 0.05 and counts >= styleHoldCounts and seconds >= minRunSec.
bool ShouldSwitchStyle(float sBest, float sCurrent, double countsInStyle, double secondsInStyle, const Tuning& t);
// Best style that is neither core nor manual (ties: the earlier in content order). current < 0 (or a core or manual
// style): the best one, with no hysteresis. Otherwise the current style unless ShouldSwitchStyle. Returns -1 when the registry has no dance style.
int ChooseStyle(const Registry& reg, int current, double countsInStyle, double secondsInStyle, float bpmS, float energy,
                float confidence, const Tuning& t);

// 13.2: style pool -> fallbackStyle chain (cycle-safe) -> safe motion -> neutral.
enum class PlanSource { Pool, FallbackStyle, SafeMotion, Neutral };
// style may be -1 (then the pool steps are skipped). `tag` restricts every pool step. Inputs as PickPhrase; the safe
// motion is bc.safeMotion (resolved at bind time, so this allocates nothing). Pool / FallbackStyle: *out as PickPhrase. SafeMotion: out->phrase = -1,
// out->safeMotion = the motion, plays = 1, countRate = 1. Neutral (NO_ELIGIBLE_CONTENT): phrase = safeMotion = -1,
// plays = 1, countRate = 1.
PlanSource PlanRun(const Registry& reg, const BoundCharacter& bc, int style, const char* tag,
                   float bpmS, float energy, float activity, const RunHistory& h, SeededRandom* rng, RunPlan* out);

} // namespace dance
