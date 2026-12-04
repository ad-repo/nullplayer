// dance_state.h
//
// Phase 17 M2: the dance engine's state machine (spec 12): Silence > Peak > WarmUp > Normal.
// Pure logic: no D3D, no Win32, no allocation, no exceptions. The style lock is a planner concern and is
// deliberately not an input here, so Silence, WarmUp and Peak always apply.

#pragma once
#include "dance/content.h"
#include "dance/music.h"

namespace dance {

enum class DanceState : int { Silence, Peak, WarmUp, Normal };

const char* DanceStateName(DanceState s);   // "Silence", "Peak", "Warm-up", "Normal"

struct StateChange {
    bool       changed;
    DanceState from, to;
    float      fadeSec;     // stateFadeSec when changed, else 0
};

class DanceStateMachine {
public:
    explicit DanceStateMachine(const Tuning& t = Tuning());

    // State WarmUp, timers reset. The first Update after Start() chooses Silence (if the snapshot is
    // silent; the tracker is silent for its first 1.5 s) or stays in WarmUp, without a fade: it reports
    // changed only when the state differs from WarmUp, and then fadeSec = 0.
    void Start();
    StateChange Update(const MusicSnapshot& m, float dtSec);

    DanceState State() const { return m_state; }
    float      TimeInState() const { return (float)m_time; }

private:
    Tuning     m_tune;
    DanceState m_state;
    double     m_time;
    double     m_lastEnergy;
    bool       m_prevDrop;
    bool       m_first;     // the next Update is the first one after Start()
};

}  // namespace dance
