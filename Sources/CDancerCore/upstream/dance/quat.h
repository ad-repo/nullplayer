// quat.h
//
// Phase 17 M0: quaternion and character-space Euler maths (spec 6.2-6.3).
// Quaternions are [x,y,z,w], Hamilton, unit, rotating column vectors v' = q v q*.
// Character axes: +Y up, +Z front, +X = the figure's left.
// Euler angles are in degrees; FromAxisAngle takes radians. Pure float, no globals.
#pragma once

namespace dance {

struct Vec3 { float x, y, z; };
struct Quat { float x, y, z, w; };   // unit; identity = {0,0,0,1}

Quat  QuatIdentity();
Quat  Mul(const Quat& a, const Quat& b);           // apply b first, then a
Quat  Conjugate(const Quat& q);                    // = inverse for unit q
Quat  Normalize(const Quat& q);                    // zero-length or non-finite -> identity
float Dot(const Quat& a, const Quat& b);
Vec3  Rotate(const Quat& q, const Vec3& v);
Quat  FromAxisAngle(const Vec3& unitAxis, float radians);
Quat  FromEulerDeg(float x, float y, float z);     // qY(y) * qX(x) * qZ(z)
Vec3  ToEulerDeg(const Quat& q);                   // inverse of FromEulerDeg; x in [-90, 90]
// The other Euler triple of the same rotation: (+-180 - x, y + 180, z + 180), y and z wrapped to (-180, 180].
Vec3  EulerAltDeg(const Vec3& e);
// Of ToEulerDeg(q) and its EulerAltDeg, the one with the smaller sum of squares (ties: ToEulerDeg). A pitch beyond
// +-90 (for example [120, 0, 0]) comes back as itself instead of as [60, 180, 180].
Vec3  ToEulerDegNearest(const Quat& q);
Quat  Nlerp(const Quat& a, Quat b, float t);       // flips b when Dot < 0, then normalises
Quat  Slerp(const Quat& a, Quat b, float t);       // flips b when Dot < 0; Nlerp when Dot > 0.9995
Quat  CatmullRom(const Quat& q0, Quat q1, Quat q2, Quat q3, float t);
float AngleBetweenDeg(const Quat& a, const Quat& b);  // 0..180, hemisphere-aware

} // namespace dance
