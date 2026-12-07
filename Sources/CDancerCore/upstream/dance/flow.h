// flow.h
//
// SURI (spike): flow dance - the join graph of short recorded pieces (content/dance/flow/graph.json, written by
// tools/dance-lab/flow_build.py) and the walker that picks the next piece. Design and plan (outside git):
// research-data/choreographer/2026-11-24-flow-dance-{design,plan}.md.
#pragma once
#include "dance/content.h"
#include "dance/seeded_random.h"

#include <filesystem>
#include <string>
#include <utility>
#include <vector>

namespace dance {

struct FlowEdge { int to; float dist; bool natural; int joinCounts; };

struct FlowPiece {
    std::string id;            // e.g. "party-07"
    int motion = -1;           // registry motion index (its id is "flow.<id>")
    std::string recording;     // e.g. "party"
    int index = 0;             // position in the recording
    float energy = 0;          // 0..1 over the graph
    int foot0 = 0, foot1 = 0;  // weight foot at start / end (0 left, 1 right)
    float headingDeg = 0;      // Hips yaw end - start
    float bpm = 0;             // the recording's tempo at this piece (graph "bpm"; 0 = unknown)
    std::vector<FlowEdge> edges;
    // from the motion's Hips tracks (LoadFlowGraph): yaw (deg) at the first and last key, translation x/z (H) at the
    // last key (the piece starts at x = z = 0)
    float startYawDeg = 0, endYawDeg = 0, endX = 0, endZ = 0;
    // (Finish) the recording's steady turn: the mean (end - start) Hips yaw of its pieces per count (+ = the figure's
    // left); the re-centre cancels it in advance instead of lagging behind it
    float turnDegPerCount = 0;
};

// Flow-mode tuning (spike: constants, not in tuning.json yet)
struct FlowTuning {
    // p17-flow-tempo: calmer targets (a calm club dancer; the FineDance pieces are energetic) - were 0.3 / 0.6
    float energyCalm = 0.15f;     // the walker's energy target in Normal
    float energyPeak = 0.4f;      // ... in Peak
    float energyMusic = 0.15f;    // music energy (0..1) moves the target by at most this much
    float recentreCounts = 16.f;  // time constant of the pull back to the stage centre and to the camera
    float radiusH = 0.25f;        // the root offset is pulled back inside this radius (figure heights)
    float headingMaxDeg = 45.f;   // the root heading is pulled back inside this angle from the camera
    // softLimits: past radiusH / headingMaxDeg the root is pulled back at most this fast instead of being clamped
    // (a clamp snaps the figure, e.g. when the next piece's heading differs); false = the old hard clamps
    bool softLimits = true;
    float limitPullHPerSec = 0.35f;
    float limitTurnDegPerSec = 45.f;
    // FineDance-style join: the outgoing piece keeps dancing its recording (its natural successor) while it fades
    // out, instead of fading from a frozen pose (which slows the figure ~30 % at every join); at least this long
    bool movingJoin = true;
    float movingJoinCounts = 2.f;
    // a natural join (the next piece is the recording's own continuation) plays on with no fade at all - the poses
    // are the same frame of the recording; false = the old fade from the frozen pose
    bool seamlessNatural = true;
    // a join with no continuation (a recording's last piece) fades from a source that coasts to rest with this time
    // constant (s) instead of a frozen pose that stops every joint in one frame; 0 = the old freeze
    float coastSec = 0.12f;
    // p17-flow-tempo: half time - a piece's count lasts two beats (each move over two beats, calmer); the walker then
    // matches pieces to half the music tempo
    bool halfTime = false;
};

struct FlowGraph {
    int pieceCounts = 4;
    std::vector<FlowPiece> pieces;
    std::vector<std::pair<std::string, std::vector<std::string>>> styles;   // style id -> recordings
    float distScale = 1.f;     // the median join-1 distance (Finish): the walker's distance unit
    bool Empty() const { return pieces.empty(); }
    bool StyleHasRecordings(const std::string& styleId) const;
    bool InStyle(int piece, const std::string& styleId) const;   // "" = every piece
    void Finish();             // computes distScale
};

// <root>/flow/graph.json. An absent file gives true and an empty graph. Unknown motions, edges to unknown pieces, a
// join other than 1 or 2 or a piece motion whose durationCounts is not pieceCounts: errors in *d, false.
bool LoadFlowGraph(const std::filesystem::path& root, const Registry& reg, FlowGraph* out, Diagnostics* d);

struct FlowPick { int piece; int joinCounts; };

// The walker draws the next piece only among this many best-scoring edges (FineDance draws among candidates).
const int kFlowTopK = 4;
// dance-motion-check (2026-11-25): with the natural successor available, a jump needs dist <= this x distScale
const float kFlowJumpMaxScale = 1.0f;
// p17-flow-tempo: the walker's tempo match width (log ratio): x1.16 speed scores 0.37, x1.35 scores ~0.01
const float kFlowTempoWidth = 0.15f;
// the walker's energy match width (was 0.25): narrower made the walk leave a recording for a calmer piece at
// almost every join (08 music run: 17 of 39 joins were jumps)
const float kFlowEnergyWidth = 0.5f;
// the natural successor's bonus (was 1.5): a dance stays longer in one recording (08 music run: 15 recording changes
// in 69 s, each a change of move)
const float kFlowNaturalBonus = 3.0f;
// p17-flow-tempo (user 2026-11-26, 08 music run "changes too often"): a recording plays at least this many counts
// before the walk may jump out of it while its natural successor is there (popping takes are close to each other:
// a third of the joins jumped, a recording every ~4 s)
const float kFlowMinStayCounts = 16.f;

class FlowWalker {
public:
    void Reset();
    // The next piece after `current` (-1: any piece of the style). Score per candidate:
    // exp(-dist / distScale) * (natural ? kFlowNaturalBonus : 1) * exp(-((energy - target) / kFlowEnergyWidth)^2) * pref * novelty;
    // pref = 1 for the style's recordings ("" = all), else 0.3, or 0 when styleLocked (if every edge then scores 0,
    // the closest edge is taken); novelty = 0.02 within 16 counts of its last play, 0.5 within 32, else 1.
    // The draw is weighted by score among the kFlowTopK best edges only (a start draws over every piece).
    // musicBpm > 0 (the tempo a piece count plays at): * exp(-(ln(musicBpm / piece bpm) / kFlowTempoWidth)^2) - a
    // piece recorded near the music's tempo plays at its own speed (p17-flow-tempo).
    // Allocation-free. A piece without edges gives {-1, 1}.
    FlowPick Next(const FlowGraph& g, int current, const std::string& styleId, bool styleLocked, float energyTarget,
                  SeededRandom* rng, float musicBpm = 0.f) const;
    // A piece has finished playing for `counts` counts: earlier plays age by that much.
    void Played(int piece, float counts);
private:
    static const int kRing = 16;
    int piece_[kRing] = { -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1 };
    float age_[kRing] = {};
    int head_ = 0;
    float Novelty(int piece) const;
    // counts played in a row in `current`'s recording (the newest plays in the ring)
    float StayCounts(const FlowGraph& g, int current) const;
};

}  // namespace dance
