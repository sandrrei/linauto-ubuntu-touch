/* Equalizer for everything the car plays.
 *
 * linauto-session starts "parec" to record the sound for the car. 4-car.sh puts
 * this program first in its PATH: it starts the real parec with the same
 * arguments and filters what that one delivers (16 bit, little endian).
 * Settings: the JSON file in LINAUTO_EQ, "gains":[5 values in dB], looked at
 * again twice a second. Without the file, or with all gains 0, the sound passes
 * unchanged, bit by bit.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <math.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/stat.h>
#include <unistd.h>

#define BANDS 5
#define MAXCH 2
#define LIMIT 12.0              /* dB, up or down */
static const double freq[BANDS] = { 80, 250, 1000, 4000, 10000 };

struct set {
    int flat; double pre;
    double b0[BANDS], b1[BANDS], b2[BANDS], a1[BANDS], a2[BANDS];
    double z1[BANDS][MAXCH], z2[BANDS][MAXCH];
};

/* Audio EQ Cookbook (R. Bristow-Johnson): shelves at the ends, peaks between */
static void design(struct set *s, const double *g, double rate) {
    double top = 0;
    memset(s, 0, sizeof *s); s->flat = 1;
    for (int i = 0; i < BANDS; i++) {
        double A = pow(10, g[i] / 40), w = 2 * M_PI * fmin(freq[i], rate * 0.45) / rate, c = cos(w), b0, b1, b2, a0, a1, a2;
        if (fabs(g[i]) > 0.01) s->flat = 0;
        if (g[i] > top) top = g[i];
        if (i == 0 || i == BANDS - 1) {
            double k = 2 * sqrt(A) * sin(w) / 2 * sqrt(2), d = i ? -1 : 1;   /* slope 1 */
            b0 = A * ((A + 1) - d * (A - 1) * c + k); b1 = d * 2 * A * ((A - 1) - d * (A + 1) * c); b2 = A * ((A + 1) - d * (A - 1) * c - k);
            a0 = (A + 1) + d * (A - 1) * c + k; a1 = -d * 2 * ((A - 1) + d * (A + 1) * c); a2 = (A + 1) + d * (A - 1) * c - k;
        } else {
            double al = sin(w) / (2 * 0.8);
            b0 = 1 + al * A; b1 = -2 * c; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * c; a2 = 1 - al / A;
        }
        s->b0[i] = b0 / a0; s->b1[i] = b1 / a0; s->b2[i] = b2 / a0; s->a1[i] = a1 / a0; s->a2[i] = a2 / a0;
    }
    /* half of the boost comes off the level, the limiter catches the rest */
    s->pre = pow(10, -top / 2 / 20);
}

static inline double run(struct set *s, double x, int c) {
    if (s->flat) return x;
    x *= s->pre;
    for (int i = 0; i < BANDS; i++) {
        double y = s->b0[i] * x + s->z1[i][c];
        s->z1[i][c] = s->b1[i] * x - s->a1[i] * y + s->z2[i][c];
        s->z2[i][c] = s->b2[i] * x - s->a2[i] * y;
        x = y;
    }
    return x;
}

static void load(const char *file, double *g) {
    char t[2048]; size_t n; char *p; FILE *f = file ? fopen(file, "r") : NULL;
    memset(g, 0, BANDS * sizeof *g);
    if (!f) return;
    n = fread(t, 1, sizeof t - 1, f); fclose(f); t[n] = 0;
    if (!(p = strstr(t, "\"gains\"")) || !(p = strchr(p, '['))) return;
    for (int i = 0; i < BANDS; i++) {
        char *e; double v = strtod(++p, &e);
        if (e == p || !isfinite(v)) { memset(g, 0, BANDS * sizeof *g); return; }
        g[i] = fmax(-LIMIT, fmin(LIMIT, v)); p = e; while (*p == ' ') p++;
    }
}

static int put(const char *b, size_t n) {
    while (n) { ssize_t r = write(1, b, n); if (r < 0 && errno == EINTR) continue; if (r <= 0) return 0; b += r; n -= r; }
    return 1;
}

