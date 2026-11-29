/* NullPlayer port: the Inkblot effect — see inkblot.h. Original work, not upstream Goom. */
#include "inkblot.h"

#include <math.h>
#include <stdlib.h>
#include "goom_tools.h"

#define TENDRILS 3
#define BLOTS 12
#define BLOT_LIFE 10   /* cycles a blot takes to spread to its full size */
#define PAPER 24       /* feedback below this is clean paper */
#define SOLID 190      /* and above this, solid ink, ramped in over the 32 levels below */
#define RING (1.0f / 14.0f)   /* contour rings per level of fading ink */

typedef struct { float x, y; int drawn; } Tendril;

/* Paper, ink and contour-line colours, 0xRRGGBB: real inks on real papers. */
typedef struct { const char *name; unsigned paper, ink, line; } Scheme;
static const Scheme schemes[INKBLOT_SCHEMES] = {
    { "Black and White", 0xFFFFFF, 0x000000, 0x000000 },
    { "Sepia",           0xEADCC2, 0x3E2716, 0x3E2716 },
    { "Rorschach Red",   0xF2EDE3, 0x1A1714, 0xA3262A },   /* the red of cards II and III */
    { "Cyanotype",       0x1E3F66, 0xF1EDE2, 0xF1EDE2 },   /* white on Prussian blue */
    { "Indigo",          0xE6E0CF, 0x283A63, 0x283A63 },   /* on unbleached cotton */
    { "Oxblood",         0xE8DFCC, 0x5A1A1C, 0x5A1A1C },   /* on bone */
    { "Iron Gall",       0xEFE6CF, 0x26283A, 0x6B4A2B },   /* blue-black, gone brown where it thins */
};

/* A blot: a disc with a ragged rim (or a plain one, for spatter), spreading as it ages. */
typedef struct { float cx, cy, r, s1, s2, s3; int ragged, age, v; } Blot;

struct Inkblot {
    Tendril tendrils[TENDRILS];
    Blot blots[BLOTS];
    int nblots;
    unsigned char *level;   /* the finished frame's ink level, w * h, for the contour pass */
    float t;        /* animation clock, runs faster with the music */
    float beat;     /* 1 on a beat, then decays */
    float phase;    /* the contour rings' phase: they ripple outward as it grows */
    float angle;    /* the mirror line's direction, through the screen's middle */
    float slide;    /* where the swirl's centre sits along the mirror line, in pixels */
    float r00, r01; /* the reflection across the mirror line: cos 2·angle, sin 2·angle */
    int scheme;     /* the colour scheme chosen */
    float colour[3][3];       /* paper, ink and line as shown, easing towards the scheme's */
    guint32 finishedCycle;    /* the cycle last finished: a gap means Inkblot was not showing */
    int flowAge;    /* cycles since the flow last moved on */
};

static float frand (PluginInfo *g) { return (float)goom_irand (g->gRandom, 10000) / 10000.0f; }

static struct Inkblot *state (PluginInfo *g)
{
    struct Inkblot *st = g->update.inkblot;
    if (st != NULL) return st;
    st = calloc (1, sizeof *st);
    if (st == NULL) return NULL;
    st->angle = (float)M_PI / 2;   /* starts as a folded page: the line straight down */
    st->r00 = -1.0f;
    g->update.inkblot = st;
    return st;
}

/* (x, y) reflected across the mirror line, in continuous screen coordinates. */
static void reflect (const struct Inkblot *st, int w, int h, float x, float y, float *mx, float *my)
{
    float dx = x - 0.5f * w, dy = y - 0.5f * h;
    *mx = 0.5f * w + st->r00 * dx + st->r01 * dy;
    *my = 0.5f * h + st->r01 * dx - st->r00 * dy;
}

/* ---- drawing: additive grey. Every shape is drawn twice, as itself and as its reflection,
   each scanned over its own pixels: mirroring single pixels leaves holes when the line slants ---- */

static void put (Pixel *p, int w, int h, int x, int y, int v)
{
    Pixel *q;
    int c;
    if (x < 0 || y < 0 || x >= w || y >= h) return;
    q = &p[y * w + x];
    c = q->channels.r + v;
    q->channels.r = q->channels.g = q->channels.b = (unsigned char)(c > 255 ? 255 : c);
}

