// frame.h
//
// Phase 17 M2: the one owner of the frame-time rule (spec 13.1). Every dance module that takes a
// frame time passes it through SanitizeDt first, so the tracker, the clock and the state machine
// always agree on how a bad or long frame is treated.
//
// Per-frame order (see docs/dance/architecture.md): tracker.Add(levels, dt), then one
// Snapshot(tuning.latencyMs), then clock.Update(snap, dt) and state.Update(snap, dt) with the same
// snapshot and the same dt, then the planner (M4).

#pragma once

namespace dance {

const float kMaxFrameDt = 0.25f;   // one hitch must not wreck the state

// Non-finite or <= 0 -> 0 (the frame is ignored); > 0.25 s -> 0.25 s.
inline float SanitizeDt(float dt) {
    if (!(dt > 0.f) || !(dt < 3.0e38f)) return 0.f;   // NaN, +-inf, <= 0
    return dt > kMaxFrameDt ? kMaxFrameDt : dt;
}

}  // namespace dance
