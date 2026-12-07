// bind.cpp
//
// Phase 17 M1: descriptor choice (spec 5.2) and character binding with a compatibility report (5.3, 6.4, 9.1).

#include "dance/bind.h"
#include "dance/motion.h"

#include <algorithm>
#include <cctype>
#include <cmath>

namespace dance {

namespace {

// 5.2 step 4: canonical joint -> Mixamo bone name (without the "mixamorig:" prefix).
const char* MixamoName(Joint j)
{
    switch (j) {
    case Joint::Hips: return "Hips";
    case Joint::Spine: return "Spine";
    case Joint::Chest: return "Spine2";
    case Joint::Neck: return "Neck";
    case Joint::Head: return "Head";
    case Joint::LeftShoulder: return "LeftShoulder";
    case Joint::LeftUpperArm: return "LeftArm";
    case Joint::LeftLowerArm: return "LeftForeArm";
    case Joint::LeftHand: return "LeftHand";
    case Joint::RightShoulder: return "RightShoulder";
    case Joint::RightUpperArm: return "RightArm";
    case Joint::RightLowerArm: return "RightForeArm";
    case Joint::RightHand: return "RightHand";
    case Joint::LeftUpperLeg: return "LeftUpLeg";
    case Joint::LeftLowerLeg: return "LeftLeg";
    case Joint::LeftFoot: return "LeftFoot";
    case Joint::RightUpperLeg: return "RightUpLeg";
    case Joint::RightLowerLeg: return "RightLeg";
    case Joint::RightFoot: return "RightFoot";
    default: return nullptr;
    }
}

int FindByName(const RigModel& rig, const std::string& name)
{
    for (size_t i = 0; i < rig.joints.size(); i++)
        if (rig.joints[i].name == name) return (int)i;
    return -1;
}

int FindClipByName(const RigModel& rig, const std::string& name)
{
    for (size_t i = 0; i < rig.clips.size(); i++)
        if (rig.clips[i].name == name) return (int)i;
    return -1;
}

std::string Lower(std::string s)
{
    for (char& c : s) c = (char)std::tolower((unsigned char)c);
    return s;
}

bool StartsWith(const std::string& s, const std::string& prefix)
{
    return s.size() >= prefix.size() && s.compare(0, prefix.size(), prefix) == 0;
}

bool FiniteJoint(const JointPose& j)
{
    const float v[10] = { j.t.x, j.t.y, j.t.z, j.r.x, j.r.y, j.r.z, j.r.w, j.s.x, j.s.y, j.s.z };
    for (float f : v) if (!std::isfinite(f)) return false;
    return true;
}

// 13.1: every non-finite joint of the neutral pose falls back to its rest pose (identity if that is bad too).
// Returns the model joints that were replaced.
std::vector<int> SanitizeNeutral(const RigModel& rig, Pose* p)
{
    std::vector<int> bad;
    const size_t n = rig.joints.size() < p->local.size() ? rig.joints.size() : p->local.size();
    for (size_t k = 0; k < n; k++) {
        if (FiniteJoint(p->local[k])) continue;
        const RigJoint& rj = rig.joints[k];
        JointPose rest;
        rest.t = rj.restT; rest.r = rj.restR; rest.s = rj.restS;
        if (!FiniteJoint(rest)) { rest.t = Vec3{ 0, 0, 0 }; rest.r = QuatIdentity(); rest.s = Vec3{ 1, 1, 1 }; }
        p->local[k] = rest;
        bad.push_back((int)k);
    }
    return bad;
}

bool Contains(const std::vector<Region>& v, Region r)
{
    return std::find(v.begin(), v.end(), r) != v.end();
}

void SetBone(Character* c, Joint j, const std::string& bone)
{
    c->hasJoint[(int)j] = true;
    c->joints[(int)j].bone = bone;
}

// user 2026-11-26 ("the figure leans to its right, not facing me"): a neutral clip may stand turned - Idle_02 frame 0
// has the hips at -23 and the chest at -12 degrees of yaw - and every dance plays on top of the neutral. The neutral
// itself is left as it is (captured steps were made on it: straightening the hips inside the skeleton moved their kicks
// below the floor); instead the whole figure turns as one body at the output, about the vertical of the hips' parent,
// so that the chest faces the camera as in the rest pose. Sets bc->facing and bc->facingJoint (identity / -1: none).
void ComputeFacing(const RigModel& rig, BoundCharacter* bc)
{
    bc->facing = QuatIdentity();
    bc->facingDeg = 0.f;
    bc->facingJoint = -1;
    bc->neutralHipsYawDeg = 0.f;
    const int n = (int)rig.joints.size();
    const int hips = bc->modelJoint[(int)Joint::Hips];
    const int chest = bc->modelJoint[(int)Joint::Chest];
    if (hips < 0 || chest < 0 || hips >= n || chest >= n || (int)bc->neutral.local.size() < n) return;
    std::vector<Mat4> gn(n, Mat4Identity()), gr(n, Mat4Identity());
    ComputeGlobals(rig, bc->order, bc->neutral, &gn);
    ComputeGlobals(rig, bc->order, RestPose(rig), &gr);
    auto yaw = [](const Mat4& g) {
        const Vec3 f = Mat4TransformDir(g, { 0, 0, 1 });
        return std::atan2(f.x, f.z);
    };
    float dh = yaw(gn[hips]) - yaw(gr[hips]);
    while (dh > 3.14159265f) dh -= 6.2831853f;
    while (dh < -3.14159265f) dh += 6.2831853f;
    bc->neutralHipsYawDeg = std::isfinite(dh) ? dh * 57.29578f : 0.f;
    float d = yaw(gn[chest]) - yaw(gr[chest]);
    while (d > 3.14159265f) d -= 6.2831853f;
    while (d < -3.14159265f) d += 6.2831853f;
    if (!std::isfinite(d) || std::fabs(d) < 0.0087f) return;   // under half a degree: nothing to turn
    const int p = rig.joints[hips].parent;
    const Mat4& pg = (p >= 0) ? gn[p] : rig.rootAncestors;
    float inv[9];
    if (!Mat3Inverse(pg, inv)) return;
    Vec3 up{ inv[1], inv[4], inv[7] };   // the world vertical in the hips' parent frame
    const float len = std::sqrt(up.x * up.x + up.y * up.y + up.z * up.z);
    if (!(len > 1e-6f)) return;
    up = { up.x / len, up.y / len, up.z / len };
    bc->facing = FromAxisAngle(up, -d);
    bc->facingDeg = -d * 57.29578f;
    bc->facingJoint = hips;
}

}  // namespace

BoundCharacter::BoundCharacter() : neutralTime(0)
{
    for (int i = 0; i < (int)Joint::Count; i++) modelJoint[i] = -1;
}

int MixamoMatchCount(const RigModel& rig)
{
    int n = 0;
    for (int i = 0; i < (int)Joint::Count; i++) {
        std::string base = MixamoName((Joint)i);
        if (FindByName(rig, "mixamorig:" + base) >= 0 || FindByName(rig, base) >= 0) n++;
    }
    return n;
}

Character MixamoDescriptor(const RigModel& rig)
{
    Character c;
    c.id = "builtin.mixamo";
    c.fallback = { "clip.idle", "core.sway", "core.head-nod" };
    for (int i = 0; i < (int)Joint::Count; i++) {
        std::string base = MixamoName((Joint)i);
        int k = FindByName(rig, "mixamorig:" + base);
        if (k < 0) k = FindByName(rig, base);
        if (k >= 0) SetBone(&c, (Joint)i, rig.joints[k].name);
    }
    if (FindClipByName(rig, "Idle_02") >= 0) {
        c.neutralClip = "Idle_02";
        c.neutralTime = 0;
    } else {
        c.hasNeutralOffset[(int)Joint::LeftUpperArm] = true;
        c.neutralOffsetDeg[(int)Joint::LeftUpperArm] = { 0, 0, -75 };
        c.hasNeutralOffset[(int)Joint::RightUpperArm] = true;
        c.neutralOffsetDeg[(int)Joint::RightUpperArm] = { 0, 0, 75 };
    }
    return c;
}

Character GenericDescriptor(const RigModel& rig)
{
    Character c;
    c.id = "builtin.generic";
    c.fallback = { "clip.idle", "core.sway", "core.head-nod" };
    for (int i = 0; i < (int)Joint::Count; i++) {
        const std::string id = Lower(JointName((Joint)i));
        for (size_t k = 0; k < rig.joints.size(); k++) {
            const std::string& n = rig.joints[k].name;
            size_t colon = n.rfind(':');
            std::string tail = colon == std::string::npos ? n : n.substr(colon + 1);
            if (Lower(tail) == id) { SetBone(&c, (Joint)i, n); break; }
        }
    }
    return c;
}

DescriptorChoice ChooseDescriptor(const RigModel& rig, const std::string& modelFileName,
                                  const Character* sidecar, const Registry& reg)
{
    DescriptorChoice ch;
    if (sidecar) {
        ch.source = "sidecar";
        ch.desc = *sidecar;
        return ch;
    }
    for (const Character& c : reg.characters) {
        if (!c.matchFile.empty() && c.matchFile == modelFileName) {
            ch.source = "match.file";
            ch.desc = c;
            return ch;
        }
    }
    std::string rootName;
    for (const RigJoint& j : rig.joints)
        if (j.parent < 0) { rootName = j.name; break; }
    if (!rootName.empty()) {
        for (const Character& c : reg.characters) {
            if (!c.matchJointPrefix.empty() && StartsWith(rootName, c.matchJointPrefix)) {
                ch.source = "match.jointPrefix";
                ch.desc = c;
                return ch;
            }
        }
    }
    if (MixamoMatchCount(rig) >= 15) {
        ch.source = "mixamo";
        ch.desc = MixamoDescriptor(rig);
        return ch;
    }
    ch.source = "generic";
    ch.desc = GenericDescriptor(rig);
    return ch;
}

int FindSafeMotion(const Registry& reg, const Character& desc, const std::vector<bool>& motionUsable)
{
    auto usable = [&](int mi) { return mi >= 0 && mi < (int)motionUsable.size() && motionUsable[mi]; };
    for (const std::string& id : desc.fallback) {
        const int mi = reg.FindMotion(id);
        if (usable(mi)) return mi;
    }
    for (const std::string& id : desc.fallback) {
        const int mi = reg.FindMotion(id);
        if (mi < 0) continue;
        for (const std::string& f : reg.motions[mi].fallback) {
            const int fi = reg.FindMotion(f);
            if (usable(fi)) return fi;
        }
    }
    return -1;
}

CompatibilityReport BindCharacter(const RigModel& rig, const Character& desc, const Registry& reg, BoundCharacter* out)
{
    CompatibilityReport rep;
    BoundCharacter bc;
    const size_t n = rig.joints.size();

    // joints
    for (int i = 0; i < (int)Joint::Count; i++) {
        const Joint j = (Joint)i;
        int k = -1;
        if (desc.hasJoint[i]) {
            k = FindByName(rig, desc.joints[i].bone);
            if (k < 0) {
                rep.warnings.push_back(std::string("MISSING_BONE ") + JointName(j) + " " + desc.joints[i].bone);
            } else {
                for (int p = 0; p < i; p++)
                    if (bc.modelJoint[p] == k) {   // defensive: the parser already rejects this
                        rep.warnings.push_back(std::string("DUPLICATE_BONE ") + JointName(j) + " " + desc.joints[i].bone);
                        k = -1;
                        break;
                    }
            }
        }
        bc.modelJoint[i] = k;
        (k >= 0 ? rep.mapped : rep.missing).push_back(j);
    }

    bc.order = ParentFirstOrder(rig);

    // per model joint: canonical joint (first one mapped to it), correction, limits
    std::vector<int> canon(n, -1);
    bc.correction.assign(n, QuatIdentity());
    bc.hasLimits.assign(n, false);
    LimitsDeg wide;
    for (int k = 0; k < 3; k++) { wide.lo[k] = -180; wide.hi[k] = 180; }
    bc.limits.assign(n, wide);
    for (int i = 0; i < (int)Joint::Count; i++) {
        const int k = bc.modelJoint[i];
        if (k < 0) continue;
        if (canon[k] < 0) canon[k] = i;
        bc.correction[k] = desc.joints[i].rotationCorrection;
        bc.hasLimits[k] = desc.joints[i].hasLimits;
        bc.limits[k] = desc.joints[i].limits;
    }

    // regions: nearest mapped ancestor-or-self, else Core (5.1)
    bc.modelRegion.assign(n, Region::Core);
    for (size_t k = 0; k < n; k++) {
        int cur = (int)k;
        for (size_t guard = 0; cur >= 0 && cur < (int)n && guard <= n; guard++) {
            if (canon[cur] >= 0) { bc.modelRegion[k] = RegionOf((Joint)canon[cur]); break; }
            cur = rig.joints[cur].parent;
        }
    }

    // neutral pose: rest -> neutral clip sample (when the rig has that clip) -> neutral.offsets + correction (6.1, 5.2)
    bc.neutral = RestPose(rig);
    bc.neutralClip = desc.neutralClip;
    bc.neutralTime = desc.neutralTime;
    if (!desc.neutralClip.empty()) {
        const int nci = FindClipByName(rig, desc.neutralClip);   // a missing clip is skipped: only some rigs have it
        if (nci >= 0) {
            SampleClip(rig, nci, (double)desc.neutralTime, &bc.neutral);

        }
    }
    std::vector<int> badNeutral = SanitizeNeutral(rig, &bc.neutral);   // before the offsets: they read the parents
    {
        std::vector<Quat> delta(n, QuatIdentity());
        for (int i = 0; i < (int)Joint::Count; i++) {
            const int k = bc.modelJoint[i];
            if (k < 0 || !desc.hasNeutralOffset[i]) continue;
            const Vec3& o = desc.neutralOffsetDeg[i];
            delta[k] = FromEulerDeg(o.x, o.y, o.z);
        }
        if (n > 0)
            {
            std::vector<Mat4> scratch(n, Mat4Identity());   // bind time, not per frame
            ApplyCharacterDeltas(rig, bc.order, delta.data(), nullptr, bc.correction.data(), &bc.neutral, &scratch);
        }
    }
    {
        const std::vector<int> more = SanitizeNeutral(rig, &bc.neutral);   // defensive: offsets on a broken rest
        badNeutral.insert(badNeutral.end(), more.begin(), more.end());
        std::sort(badNeutral.begin(), badNeutral.end());
        badNeutral.erase(std::unique(badNeutral.begin(), badNeutral.end()), badNeutral.end());
        for (int k : badNeutral) rep.warnings.push_back("NONFINITE_NEUTRAL " + rig.joints[k].name);
    }
    if (!(rig.height > 0.0f && rig.height < 3.0e38f)) rep.warnings.push_back("BAD_HEIGHT");   // RigHeight uses 1

    // non-uniform scale warnings (6.4), from the rest pose
    if (n > 0) {
        std::vector<Mat4> g(n, Mat4Identity());
        ComputeGlobals(rig, bc.order, RestPose(rig), &g);
        // one line per code: "<CODE> <first joint> (+N more)"
        int nonUniform = 0, negative = 0;
        std::string firstNonUniform, firstNegative;
        for (size_t k = 0; k < n && k < g.size(); k++) {
            if (!Mat4ScaleIsUniform(g[k], 0.01f)) {
                if (nonUniform++ == 0) firstNonUniform = rig.joints[k].name;
            }
            const float* m = g[k].m;   // column-major: determinant of the upper 3x3
            const float det = m[0] * (m[5] * m[10] - m[9] * m[6])
                            - m[4] * (m[1] * m[10] - m[9] * m[2])
                            + m[8] * (m[1] * m[6] - m[5] * m[2]);
            if (det < 0.0f) {
                if (negative++ == 0) firstNegative = rig.joints[k].name;
            }
        }
        const auto collapsed = [](const char* code, int count, const std::string& first) {
            std::string w = std::string(code) + " " + first;
            if (count > 1) w += " (+" + std::to_string(count - 1) + " more)";
            return w;
        };
        if (nonUniform > 0) rep.warnings.push_back(collapsed("NONUNIFORM_SCALE", nonUniform, firstNonUniform));
        if (negative > 0) rep.warnings.push_back(collapsed("NEGATIVE_SCALE", negative, firstNegative));
    }

    // motions
    const size_t nm = reg.motions.size();
    bc.motionClip.assign(nm, -1);
    bc.motionUsable.assign(nm, false);
    for (size_t m = 0; m < nm; m++) {
        const Motion& mo = reg.motions[m];
        MotionCheck chk;
        chk.id = mo.id;
        chk.usable = false;
        if (mo.kind == "clip") {
            const int ci = FindClipByName(rig, mo.clip);
            if (ci < 0) {
                chk.reason = "MISSING_CLIP " + mo.clip;
            } else {
                const RigClip& rc = rig.clips[ci];
                bool touches = false;
                const std::vector<Region> regs = MotionRegions(mo);
                for (int a : rc.animatedJoints) {
                    if (a < 0 || a >= (int)n) continue;
                    if (regs.empty() || Contains(regs, bc.modelRegion[a])) { touches = true; break; }
                }
                if (!(rc.duration > 0) || !touches) chk.reason = "EMPTY_CLIP " + mo.clip;
                else bc.motionClip[m] = ci;
            }
        }
        if (chk.reason.empty()) {
            std::vector<int> req;
            for (Joint j : mo.requiredJoints) req.push_back((int)j);
            std::sort(req.begin(), req.end());
            for (int j : req) {
                if (bc.modelJoint[j] < 0) {
                    chk.reason = std::string("MISSING_JOINT ") + JointName((Joint)j);
                    break;
                }
            }
        }
        if (chk.reason.empty()) chk.usable = true;
        else bc.motionClip[m] = -1;
        bc.motionUsable[m] = chk.usable;
        rep.motions.push_back(chk);
    }

    // phrases: usable when every primary layer's motion is usable (an unusable accent is dropped later)
    bc.phraseUsable.assign(reg.phrases.size(), false);
    for (size_t p = 0; p < reg.phrases.size(); p++) {
        bool ok = true;
        for (const Layer& ly : reg.phrases[p].layers) {
            if (ly.role != "primary") continue;
            const int mi = reg.FindMotion(ly.motion);
            if (mi < 0 || !bc.motionUsable[mi]) { ok = false; break; }
        }
        bc.phraseUsable[p] = ok;
    }
    for (const Style& s : reg.styles) {
        std::vector<std::string> usable;
        for (const PoolEntry& pe : s.phrasePool) {
            const int pi = reg.FindPhrase(pe.phrase);
            if (pi >= 0 && bc.phraseUsable[pi]) usable.push_back(pe.phrase);
        }
        rep.phrasesPerStyle.push_back(std::make_pair(s.id, usable));
    }

    // status
    bool anyClip = false;
    for (int c : bc.motionClip) if (c >= 0) anyClip = true;
    if (n == 0 || (rep.mapped.empty() && !anyClip)) rep.status = "RIG_UNSUPPORTED";
    else rep.status = "OK";

    bc.safeMotion = FindSafeMotion(reg, desc, bc.motionUsable);
    ComputeFacing(rig, &bc);   // the neutral's chest toward the camera (the output turn; the neutral stays as it is)

    if (out) *out = bc;
    return rep;
}

} // namespace dance
