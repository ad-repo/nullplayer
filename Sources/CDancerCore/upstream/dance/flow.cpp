// flow.cpp - see flow.h.
#include "dance/flow.h"
#include "dance/content_json.h"

#include <algorithm>
#include <cmath>
#include <map>

namespace dance {

using json = nlohmann::json;

bool FlowGraph::StyleHasRecordings(const std::string& styleId) const
{
    for (const auto& s : styles) if (s.first == styleId) return !s.second.empty();
    return false;
}

bool FlowGraph::InStyle(int piece, const std::string& styleId) const
{
    if (styleId.empty()) return true;
    if (piece < 0 || piece >= (int)pieces.size()) return false;
    for (const auto& s : styles)
        if (s.first == styleId)
            return std::find(s.second.begin(), s.second.end(), pieces[piece].recording) != s.second.end();
    return false;
}

void FlowGraph::Finish()
{
    // user 2026-11-29: each recording's steady turn per count (the Rokoko dancers turn slowly left, +1..+2 deg/count)
    std::map<std::string, std::pair<double, int>> turn;
    for (const FlowPiece& p : pieces) {
        float t = std::fmod(p.endYawDeg - p.startYawDeg + 540.f, 360.f) - 180.f;
        if (!std::isfinite(t)) t = 0.f;
        auto& s = turn[p.recording];
        s.first += t;
        s.second++;
    }
    for (FlowPiece& p : pieces) {
        const auto& s = turn[p.recording];
        p.turnDegPerCount = (s.second > 0 && pieceCounts > 0) ? (float)(s.first / s.second / pieceCounts) : 0.f;
    }
    std::vector<float> d;
    for (const FlowPiece& p : pieces)
        for (const FlowEdge& e : p.edges) if (e.joinCounts == 1 && e.dist > 0.f) d.push_back(e.dist);
    if (d.empty()) { distScale = 1.f; return; }
    std::nth_element(d.begin(), d.begin() + d.size() / 2, d.end());
    distScale = std::max(d[d.size() / 2], 1e-3f);
}

bool LoadFlowGraph(const std::filesystem::path& root, const Registry& reg, FlowGraph* out, Diagnostics* d)
{
    // local-only content (content/dance/local, git-ignored, never packaged) replaces the shipped graph when present
    std::error_code ec;
    const bool local = LocalContentEnabled() && std::filesystem::is_regular_file(root / "local" / "flow" / "graph.json", ec);
    const std::string kFile = local ? "local/flow/graph.json" : "flow/graph.json";
    *out = FlowGraph{};
    if (!local && !std::filesystem::exists(root / "flow" / "graph.json", ec)) return true;
    std::string text;
    if (!ReadContentFile(root, kFile, &text, d)) return false;
    json j;
    if (!ParseJsonText(text, kFile, &j, d)) return false;
    const size_t before = d->items.size();
    try {
        if (!j.is_object() || j.value("schemaVersion", "") != "flow-1") {
            d->Add("SCHEMA_VERSION", kFile, "/schemaVersion", "expected \"flow-1\"");
            return false;
        }
        out->pieceCounts = j.value("pieceCounts", 4);
        const json& ps = j.at("pieces");
        std::map<std::string, int> byId;
        for (size_t i = 0; i < ps.size(); i++) byId[ps[i].at("id").get<std::string>()] = (int)i;
        for (size_t i = 0; i < ps.size(); i++) {
            const json& pj = ps[i];
            const std::string ptr = "/pieces/" + std::to_string(i);
            FlowPiece p;
            p.id = pj.at("id").get<std::string>();
            const std::string mid = pj.at("motion").get<std::string>();
            p.motion = reg.FindMotion(mid);
            if (p.motion < 0) d->Add("UNKNOWN_REFERENCE", kFile, ptr + "/motion", "unknown motion \"" + mid + "\"");
            else if ((int)std::lround(reg.motions[p.motion].durationCounts) != out->pieceCounts)
                d->Add("OUT_OF_RANGE", kFile, ptr + "/motion", "motion \"" + mid + "\" is not pieceCounts long");
            p.recording = pj.value("recording", "");
            p.index = pj.value("index", 0);
            p.energy = pj.value("energy", 0.f);
            p.foot0 = pj.value("foot0", 0);
            p.foot1 = pj.value("foot1", 0);
            p.headingDeg = pj.value("headingDeg", 0.f);
            p.bpm = pj.value("bpm", 0.f);
            if (p.motion >= 0)
                for (const Track& t : reg.motions[p.motion].tracks) {
                    if (t.joint != Joint::Hips || t.keyframes.empty()) continue;
                    if (t.property == "rotationDeg") {
                        p.startYawDeg = t.keyframes.front().value.y;
                        p.endYawDeg = t.keyframes.back().value.y;
                    } else if (t.property == "translationH") {
                        p.endX = t.keyframes.back().value.x - t.keyframes.front().value.x;
                        p.endZ = t.keyframes.back().value.z - t.keyframes.front().value.z;
                    }
                }
            const json& es = pj.at("edges");
            for (size_t k = 0; k < es.size(); k++) {
                const std::string to = es[k].at("to").get<std::string>();
                const auto it = byId.find(to);
                const int join = es[k].value("join", 1);
                if (it == byId.end()) {
                    d->Add("UNKNOWN_REFERENCE", kFile, ptr + "/edges/" + std::to_string(k), "unknown piece \"" + to + "\"");
                    continue;
                }
                if (join != 1 && join != 2) {
                    d->Add("OUT_OF_RANGE", kFile, ptr + "/edges/" + std::to_string(k), "join must be 1 or 2");
                    continue;
                }
                p.edges.push_back({ it->second, es[k].value("dist", 0.f), es[k].value("natural", false), join });
            }
            out->pieces.push_back(std::move(p));
        }
        if (j.contains("styles") && j["styles"].is_object())
            for (auto it = j["styles"].begin(); it != j["styles"].end(); ++it)
                out->styles.push_back({ it.key(), it.value().get<std::vector<std::string>>() });
    } catch (const std::exception& ex) {
        d->Add("SCHEMA", kFile, "", std::string("bad flow graph: ") + ex.what());
    }
    if (d->items.size() != before) { *out = FlowGraph{}; return false; }
    out->Finish();
    return true;
}

void FlowWalker::Reset()
{
    for (int i = 0; i < kRing; i++) { piece_[i] = -1; age_[i] = 0.f; }
    head_ = 0;
}

void FlowWalker::Played(int piece, float counts)
{
    if (!(counts > 0.f) || !std::isfinite(counts)) counts = 0.f;
    for (int i = 0; i < kRing; i++) if (piece_[i] >= 0) age_[i] += counts;
    piece_[head_] = piece;
    age_[head_] = 0.f;
    head_ = (head_ + 1) % kRing;
}

float FlowWalker::Novelty(int piece) const
{
    float best = 1e9f;
    for (int i = 0; i < kRing; i++) if (piece_[i] == piece) best = std::min(best, age_[i]);
    return best < 16.f ? 0.02f : (best < 32.f ? 0.5f : 1.f);   // 0.02 (was 0.05) against the natural bonus 3
}

float FlowWalker::StayCounts(const FlowGraph& g, int current) const
{
    const int n = (int)g.pieces.size();
    if (current < 0 || current >= n) return 0.f;
    // newest first: the plays in a row of current's recording
    const std::string& rec = g.pieces[current].recording;
    int k = 0;
    for (int s = 1; s <= kRing; s++) {
        const int p = piece_[(head_ - s + kRing) % kRing];
        if (p < 0 || p >= n || g.pieces[p].recording != rec) break;
        k++;
    }
    return (float)k * (float)g.pieceCounts;
}

FlowPick FlowWalker::Next(const FlowGraph& g, int current, const std::string& styleId, bool styleLocked,
                          float energyTarget, SeededRandom* rng, float musicBpm) const
{
    const int n = (int)g.pieces.size();
    if (n == 0) return { -1, 1 };
    const bool fromAny = current < 0 || current >= n;
    const int count = fromAny ? n : (int)g.pieces[current].edges.size();
    if (count == 0) return { -1, 1 };
    const bool styleHas = g.StyleHasRecordings(styleId);
    // dance-motion-check (2026-11-25): while the natural successor is there, a jump must be a close join (no farther
    // than kFlowJumpMaxScale x the graph's typical join) - far jumps morphed the limbs (peak ~2x)
    bool hasNatural = false;
    int naturalTo = -1;
    if (!fromAny)
        for (const FlowEdge& e : g.pieces[current].edges) if (e.natural) { hasNatural = true; naturalTo = e.to; break; }
    // p17-flow-tempo: a walk that is outside the style (it started before a style was chosen, or the style changed)
    // may jump back into the style even far - else the natural successor kept it in a hip-hop take for a whole
    // chill-out song (04 music run)
    const bool outOfStyle = !fromAny && styleHas && !g.InStyle(current, styleId);
    // p17-flow-tempo (user 2026-11-26): no jump out of a recording before kFlowMinStayCounts while it goes on
    // (a successor played lately - the walk came round in a loop - does not hold it: novelty lets it leave)
    const bool mustStay = hasNatural && !outOfStyle && Novelty(naturalTo) >= 1.f &&
                          StayCounts(g, current) < kFlowMinStayCounts;
    auto target = [&](int k) { return fromAny ? k : g.pieces[current].edges[k].to; };
    auto score = [&](int k) -> double {
        const int t = target(k);
        const FlowPiece& p = g.pieces[t];
        double s = 1.0;
        if (!fromAny) {
            const FlowEdge& e = g.pieces[current].edges[k];
            if (mustStay && !e.natural) return 0.0;
            if (hasNatural && !e.natural && e.dist > kFlowJumpMaxScale * g.distScale &&
                !(outOfStyle && g.InStyle(e.to, styleId))) return 0.0;
            s *= std::exp(-(double)e.dist / (double)g.distScale) * (e.natural ? (double)kFlowNaturalBonus : 1.0);
        }
        const double de = ((double)p.energy - (double)energyTarget) / (double)kFlowEnergyWidth;
        s *= std::exp(-de * de);
        if (musicBpm > 0.f && p.bpm > 0.f) {
            const double r = std::log((double)musicBpm / (double)p.bpm) / (double)kFlowTempoWidth;
            s *= std::exp(-r * r);
        }
        // a start is in the style; from inside the style, leaving it is rare (0.05; was 0.3 - a chill-out song walked
        // into hip-hop takes); from outside, staying outside keeps 0.3 (the way back is preferred)
        if (!g.InStyle(t, styleId)) s *= (styleLocked || (fromAny && styleHas)) ? 0.0 : (outOfStyle ? 0.3 : 0.05);
        return s * Novelty(t);
    };
    // p17-flow-tempo: outside the style with no edge back into it: re-enter the style (a piece of it, 2-count join),
    // as a locked style does below
    if (outOfStyle) {
        bool anyIn = false;
        for (const FlowEdge& e : g.pieces[current].edges) if (g.InStyle(e.to, styleId)) { anyIn = true; break; }
        if (!anyIn) {
            const FlowPick p = Next(g, -1, styleId, true, energyTarget, rng, musicBpm);
            return { p.piece, 2 };
        }
    }
    // FineDance-style draw: only the kFlowTopK best-scoring edges take part (a weak edge is never drawn; the draw
    // among the best keeps the variety). A start (fromAny) draws over every piece of the style.
    if (!fromAny) {
        int top[kFlowTopK];
        double topS[kFlowTopK];
        int nTop = 0;
        // flow plan Task 8 (ten-minute run: with-drink 09 -> 10 -> 11 -> 09, a loop): a piece played within 16 counts
        // (Novelty < 0.5) takes part only when no other edge scores - pass 0 leaves it out, pass 1 is the fallback
        for (int pass = 0; pass < 2 && nTop == 0; pass++)
            for (int k = 0; k < count; k++) {
                if (pass == 0 && Novelty(target(k)) < 0.5f) continue;
                const double s = score(k);
                if (!(s > 0.0)) continue;
                int at;
                if (nTop < kFlowTopK) at = nTop++;
                else if (s > topS[kFlowTopK - 1]) at = kFlowTopK - 1;
                else continue;
                while (at > 0 && topS[at - 1] < s) { top[at] = top[at - 1]; topS[at] = topS[at - 1]; at--; }
                top[at] = k;
                topS[at] = s;
            }
        if (nTop > 0) {
            double sum = 0;
            for (int i = 0; i < nTop; i++) sum += topS[i];
            const double u = rng->NextUnit() * sum;
            double cum = 0;
            int pick = top[nTop - 1];
            for (int i = 0; i < nTop; i++) {
                cum += topS[i];
                if (cum > u) { pick = top[i]; break; }
            }
            return { g.pieces[current].edges[pick].to, g.pieces[current].edges[pick].joinCounts };
        }
    }
    double sum = 0;
    for (int k = 0; k < count; k++) sum += score(k);
    if (!(sum > 0.0) && !fromAny && styleLocked && styleHas) {
        // every edge leaves the locked style: back into it - a piece of the style, joined over 2 counts
        const FlowPick p = Next(g, -1, styleId, true, energyTarget, rng, musicBpm);
        return { p.piece, 2 };
    }
    if (!(sum > 0.0)) {
        if (fromAny) return { 0, 1 };
        int best = 0;   // every edge leaves the locked style: the closest one
        for (int k = 1; k < count; k++)
            if (g.pieces[current].edges[k].dist < g.pieces[current].edges[best].dist) best = k;
        return { g.pieces[current].edges[best].to, g.pieces[current].edges[best].joinCounts };
    }
    const double u = rng->NextUnit() * sum;
    double cum = 0;
    int pick = count - 1;
    for (int k = 0; k < count; k++) {
        cum += score(k);
        if (cum > u) { pick = k; break; }
    }
    if (fromAny) return { pick, 1 };
    return { g.pieces[current].edges[pick].to, g.pieces[current].edges[pick].joinCounts };
}

}  // namespace dance
