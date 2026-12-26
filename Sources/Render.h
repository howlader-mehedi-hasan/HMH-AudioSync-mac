#pragma once
#include <CoreAudio/CoreAudio.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct ASBus ASBus;
typedef struct ASRoute ASRoute;
typedef struct ASMic ASMic;
ASBus *ASCreate(double captureRate, uint32_t rooms);
void ASDestroy(ASBus *);
void ASResize(ASBus *, uint32_t rooms);
double ASLastSignal(ASBus *, uint32_t room);
void ASSet(ASBus *, uint32_t room, float gain, double delayMS);
void ASCalibrating(ASBus *, bool enabled);
void ASPing(ASBus *, int room, double time, int count, bool delayed);
double ASClock(void);
float ASLevel(ASBus *);
uint64_t ASCaptured(ASBus *);
ASRoute *ASInput(ASBus *);
ASRoute *ASOutput(ASBus *, double rate, uint32_t first, uint32_t count, const uint32_t *channels);
OSStatus ASStart(ASRoute *, AudioDeviceID device);
void ASClose(ASRoute *);
uint64_t ASFrames(ASRoute *);
uint32_t ASResets(ASRoute *);
ASMic *ASOpenMic(double rate);
OSStatus ASStartMic(ASMic *, AudioDeviceID device);
void ASStopMic(ASMic *);
uint32_t ASMicCount(ASMic *);
double ASMicTime(ASMic *);
const float *ASMicSamples(ASMic *);
void ASCloseMic(ASMic *);
void ASChirp(float *dst, uint32_t frames, double rate);

#ifdef __cplusplus
}
#endif
