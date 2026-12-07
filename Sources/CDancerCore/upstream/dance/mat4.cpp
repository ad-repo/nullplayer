// mat4.cpp
//
// Phase 17 M1: column-major 4x4 matrix helper.

#include "dance/mat4.h"
#include <cmath>

namespace dance {

Mat4 Mat4Identity()
{
    Mat4 r = {};
    r.m[0] = r.m[5] = r.m[10] = r.m[15] = 1.0f;
    return r;
}

Mat4 Mat4Mul(const Mat4& a, const Mat4& b)
{
    Mat4 r;
    for (int c = 0; c < 4; ++c)
        for (int row = 0; row < 4; ++row) {
            float s = 0.0f;
            for (int k = 0; k < 4; ++k)
                s += a.m[k * 4 + row] * b.m[c * 4 + k];
            r.m[c * 4 + row] = s;
        }
    return r;
}

Mat4 Mat4FromTRS(const Vec3& t, const Quat& q, const Vec3& s)
{
    const float x = q.x, y = q.y, z = q.z, w = q.w;
    Mat4 r = Mat4Identity();
    r.m[0] = (1 - 2 * (y * y + z * z)) * s.x;
    r.m[1] = (2 * (x * y + z * w)) * s.x;
    r.m[2] = (2 * (x * z - y * w)) * s.x;
    r.m[4] = (2 * (x * y - z * w)) * s.y;
    r.m[5] = (1 - 2 * (x * x + z * z)) * s.y;
    r.m[6] = (2 * (y * z + x * w)) * s.y;
    r.m[8] = (2 * (x * z + y * w)) * s.z;
    r.m[9] = (2 * (y * z - x * w)) * s.z;
    r.m[10] = (1 - 2 * (x * x + y * y)) * s.z;
    r.m[12] = t.x; r.m[13] = t.y; r.m[14] = t.z;
    return r;
}

Vec3 Mat4TransformDir(const Mat4& a, const Vec3& v)
{
    Vec3 r;
    r.x = a.m[0] * v.x + a.m[4] * v.y + a.m[8] * v.z;
    r.y = a.m[1] * v.x + a.m[5] * v.y + a.m[9] * v.z;
    r.z = a.m[2] * v.x + a.m[6] * v.y + a.m[10] * v.z;
    return r;
}

Vec3 Mat4TransformPoint(const Mat4& a, const Vec3& p)
{
    Vec3 r = Mat4TransformDir(a, p);
    r.x += a.m[12]; r.y += a.m[13]; r.z += a.m[14];
    return r;
}

bool Mat3Inverse(const Mat4& a, float out[9])
{
    // row-major element (row, col) = a.m[col*4 + row]
    const float m00 = a.m[0], m01 = a.m[4], m02 = a.m[8];
    const float m10 = a.m[1], m11 = a.m[5], m12 = a.m[9];
    const float m20 = a.m[2], m21 = a.m[6], m22 = a.m[10];
    const float c00 = m11 * m22 - m12 * m21;
    const float c01 = m12 * m20 - m10 * m22;
    const float c02 = m10 * m21 - m11 * m20;
    const float det = m00 * c00 + m01 * c01 + m02 * c02;
    if (!std::isfinite(det) || !(std::fabs(det) > 1e-20f)) return false;
    const float id = 1.0f / det;
    out[0] = c00 * id;
    out[1] = (m02 * m21 - m01 * m22) * id;
    out[2] = (m01 * m12 - m02 * m11) * id;
    out[3] = c01 * id;
    out[4] = (m00 * m22 - m02 * m20) * id;
    out[5] = (m02 * m10 - m00 * m12) * id;
    out[6] = c02 * id;
    out[7] = (m01 * m20 - m00 * m21) * id;
    out[8] = (m00 * m11 - m01 * m10) * id;
    return true;
}

static float ColLen(const Mat4& a, int c)
{
    const float* p = &a.m[c * 4];
    return std::sqrt(p[0] * p[0] + p[1] * p[1] + p[2] * p[2]);
}

Quat Mat4Rotation(const Mat4& a)
{
    float r[3][3];   // r[row][col], columns normalised
    for (int c = 0; c < 3; ++c) {
        float l = ColLen(a, c);
        float il = l > 1e-20f ? 1.0f / l : 0.0f;
        for (int row = 0; row < 3; ++row)
            r[row][c] = a.m[c * 4 + row] * il;
    }
    Quat q;
    const float tr = r[0][0] + r[1][1] + r[2][2];
    if (tr > 0.0f) {
        float s = std::sqrt(tr + 1.0f) * 2.0f;
        q.w = 0.25f * s;
        q.x = (r[2][1] - r[1][2]) / s;
        q.y = (r[0][2] - r[2][0]) / s;
        q.z = (r[1][0] - r[0][1]) / s;
    } else if (r[0][0] > r[1][1] && r[0][0] > r[2][2]) {
        float s = std::sqrt(1.0f + r[0][0] - r[1][1] - r[2][2]) * 2.0f;
        q.w = (r[2][1] - r[1][2]) / s;
        q.x = 0.25f * s;
        q.y = (r[0][1] + r[1][0]) / s;
        q.z = (r[0][2] + r[2][0]) / s;
    } else if (r[1][1] > r[2][2]) {
        float s = std::sqrt(1.0f + r[1][1] - r[0][0] - r[2][2]) * 2.0f;
        q.w = (r[0][2] - r[2][0]) / s;
        q.x = (r[0][1] + r[1][0]) / s;
        q.y = 0.25f * s;
        q.z = (r[1][2] + r[2][1]) / s;
    } else {
        float s = std::sqrt(1.0f + r[2][2] - r[0][0] - r[1][1]) * 2.0f;
        q.w = (r[1][0] - r[0][1]) / s;
        q.x = (r[0][2] + r[2][0]) / s;
        q.y = (r[1][2] + r[2][1]) / s;
        q.z = 0.25f * s;
    }
    return Normalize(q);
}

bool Mat4ScaleIsUniform(const Mat4& a, float tolerance)
{
    const float l0 = ColLen(a, 0), l1 = ColLen(a, 1), l2 = ColLen(a, 2);
    const float mx = std::fmax(l0, std::fmax(l1, l2));
    if (!(mx > 0.0f)) return true;
    const float mn = std::fmin(l0, std::fmin(l1, l2));
    return (mx - mn) <= tolerance * mx;
}

} // namespace dance
