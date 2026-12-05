// music.h
//
// Phase 17 M2: the per-frame audio summary the dance engine consumes (spec section 3).
// Built by BeatTracker::Snapshot (section 11). Pure data; no D3D, no Win32.
// A snapshot describes "now", the end of the frame interval last passed to BeatTracker::Add; the
// clock and the state machine consume it with that same frame time (docs/dance/architecture.md).

#pragma once

namespace dance {

struct MusicSnapshot {
    float bpm;          // 0 = no estimate
    float confidence;   // 0..1, normalised autocorrelation peak height
    float beatPhase;    // 0..1, 0 = on the beat (period folding of the onsets; the clock smooths it). Describes "now":
                        // the end of the last Add() interval, including the part of it that is not yet a
                        // whole 100 Hz grid tick (so it is exact to well under one tick)
    float energy;       // 0..1, loudness relative to its sliding 30 s peak
    bool  silent;
    bool  drop;         // a level; the engine uses its rising edge
};

}  // namespace dance
