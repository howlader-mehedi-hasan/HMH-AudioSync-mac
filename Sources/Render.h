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
void ASSetTone(ASBus *, uint32_t index, double rate, bool enabled, float boost, float bass, const float *db, float balance, bool night, float intensity);
void ASCalibrating(ASBus *, bool enabled);
void ASPing(ASBus *, int room, double time, int count, bool delayed);
double ASClock(void);
float ASLevel(ASBus *);
float ASRawPeak(ASRoute *, uint32_t pair);
float ASOutputPeak(ASBus *, uint32_t index);
bool ASEffectsActive(ASBus *, uint32_t index);
uint32_t ASFormatErrors(ASRoute *);
uint64_t ASCaptured(ASBus *);
ASRoute *ASInput(ASBus *);
// Dedicated live input bus. Configure before starting any of its I/O callbacks.
ASRoute *ASMonitorInput(ASBus *, uint32_t channels, double bufferSeconds);
void ASMonitorGain(ASRoute *, float linear);
void ASPrepareInput(ASRoute *, uint32_t count, bool waiting);
void ASAppGain(ASRoute *, uint32_t index, float gain);
// 0 blocked, 1 normal, 2 priority trigger, 3 duckable music.
float ASContribution(ASRoute *, uint32_t room, uint32_t stem);
bool ASDucking(ASBus *, uint32_t room);
void ASRouting(ASRoute *, uint32_t rooms, const uint8_t *matrix);
void ASHold(ASBus *);
void ASActivateInput(ASRoute *);
ASRoute *ASOutput(ASBus *, double rate, uint32_t first, uint32_t count, const uint32_t *channels);
void ASRenderPhone(ASRoute *, float *stereo, uint32_t count);
bool ASSetPair(ASRoute *, uint32_t room, uint32_t left, uint32_t right);
void ASInvalidate(ASRoute *);
bool ASInvalidated(ASRoute *);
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