/* the next parec in PATH that is not this program */
static void real(char **argv) {
    struct stat me, st; char *path = strdup(getenv("PATH") ? getenv("PATH") : "/usr/bin"), f[4096];
    stat("/proc/self/exe", &me);
    for (char *d = strtok(path, ":"); d; d = strtok(NULL, ":")) {
        snprintf(f, sizeof f, "%s/parec", d);
        if (stat(f, &st) || (st.st_dev == me.st_dev && st.st_ino == me.st_ino) || access(f, X_OK)) continue;
        execv(f, argv);
    }
    fprintf(stderr, "equalizer: no parec\n"); _exit(127);
}

int main(int argc, char **argv) {
    double rate = 48000; int ch = 2, p[2], raw = 0;
    for (int i = 1; i < argc; i++) {
        if (!strncmp(argv[i], "--rate=", 7)) rate = atof(argv[i] + 7);
        if (!strncmp(argv[i], "--channels=", 11)) ch = atoi(argv[i] + 11);
        if (!strcmp(argv[i], "--format=s16le")) raw = 1;
    }
    if (!raw || ch < 1 || ch > MAXCH || rate < 8000 || pipe(p)) real(argv);   /* not ours: without equalizer */
    pid_t me = getpid(), kid = fork();
    if (kid < 0) real(argv);
    if (!kid) {
        prctl(PR_SET_PDEATHSIG, SIGTERM); if (getppid() != me) _exit(0);
        dup2(p[1], 1); close(p[0]); close(p[1]); real(argv);
    }
    close(p[1]);

    const char *file = getenv("LINAUTO_EQ");
    struct set a, b; struct stat old = {0}, st; double g[BANDS], env = 1, back = 1 - exp(-1 / (0.25 * rate));
    char in[8192]; int16_t s[4096]; size_t have = 0; long left = 0; const size_t frame = 2 * ch;
    if (file) stat(file, &old);
    load(file, g); design(&a, g, rate);
    fprintf(stderr, "equalizer: %.1f %.1f %.1f %.1f %.1f dB\n", g[0], g[1], g[2], g[3], g[4]);
    for (;;) {
        ssize_t r = read(p[0], in + have, sizeof in - have);
        if (r < 0 && errno == EINTR) continue;
        if (r <= 0) break;
        have += r;
        size_t frames = have / frame, bytes = frames * frame; int fade = 0;
        if (!frames) continue;
        if ((left -= frames) <= 0) {
            left = rate / 2; memset(&st, 0, sizeof st); if (file) stat(file, &st);
            if (st.st_ino != old.st_ino || st.st_mtim.tv_sec != old.st_mtim.tv_sec || st.st_mtim.tv_nsec != old.st_mtim.tv_nsec) {
                old = st; load(file, g); design(&b, g, rate); fade = 1;
                fprintf(stderr, "equalizer: %.1f %.1f %.1f %.1f %.1f dB\n", g[0], g[1], g[2], g[3], g[4]);
            }
        }
        if (a.flat && !fade && env > 0.9999) { env = 1; if (!put(in, bytes)) break; }
        else {
            int sound = 0, out = 0;
            memcpy(s, in, bytes);
            for (size_t f = 0; f < frames; f++) {
                double y[MAXCH], peak = 0, k = fade ? (f + 1.0) / frames : 0;
                for (int c = 0; c < ch; c++) {
                    double x = s[f * ch + c]; if (x) sound = 1;
                    y[c] = run(&a, x, c); if (fade) y[c] = y[c] * (1 - k) + run(&b, x, c) * k;
                    peak = fmax(peak, fabs(y[c]));
                }
                env += (1 - env) * back; if (peak * env > 32700) env = 32700 / peak;
                for (int c = 0; c < ch; c++) { long v = lrint(y[c] * env); s[f * ch + c] = v > 32767 ? 32767 : v < -32768 ? -32768 : v; if (s[f * ch + c]) out = 1; }
            }
            if (fade) a = b;
            /* real silence: the stream to the car stops on exact zeros */
            if (!sound && !out) { memset(a.z1, 0, sizeof a.z1); memset(a.z2, 0, sizeof a.z2); }
            if (!put((char *)s, bytes)) break;
        }
        have -= bytes; memmove(in, in + bytes, have);
    }
    kill(kid, SIGTERM);
    return 0;
}
