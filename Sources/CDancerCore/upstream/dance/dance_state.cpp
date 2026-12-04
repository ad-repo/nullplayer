// dance_state.cpp -- see dance_state.h (spec 12, 13.1).

#include "dance/dance_state.h"
#include "dance/frame.h"
#include <cmath>

namespace dance {

const char* DanceStateName(DanceState s) {
    switch (s) {
    case DanceState::Silence: return "Silence";
    case DanceState::Peak:    return "Peak";
    case DanceState::WarmUp:  return "Warm-up";
    case DanceState::Normal:  return "Normal";
    }
    return "Normal";
}

DanceStateMachine::DanceStateMachine(const Tuning& t) : m_tune(t) { Start(); }

void DanceStateMachine::Start() {
    m_state = DanceState::WarmUp;
    m_time = 0;
    m_lastEnergy = 1.0;
    m_prevDrop = false;
    m_first = true;
}

StateChange DanceStateMachine::Update(const MusicSnapshot& m, float dtSec) {
    double dt = (double)SanitizeDt(dtSec);   // spec 13.1

    if (std::isfinite(m.energy)) m_lastEnergy = m.energy;
    const bool dropEdge = m.drop && !m_prevDrop;   // tracked every frame, in every state
    m_prevDrop = m.drop;

    const DanceState from = m_state;
    DanceState to = from;
    const double eps = 1e-9;

    if (m.silent) {
        if (from == DanceState::Silence) m_time += dt;
        else to = DanceState::Silence;
    } else if (from == DanceState::Silence) {
        to = DanceState::WarmUp;
    } else {
        m_time += dt;
        switch (from) {
        case DanceState::WarmUp:
            if (m_time + eps >= m_tune.warmup.seconds &&
                (m_lastEnergy >= m_tune.warmup.lowEnergy || m_time + eps >= m_tune.warmup.maxSeconds))
                to = DanceState::Normal;
            break;
        case DanceState::Peak:
            if (m_time + eps >= m_tune.peakSeconds) to = DanceState::Normal;
            break;
        case DanceState::Normal:
            if (dropEdge) to = DanceState::Peak;
            break;
        default:
            break;
        }
    }

    StateChange c;
    c.changed = (to != from);
    c.from = from;
    c.to = to;
    c.fadeSec = (c.changed && !m_first) ? (float)m_tune.stateFadeSec : 0.f;   // m-1: no start-up fade
    m_first = false;
    if (c.changed) { m_state = to; m_time = 0; }
    return c;
}

}  // namespace dance
