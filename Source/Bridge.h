#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct {
    float frequency, q, left, right;
} Band;
typedef struct {
    float level, pan, width, delayLeft, delayRight, blend, swap, bypass;
    float room, mix, carrier, beat, tone, noise;
} Mix;
// All calls made on the UI thread. The render callback never touches Swift.
void labUpdate(Mix mix, const Band *eight);
void labDevice(char *name, int capacity, double *rate);
int labStart(int source, const char *path);
void labStop(void);
void labPause(int pause);
int labStatus(void);
// L/R output peaks followed by L/R input peaks, before DSP.
void labMeters(float levels[4], float *spectrum, int count, double *seconds, double *duration);
float labResponse(const Band *eight, double rate, float frequency, int right);
#ifdef __cplusplus
}
#endif
