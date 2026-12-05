// pose.cpp
//
// Phase 17 M1: character-space pose maths (spec 6.4).

#include "dance/pose.h"

namespace dance {

Pose RestPose(const RigModel& rig)
{
    Pose p;
    p.local.resize(rig.joints.size());
    for (size_t i = 0; i < rig.joints.size(); ++i) {
        p.local[i].t = rig.joints[i].restT;
        p.local[i].r = rig.joints[i].restR;
        p.local[i].s = rig.joints[i].restS;
    }
    return p;
}

static bool IsIdentityQ(const Quat& q) { return q.x == 0.0f && q.y == 0.0f && q.z == 0.0f && q.w == 1.0f; }

static const Mat4& ParentGlobal(const RigModel& rig, const std::vector<Mat4>& g, int parent)
{
    if (parent < 0 || parent >= (int)g.size()) return rig.rootAncestors;
    return g[parent];
}

void ApplyCharacterDeltas(const RigModel& rig, const std::vector<int>& order,
                          const Quat* rotDelta, const Vec3* transH, const Quat* correction,
                          Pose* pose, std::vector<Mat4>* globals)
{
    const size_t n = rig.joints.size();
    if (!pose || !globals || pose->local.size() < n || globals->size() < n) return;   // guard: nothing is touched
    std::vector<Mat4>& g = *globals;
    for (size_t k = 0; k < order.size(); ++k) {
        const int j = order[k];
        if (j < 0 || j >= (int)n) continue;
        const Mat4& gp = ParentGlobal(rig, g, rig.joints[j].parent);
        JointPose& jp = pose->local[j];

        // Skipping identity inputs keeps "no delta" bit-exact with the rest pose.
        const bool hasDelta = rotDelta && !IsIdentityQ(rotDelta[j]);
        const bool hasCorr = correction && !IsIdentityQ(correction[j]);
        if (hasDelta || hasCorr) {
            Quat r = jp.r;
            if (hasCorr) r = Mul(Mul(correction[j], r), Conjugate(correction[j]));
            if (hasDelta) {
                Quat P = Mat4Rotation(gp);
                r = Mul(Mul(Mul(Conjugate(P), rotDelta[j]), P), r);
            }
            jp.r = Normalize(r);
        }
        if (transH && (transH[j].x != 0.0f || transH[j].y != 0.0f || transH[j].z != 0.0f)) {
            float inv[9];
            if (Mat3Inverse(gp, inv)) {
                const float H = RigHeight(rig);
                const Vec3 d = { transH[j].x * H, transH[j].y * H, transH[j].z * H };
                jp.t.x += inv[0] * d.x + inv[1] * d.y + inv[2] * d.z;
                jp.t.y += inv[3] * d.x + inv[4] * d.y + inv[5] * d.z;
                jp.t.z += inv[6] * d.x + inv[7] * d.y + inv[8] * d.z;
            }
        }
        g[j] = Mat4Mul(gp, Mat4FromTRS(jp.t, jp.r, jp.s));
    }
}

void ComputeGlobals(const RigModel& rig, const std::vector<int>& order, const Pose& pose, std::vector<Mat4>* globals)
{
    const size_t n = rig.joints.size();
    if (!globals || pose.local.size() < n || globals->size() < n) return;   // guard: nothing is touched
    std::vector<Mat4>& g = *globals;
    for (size_t k = 0; k < order.size(); ++k) {
        const int j = order[k];
        if (j < 0 || j >= (int)n) continue;
        const Mat4& gp = ParentGlobal(rig, g, rig.joints[j].parent);
        const JointPose& jp = pose.local[j];
        g[j] = Mat4Mul(gp, Mat4FromTRS(jp.t, jp.r, jp.s));
    }
}

static float Clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

static bool Inside(const Vec3& e, const LimitsDeg& lim)
{
    return e.x >= lim.lo[0] && e.x <= lim.hi[0] && e.y >= lim.lo[1] && e.y <= lim.hi[1] &&
           e.z >= lim.lo[2] && e.z <= lim.hi[2];
}

static Vec3 ClampE(const Vec3& e, const LimitsDeg& lim)
{
    return Vec3{ Clampf(e.x, lim.lo[0], lim.hi[0]), Clampf(e.y, lim.lo[1], lim.hi[1]), Clampf(e.z, lim.lo[2], lim.hi[2]) };
}

bool WithinLimits(const Quat& relative, const LimitsDeg& lim)
{
    const Vec3 e = ToEulerDeg(relative);
    return Inside(e, lim) || Inside(EulerAltDeg(e), lim);
}

Quat LimitRelativeRotation(const Quat& relative, const LimitsDeg& lim)
{
    const Vec3 e = ToEulerDeg(relative);
    if (Inside(e, lim)) return FromEulerDeg(e.x, e.y, e.z);
    const Vec3 alt = EulerAltDeg(e);
    if (Inside(alt, lim)) return FromEulerDeg(alt.x, alt.y, alt.z);
    // clamp the natural reading (the triple nearer to neutral): a pitch of 120 under x <= 30 becomes 30, not the
    // flipped [30, 180, 180]
    const float se = e.x * e.x + e.y * e.y + e.z * e.z, sa = alt.x * alt.x + alt.y * alt.y + alt.z * alt.z;
    const Vec3 c = ClampE(sa < se ? alt : e, lim);
    return FromEulerDeg(c.x, c.y, c.z);
}

Vec3 ClampAccentDeg(const Vec3& v, float weight, float maxDeg)
{
    Vec3 r = { Clampf(v.x * weight, -maxDeg, maxDeg),
               Clampf(v.y * weight, -maxDeg, maxDeg),
               Clampf(v.z * weight, -maxDeg, maxDeg) };
    return r;
}

} // namespace dance
