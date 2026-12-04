// planner.cpp
//
// Phase 17 M4 Task 5: the deterministic planner (spec 8.3, 10, 13.2).
#include "dance/planner.h"

#include <algorithm>
#include <cmath>
#include <string>

namespace dance {

int RunPlays(const Phrase& p, float activity)
{
    float a = activity;
    if (!(a > 0.0f)) a = 0.0f;       // also catches NaN
    if (a > 1.0f) a = 1.0f;
    const float span = (float)(p.repeatMax - p.repeatMin) * (1.0f - a);
    return p.repeatMin + (int)std::round(span);
}

float Fit(float x, float lo, float hi)
{
    float d = 0.0f;
    if (x < lo) d = lo - x;
    else if (x > hi) d = x - hi;
    if (d <= 0.0f) return 1.0f;
    const float q = d / 10.0f;
    return std::exp(-(q * q));
}

BpmFit PhraseBpmFit(const Style& s, float bpmS)
{
    BpmFit r = { 0.5f, 1.0f };
    if (!(bpmS > 0.0f)) return r;
    static const float kOne[1] = { 1.0f };
    const float* rates = s.countRates.empty() ? kOne : s.countRates.data();
    const size_t n = s.countRates.empty() ? 1 : s.countRates.size();
    float best = -1.0f, bestRate = 1.0f;
    for (size_t i = 0; i < n; i++) {
        const float v = Fit(bpmS * rates[i], s.bpmMin, s.bpmMax) * (rates[i] == 1.0f ? 1.0f : 0.8f);
        if (v > best) { best = v; bestRate = rates[i]; }
    }
    r.value = best; r.countRate = bestRate;
    return r;
}

float EnergyFit(float energy, float target, float width)
{
    const float w = width > 1e-6f ? width : 1e-6f;
    const float q = (energy - target) / w;
    return std::exp(-(q * q));
}

float ActivityFit(float phraseIntensity, float activity)
{
    return std::max(0.2f, 1.0f - 0.8f * std::fabs(phraseIntensity - activity));
}

void RunHistory::Push(int phrase)
{
    ring_[head_] = phrase;
    head_ = (head_ + 1) % 8;
    if (n_ < 8) n_++;
}

float RunHistory::Novelty(int phrase) const
{
    for (int age = 0; age < n_; age++) {   // age 0 = the most recent run
        const int slot = ((head_ - 1 - age) % 8 + 8) % 8;
        if (ring_[slot] == phrase) return age < 2 ? 0.3f : 0.6f;
    }
    return 1.0f;
}

bool RunHistory::RepeatedTwice(int phrase) const
{
    if (n_ < 2) return false;
    return ring_[(head_ + 7) % 8] == phrase && ring_[(head_ + 6) % 8] == phrase;
}

float PhraseScore(const Phrase& p, float poolWeight, float bpmFit, float energy, float activity, float novelty)
{
    return poolWeight * bpmFit * EnergyFit(energy, p.energyTarget, p.energyWidth) *
           ActivityFit(p.intensity, activity) * novelty;
}

bool PickPhrase(const Registry& reg, const BoundCharacter& bc, int style, const char* tag, float bpmS, float energy,
                float activity, const RunHistory& h, SeededRandom* rng, RunPlan* out)
{
    if (style < 0 || style >= (int)reg.styles.size()) return false;
    const Style& s = reg.styles[style];
    const BpmFit fit = PhraseBpmFit(s, bpmS);
    const size_t n = s.phrasePool.size();

    // sum the scores (first with the "no third run in a row" rule; again without it when that leaves nothing),
    // then draw
    double sum = 0;
    bool ban = true;
    auto score = [&](size_t i, int* phraseIdx) -> float {
        if (s.phrasePool[i].menuOnly) return 0.0f;   // menu-only: plays only when locked
        const int pi = reg.FindPhrase(s.phrasePool[i].phrase);
        if (pi < 0 || pi >= (int)bc.phraseUsable.size() || !bc.phraseUsable[pi]) return 0.0f;
        const Phrase& p = reg.phrases[pi];
        if (tag && std::find_if(p.tags.begin(), p.tags.end(), [&](const std::string& t) { return t.compare(tag) == 0; }) == p.tags.end()) return 0.0f;
        if (ban && h.RepeatedTwice(pi)) return 0.0f;
        *phraseIdx = pi;
        const float sc = PhraseScore(p, s.phrasePool[i].weight, fit.value, energy, activity, h.Novelty(pi));
        return sc > 0.0f ? sc : 0.0f;
    };
    for (int attempt = 0; attempt < 2; attempt++) {
        ban = attempt == 0;
        sum = 0;
        for (size_t i = 0; i < n; i++) { int pi; sum += score(i, &pi); }
        if (sum > 0.0) break;
    }
    if (!(sum > 0.0)) return false;
    const double u = rng->NextUnit() * sum;
    double cum = 0;
    int last = -1;
    for (size_t i = 0; i < n; i++) {
        int pi = -1;
        const float sc = score(i, &pi);
        if (!(sc > 0.0f)) continue;
        cum += sc;
        last = pi;
        if (cum > u) break;
    }
    out->phrase = last; out->countRate = fit.countRate; out->plays = RunPlays(reg.phrases[last], activity);
    out->safeMotion = -1;
    return true;
}

float StyleScore(const Style& s, float bpmS, float energy, float confidence)
{
    const float conf = confidence >= s.minConfidence ? 1.0f : 0.5f;
    // SURI (spike, p17-flow-tempo): tempo first. The ranges overlap (Chillout 60-100, Hip-Hop 70-110, ...): within its
    // range a style scores higher the closer the tempo is to the range's centre (1 at the centre, 0.6 at the edge),
    // and loudness is only a tie-breaker (EnergyFit^0.1) - loud chill-out read as Hip-Hop, loud House as Trance.
    const BpmFit fit = PhraseBpmFit(s, bpmS);
    float centre = 1.0f;
    if (bpmS > 0.0f && s.bpmMax > s.bpmMin) {
        const float c = 0.5f * (s.bpmMin + s.bpmMax), h = 0.5f * (s.bpmMax - s.bpmMin);
        centre = 1.0f - 0.4f * std::min(1.0f, std::fabs(bpmS * fit.countRate - c) / h);
    }
    const float loud = std::pow(EnergyFit(energy, s.energyTarget, s.energyWidth), 0.1f);
    return fit.value * centre * loud * conf;
}

bool ShouldSwitchStyle(float sBest, float sCurrent, double countsInStyle, double secondsInStyle, const Tuning& t)
{
    if (countsInStyle < (double)t.styleHoldCounts) return false;
    if (secondsInStyle < t.minRunSec) return false;
    return (double)sBest >= (double)sCurrent * t.styleSwitchRatio + 0.05;
}

int ChooseStyle(const Registry& reg, int current, double countsInStyle, double secondsInStyle, float bpmS, float energy,
                float confidence, const Tuning& t)
{
    int best = -1;
    float bestS = 0;
    for (size_t i = 0; i < reg.styles.size(); i++) {
        const std::string& role = reg.styles[i].role;
        if (role == "core" || role == "manual") continue;   // never chosen automatically
        const float sc = StyleScore(reg.styles[i], bpmS, energy, confidence);
        if (best < 0 || sc > bestS) { best = (int)i; bestS = sc; }
    }
    if (best < 0) return -1;
    if (current < 0 || current >= (int)reg.styles.size() || reg.styles[current].role == "core"
        || reg.styles[current].role == "manual") return best;
    if (best == current) return current;
    const float curS = StyleScore(reg.styles[current], bpmS, energy, confidence);
    return ShouldSwitchStyle(bestS, curS, countsInStyle, secondsInStyle, t) ? best : current;
}

PlanSource PlanRun(const Registry& reg, const BoundCharacter& bc, int style, const char* tag,
                   float bpmS, float energy, float activity, const RunHistory& h, SeededRandom* rng, RunPlan* out)
{
    int cur = style;
    for (int hop = 0; hop < (int)reg.styles.size() + 1 && cur >= 0 && cur < (int)reg.styles.size(); hop++) {
        if (PickPhrase(reg, bc, cur, tag, bpmS, energy, activity, h, rng, out))
            return hop == 0 ? PlanSource::Pool : PlanSource::FallbackStyle;
        cur = reg.FindStyle(reg.styles[cur].fallbackStyle);   // "" -> -1 ends the chain; a cycle ends by the hop bound
    }
    out->phrase = -1; out->countRate = 1.0f; out->plays = 1;
    out->safeMotion = bc.safeMotion;
    return out->safeMotion >= 0 ? PlanSource::SafeMotion : PlanSource::Neutral;
}

} // namespace dance