static void stroke (Pixel *p, int w, int h, float x0, float y0, float x1, float y1, float thick, int v)
{
    float dx = x1 - x0, dy = y1 - y0, len = sqrtf (dx * dx + dy * dy);
    float nx = len > 0 ? -dy / len : 0, ny = len > 0 ? dx / len : 0;
    int steps = (int)len + 1, t = (int)thick, i, k;
    for (k = -(t / 2); k <= t - 1 - t / 2; k++)
        for (i = 0; i <= steps; i++) {
            float s = (float)i / steps;
            put (p, w, h, (int)floorf (x0 + s * dx + k * nx), (int)floorf (y0 + s * dy + k * ny), v);
        }
}

static void line (const struct Inkblot *st, Pixel *p, int w, int h,
                  float x0, float y0, float x1, float y1, float thick, int v)
{
    float mx0, my0, mx1, my1;
    stroke (p, w, h, x0, y0, x1, y1, thick, v);
    reflect (st, w, h, x0, y0, &mx0, &my0);
    reflect (st, w, h, x1, y1, &mx1, &my1);
    stroke (p, w, h, mx0, my0, mx1, my1, thick, v);
}

static int inside (const Blot *b, float r, float x, float y)
{
    float dx = x - b->cx, dy = y - b->cy;
    if (b->ragged) {
        float a = atan2f (dy, dx);
        r *= 1 + 0.30f * sinf (3 * a + b->s1) + 0.15f * sinf (7 * a + b->s2) + 0.08f * sinf (13 * a + b->s3);
    }
    return dx * dx + dy * dy < r * r;
}

static void draw_blot (const struct Inkblot *st, Pixel *p, int w, int h, const Blot *b, float r, int v)
{
    float R = r * (b->ragged ? 1.55f : 1.0f), cx, cy;
    int pass, x, y;
    for (pass = 0; pass < 2; pass++) {
        if (pass) reflect (st, w, h, b->cx, b->cy, &cx, &cy);
        else { cx = b->cx; cy = b->cy; }
        for (y = (int)(cy - R); y <= (int)(cy + R); y++)
            for (x = (int)(cx - R); x <= (int)(cx + R); x++) {
                float px = x + 0.5f, py = y + 0.5f;
                if (pass) reflect (st, w, h, px, py, &px, &py);
                if (inside (b, r, px, py)) put (p, w, h, x, y, v);
            }
    }
}

static void add_blot (PluginInfo *g, struct Inkblot *st, float cx, float cy, float r, int ragged, int v)
{
    Blot *b;
    if (st->nblots == BLOTS) return;
    b = &st->blots[st->nblots++];
    b->cx = cx; b->cy = cy; b->r = r; b->ragged = ragged; b->v = v; b->age = 0;
    b->s1 = frand (g) * 6.28f; b->s2 = frand (g) * 6.28f; b->s3 = frand (g) * 6.28f;
}

/* A blot and the spatter thrown round it. */
static void splat (PluginInfo *g, struct Inkblot *st, float cx, float cy, float r, int v)
{
    int d;
    add_blot (g, st, cx, cy, r, 1, v);
    for (d = 2 + goom_irand (g->gRandom, 3); d > 0; d--) {
        float a = frand (g) * 6.28f, out = r * (1.3f + frand (g));
        add_blot (g, st, cx + out * cosf (a), cy + out * sinf (a), r * (0.06f + 0.14f * frand (g)), 0, v);
    }
}

static void target (const struct Inkblot *st, float out[3][3])
{
    const Scheme *s = &schemes[st->scheme];
    unsigned c[3] = { s->paper, s->ink, s->line };
    int i;
    for (i = 0; i < 3; i++) {
        out[i][0] = (float)(c[i] >> 16 & 0xFF);
        out[i][1] = (float)(c[i] >> 8 & 0xFF);
        out[i][2] = (float)(c[i] & 0xFF);
    }
}

void inkblot_set_scheme (PluginInfo *g, int index)
{
    struct Inkblot *st = state (g);
    if (st != NULL && index >= 0 && index < INKBLOT_SCHEMES) st->scheme = index;
}

const char *inkblot_scheme_name (int index)
{
    return index >= 0 && index < INKBLOT_SCHEMES ? schemes[index].name : "";
}

void inkblot_scheme_colors (int index, unsigned *paper, unsigned *ink, unsigned *line)
{
    const Scheme *s = index >= 0 && index < INKBLOT_SCHEMES ? &schemes[index] : NULL;
    *paper = s ? s->paper : 0;
    *ink = s ? s->ink : 0;
    *line = s ? s->line : 0;
}

