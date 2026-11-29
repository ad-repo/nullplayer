/* NullPlayer port: the curl that stirs Inkblot's ink (see inkblot.c and filters.c's INKBLOT_MODE).
 * Kept out of filters.c, which is past the 1,000-line limit. */
#ifndef INK_CURL_H
#define INK_CURL_H

#include <math.h>

/* NullPlayer port: Inkblot's stream function is psi = x * g(|x|, y, t), g a sum of travelling
 * sines, x across the mirror line and y along it. Its curl (dpsi/dy, -dpsi/dx) is odd in x
 * across, even along: the two sides of the line move as each other's mirror image, and a curl
 * has no divergence, so ink is stirred into eddies rather than squeezed. Derivatives are
 * analytic: one sin and one cos per term. */
static inline void inkCurl(float x, float y, float t, float *vx, float *vy)
{
    static const float k[3][4] = {   /* d/d|x|, d/dy, d/dt, amplitude */
        { 3.1f,  2.3f,  1.0f, 1.0f },
        { -4.1f, 5.3f,  1.3f, 0.7f },
        { 7.7f,  6.1f, -0.8f, 0.5f },
    };
    float ax = fabsf(x), g = 0.0f, gy = 0.0f, gx = 0.0f;
    int i;
    for (i = 0; i < 3; i++) {
        float p = k[i][0] * ax + k[i][1] * y + k[i][2] * t, c = k[i][3] * cosf(p);
        g += k[i][3] * sinf(p);
        gx += k[i][0] * c;
        gy += k[i][1] * c;
    }
    *vx = 0.004f * x * gy;
    *vy = -0.004f * (g + ax * gx);
}

#endif
