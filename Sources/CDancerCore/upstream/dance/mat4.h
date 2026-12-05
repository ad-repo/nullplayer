// mat4.h
//
// Phase 17 M1: column-major 4x4 matrix helper (like glTF): m[col*4 + row].
// Only what the pose maths needs: TRS, product, transforms, 3x3 inverse, rotation extraction.
#pragma once

#include "dance/quat.h"

namespace dance {

struct Mat4 { float m[16]; };

Mat4 Mat4Identity();
Mat4 Mat4Mul(const Mat4& a, const Mat4& b);                 // a * b (b applied first)
Mat4 Mat4FromTRS(const Vec3& t, const Quat& r, const Vec3& s);
Vec3 Mat4TransformPoint(const Mat4& a, const Vec3& p);
Vec3 Mat4TransformDir(const Mat4& a, const Vec3& v);         // upper 3x3 only
bool Mat3Inverse(const Mat4& a, float out3x3[9]);            // inverse of the upper 3x3, row-major out; false if singular
Quat Mat4Rotation(const Mat4& a);                            // columns normalised, then to a quaternion
bool Mat4ScaleIsUniform(const Mat4& a, float tolerance);     // column lengths within tolerance (relative)

} // namespace dance