void inkblot_settle (PluginInfo *g, ZoomFilterData *zf)
{
    struct Inkblot *st = state (g);
    if (st == NULL) return;
    zf->middleX = (int)(0.5f * g->screen.width + st->slide * cosf (st->angle));
    zf->middleY = (int)(0.5f * g->screen.height + st->slide * sinf (st->angle));
    zf->inkAngle = st->angle;
    zf->inkTime = st->t * 0.03f;   /* the eddies drift faster with the music */
    zf->kaleidoEffect = 0;
}

int inkblot_flow (PluginInfo *g)
{
    struct Inkblot *st = state (g);
    if (st == NULL || ++st->flowAge < INKBLOT_FLOW_CYCLES) return 0;
    st->flowAge = 0;
    return 1;
}

void inkblot_draw (PluginInfo *g, gint16 data[2][512], Pixel *p)
{
    struct Inkblot *st = state (g);
    int w = g->screen.width, h = g->screen.height, beat = g->sound.timeSinceLastGoom == 0;
    int big = g->sound.timeSinceLastBigGoom == 0, i, n;
    float volume = g->sound.volume, side = 0.5f * (w < h ? w : h), px = 0, py = 0;
    if (st == NULL) return;

    st->beat = beat ? 1.0f : st->beat * 0.85f;
    st->t += 0.2f + 0.5f * volume + 0.4f * st->beat;
    st->phase += 0.03f + 0.06f * st->beat;
    /* the mirror line turns slowly and lurches on the beat; the swirl's centre slides along it */
    st->angle = fmodf (st->angle + 0.003f + 0.008f * st->beat, 2 * (float)M_PI);
    st->r00 = cosf (2 * st->angle);
    st->r01 = sinf (2 * st->angle);
    st->slide = 0.6f * side * sinf (st->t * 0.011f);

    {   /* the waveform as a stroke that roams the page, turning, wider on the beat */
        float cx = w * (0.5f + 0.38f * sinf (st->t * 0.031f)), cy = h * (0.5f + 0.36f * sinf (st->t * 0.023f + 1.0f));
        float phi = st->t * 0.017f, ux = cosf (phi), uy = sinf (phi), len = 0.9f * side;
        n = (int)len;
        for (i = 0; i <= n; i++) {
            float s = 2.0f * i / n - 1.0f, v = 0.25f * side * data[0][i * 511 / n] / 32768.0f * (0.6f + 0.8f * st->beat);
            float x = cx + s * len * ux - v * uy, y = cy + s * len * uy + v * ux;
            if (i) line (st, p, w, h, px, py, x, y, 2.0f, (int)(60 + 120 * st->beat));
            px = x; py = y;
        }
    }

    /* tendrils: points on slow Lissajous orbits over the page, trailing thick strokes */
    for (i = 0; i < TENDRILS; i++) {
        Tendril *td = &st->tendrils[i];
        float t = st->t * (0.10f + 0.03f * i) + i * 2.1f;
        float x = w * (0.5f + 0.45f * sinf (t * 1.3f + i) * cosf (t * 0.37f));
        float y = h * (0.5f + 0.42f * sinf (t * 0.9f + 2.0f * i));
        if (td->drawn) line (st, p, w, h, td->x, td->y, x, y, 2.0f + 4.0f * st->beat, (int)(60 + 140 * fminf (1.0f, volume * 2.0f)));
        td->x = x; td->y = y; td->drawn = 1;
    }

    /* blots on the beat, anywhere on the page; a big hit throws a large one onto the swirl's
       centre. Each spreads out over BLOT_LIFE cycles, laid on a little at a time, so it soaks
       in like ink instead of popping up */
    if (beat)
        for (i = big ? 3 : 2; i > 0; i--)
            splat (g, st, w * (0.05f + 0.9f * frand (g)), h * (0.1f + 0.8f * frand (g)),
                   h * (0.04f + 0.08f * fminf (1.0f, volume * 1.5f)) * (0.6f + 0.6f * frand (g)), 50);
    if (big)
        splat (g, st, 0.5f * w + st->slide * cosf (st->angle), 0.5f * h + st->slide * sinf (st->angle), h * 0.14f, 60);
    for (i = 0; i < st->nblots; ) {
        Blot *b = &st->blots[i];
        float grown = 1.0f - (float)b->age / BLOT_LIFE;
        draw_blot (st, p, w, h, b, b->r * (1.0f - grown * grown * grown), b->v);
        if (++b->age >= BLOT_LIFE) *b = st->blots[--st->nblots];
        else i++;
    }
}

