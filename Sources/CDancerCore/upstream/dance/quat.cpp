// quat.cpp
//
// Phase 17 M0: quaternion and character-space Euler maths.

#include "dance/quat.h"
#include <cmath>

namespace dance {

static const float kPi = 3.14159265358979323846f;
static const float kRadToDeg = 180.0f / kPi;
static const float kDegToRad = kPi / 180.0f;

Quat QuatIdentity() { Quat q = { 0.0f, 0.0f, 0.0f, 1.0f }; return q; }

Quat Mul(const Quat& a, const Quat& b)
{
    Quat r;
    r.w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z;
    r.x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y;
    r.y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x;
    r.z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w;
    return r;
}

Quat Conjugate(const Quat& q) { Quat r = { -q.x, -q.y, -q.z, q.w }; return r; }

float Dot(const Quat& a, const Quat& b) { return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w; }

Quat Normalize(const Quat& q)
{
    float n2 = Dot(q, q);
    if (!std::isfinite(n2) || n2 <= 0.0f)
        return QuatIdentity();
    float inv = 1.0f / std::sqrt(n2);
    Quat r = { q.x * inv, q.y * inv, q.z * inv, q.w * inv };
    return r;
}

Vec3 Rotate(const Quat& q, const Vec3& v)
{
    // v' = v + 2w(u x v) + 2 u x (u x v), u = (x,y,z)
    float cx = q.y * v.z - q.z * v.y;
    float cy = q.z * v.x - q.x * v.z;
    float cz = q.x * v.y - q.y * v.x;
    float dx = q.y * cz - q.z * cy;
    float dy = q.z * cx - q.x * cz;
    float dz = q.x * cy - q.y * cx;
    Vec3 r = { v.x + 2.0f * (q.w * cx + dx),
               v.y + 2.0f * (q.w * cy + dy),
               v.z + 2.0f * (q.w * cz + dz) };
    return r;
}

Quat FromAxisAngle(const Vec3& a, float radians)
{
    float h = 0.5f * radians;
    float s = std::sin(h);
    Quat q = { a.x * s, a.y * s, a.z * s, std::cos(h) };
    return q;
}

Quat FromEulerDeg(float x, float y, float z)
{
    Vec3 ax = { 1, 0, 0 }, ay = { 0, 1, 0 }, az = { 0, 0, 1 };
    Quat qx = FromAxisAngle(ax, x * kDegToRad);
    Quat qy = FromAxisAngle(ay, y * kDegToRad);
    Quat qz = FromAxisAngle(az, z * kDegToRad);
    return Mul(qy, Mul(qx, qz));
}

Vec3 ToEulerDeg(const Quat& qIn)
{
    Quat q = Normalize(qIn);
    // Elements (row, column) of the column-vector rotation matrix.
    float r12 = 2.0f * (q.y * q.z - q.x * q.w);
    float r02 = 2.0f * (q.x * q.z + q.y * q.w);
    float r22 = 1.0f - 2.0f * (q.x * q.x + q.y * q.y);
    float r10 = 2.0f * (q.x * q.y + q.z * q.w);
    float r11 = 1.0f - 2.0f * (q.x * q.x + q.z * q.z);
    float r20 = 2.0f * (q.x * q.z - q.y * q.w);
    float r00 = 1.0f - 2.0f * (q.y * q.y + q.z * q.z);

    // x = asin(-r12), written as atan2 against the horizontal part: asin loses
    // about 0.03 degrees of float precision within 0.001 degrees of +-90.
    Vec3 e;
    float h = std::sqrt(r02 * r02 + r22 * r22);   // cos(x)
    e.x = std::atan2(-r12, h) * kRadToDeg;
    if (h > 1e-6f)
        e.y = std::atan2(r02, r22) * kRadToDeg;
    else
        e.y = std::atan2(-r20, r00) * kRadToDeg;   // gimbal: z is folded into y

    // z from the residual rotation: q = qY(y) * qX(x) * qZ(z).
    Quat yx = Mul(FromAxisAngle(Vec3{ 0, 1, 0 }, e.y * kDegToRad),
                  FromAxisAngle(Vec3{ 1, 0, 0 }, e.x * kDegToRad));
    Quat rz = Mul(Conjugate(yx), q);
    float z = 2.0f * std::atan2(rz.z, rz.w) * kRadToDeg;
    if (z > 180.0f) z -= 360.0f;
    else if (z <= -180.0f) z += 360.0f;
    e.z = z;
    return e;
}

static float Wrap180(float a)
{
    a = std::fmod(a, 360.0f);
    if (a > 180.0f) a -= 360.0f;
    else if (a <= -180.0f) a += 360.0f;
    return a;
}

Vec3 EulerAltDeg(const Vec3& e)
{
    // qY(y + 180) qX(180 - x) qZ(z + 180) = qY(y) qX(x) qZ(z): qY(180) qX(180 - x) qZ(180) = qX(x)
    Vec3 r;
    r.x = (e.x >= 0.0f ? 180.0f : -180.0f) - e.x;
    r.y = Wrap180(e.y + 180.0f);
    r.z = Wrap180(e.z + 180.0f);
    return r;
}

Vec3 ToEulerDegNearest(const Quat& q)
{
    const Vec3 a = ToEulerDeg(q);
    const Vec3 b = EulerAltDeg(a);
    const float sa = a.x * a.x + a.y * a.y + a.z * a.z, sb = b.x * b.x + b.y * b.y + b.z * b.z;
    return sb < sa ? b : a;
}

static Quat Negated(const Quat& q) { Quat r = { -q.x, -q.y, -q.z, -q.w }; return r; }

Quat Nlerp(const Quat& a, Quat b, float t)
{
    if (Dot(a, b) < 0.0f) b = Negated(b);
    Quat r = { a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t,
               a.z + (b.z - a.z) * t, a.w + (b.w - a.w) * t };
    return Normalize(r);
}

Quat Slerp(const Quat& a, Quat b, float t)
{
    float d = Dot(a, b);
    if (d < 0.0f) { b = Negated(b); d = -d; }
    if (d > 0.9995f)
        return Nlerp(a, b, t);
    float theta = std::acos(d);
    float sinT = std::sin(theta);
    float wa = std::sin((1.0f - t) * theta) / sinT;
    float wb = std::sin(t * theta) / sinT;
    Quat r = { a.x * wa + b.x * wb, a.y * wa + b.y * wb,
               a.z * wa + b.z * wb, a.w * wa + b.w * wb };
    return Normalize(r);
}

Quat CatmullRom(const Quat& q0, Quat q1, Quat q2, Quat q3, float t)
{
    if (Dot(q0, q1) < 0.0f) q1 = Negated(q1);
    if (Dot(q1, q2) < 0.0f) q2 = Negated(q2);
    if (Dot(q2, q3) < 0.0f) q3 = Negated(q3);
    float t2 = t * t, t3 = t2 * t;
    const float p0[4] = { q0.x, q0.y, q0.z, q0.w };
    const float p1[4] = { q1.x, q1.y, q1.z, q1.w };
    const float p2[4] = { q2.x, q2.y, q2.z, q2.w };
    const float p3[4] = { q3.x, q3.y, q3.z, q3.w };
    float o[4];
    for (int i = 0; i < 4; ++i)
        o[i] = 0.5f * ((2.0f * p1[i]) + (-p0[i] + p2[i]) * t +
                       (2.0f * p0[i] - 5.0f * p1[i] + 4.0f * p2[i] - p3[i]) * t2 +
                       (-p0[i] + 3.0f * p1[i] - 3.0f * p2[i] + p3[i]) * t3);
    Quat r = { o[0], o[1], o[2], o[3] };
    return Normalize(r);
}

float AngleBetweenDeg(const Quat& a, const Quat& b)
{
    // Angle of the relative rotation conj(a)*b via atan2: acos(Dot) loses about
    // 0.05 degrees of float precision for nearly equal quaternions.
    Quat r = Mul(Conjugate(a), b);
    float vlen = std::sqrt(r.x * r.x + r.y * r.y + r.z * r.z);
    return 2.0f * std::atan2(vlen, std::fabs(r.w)) * kRadToDeg;
}

} // namespace dance