void inkblot_finish (PluginInfo *g, Pixel *frame)
{
    struct Inkblot *st = state (g);
    unsigned char solid[256], colour[2][256][3];
    int band[256];
    int w = g->screen.width, h = g->screen.height, x, y, v, k, c;
    float nx, ny, fade, to[3][3];
    if (st == NULL) return;
    /* the level buffer is full-frame, so it is made here, when Inkblot first shows, not when the
       core is made (which is every menu pick too) */
    if (st->level == NULL && (st->level = malloc ((size_t)w * h)) == NULL) return;
    /* the colours ease to the scheme's over half a second, but start on it when Inkblot comes
       back on screen, rather than fading from whatever it last showed */
    target (st, to);
    for (k = 0; k < 3; k++)
        for (c = 0; c < 3; c++)
            st->colour[k][c] = g->cycle == st->finishedCycle + 1
                ? st->colour[k][c] + (to[k][c] - st->colour[k][c]) * 0.15f : to[k][c];
    st->finishedCycle = g->cycle;
    /* ink amount 0..255 -> paper towards ink, or towards line for a contour pixel */
    for (k = 0; k < 2; k++)
        for (v = 0; v < 256; v++)
            for (c = 0; c < 3; c++)
                colour[k][v][c] = (unsigned char)(st->colour[0][c] + (st->colour[1 + k][c] - st->colour[0][c]) * v / 255.0f);
    /* fresh ink is solid, ramped in so a blot's edge is soft; fading ink is drawn as contour
       lines between its level's bands, which ripple outward as the phase grows. Lines, not
       filled bands: a broad patch at one level would flip black and white all at once */
    for (v = 0; v < 256; v++) {
        solid[v] = (unsigned char)(v <= SOLID - 32 ? 0 : v >= SOLID ? 255 : 255 * (v - SOLID + 32) / 32);
        band[v] = v < PAPER ? -1 : (int)floorf (v * RING + st->phase);
    }
    for (v = 0; v < w * h; v++) {
        Pixel *q = &frame[v];
        int hi = q->channels.r;
        if (q->channels.g > hi) hi = q->channels.g;
        if (q->channels.b > hi) hi = q->channels.b;
        st->level[v] = (unsigned char)hi;
    }
    /* each pixel's ink amount goes in r and whether it is a contour line in g; colour comes last */
    for (y = 0, v = 0; y < h; y++)
        for (x = 0; x < w; x++, v++) {
            int lv = st->level[v], ink = solid[lv], b = band[lv], line = 0;
            if (ink < 255 && b >= 0
                && ((x + 1 < w && band[st->level[v + 1]] != b) || (y + 1 < h && band[st->level[v + w]] != b))) {
                ink = 255;
                line = 1;
            }
            frame[v].channels.r = (unsigned char)ink;
            frame[v].channels.g = (unsigned char)line;
        }
    /* then one side of the line takes its mirror image from the other. A pixel whose image
       falls off screen (the corners, when the line slants) can't be mirrored: it fades to paper
       the further off its image lands, so the unmirrored corners thin out like ink on the page
       instead of hiding the symmetry, and the blot's outline turns with the line */
    nx = -sinf (st->angle);
    ny = cosf (st->angle);
    fade = 1.0f / (0.12f * h);
    for (y = 0; y < h; y++)
        for (x = 0; x < w; x++) {
            Pixel *q = &frame[y * w + x];
            float fx, fy;
            int mx, my;
            reflect (st, w, h, x + 0.5f, y + 0.5f, &fx, &fy);
            mx = (int)floorf (fx);
            my = (int)floorf (fy);
            if (mx < 0 || my < 0 || mx >= w || my >= h) {
                int off = mx < 0 ? -mx : mx >= w ? mx - w + 1 : 0, offY = my < 0 ? -my : my >= h ? my - h + 1 : 0;
                float f = fminf (1.0f, (off > offY ? off : offY) * fade);
                q->channels.r = (unsigned char)(q->channels.r * (1.0f - f));
            }
            else if (nx * (x + 0.5f - 0.5f * w) + ny * (y + 0.5f - 0.5f * h) > 0)
                *q = frame[my * w + mx];
        }
    for (v = 0; v < w * h; v++) {
        const unsigned char *rgb = colour[frame[v].channels.g][frame[v].channels.r];
        frame[v].channels.r = rgb[0];
        frame[v].channels.g = rgb[1];
        frame[v].channels.b = rgb[2];
    }
}

void inkblot_free (PluginInfo *g)
{
    if (g->update.inkblot != NULL) free (g->update.inkblot->level);
    free (g->update.inkblot);
    g->update.inkblot = NULL;
}
