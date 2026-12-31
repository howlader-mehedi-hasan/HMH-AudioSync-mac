// Diagnostic-only sink. Feed the production renderer in memory, never open a hardware output.
#include "../Sources/Render.cpp"
extern "C" void measureStereo(ASRoute *out, float *peaks) {
    float rendered[480*4]{};
    AudioBufferList dst{1,{{4,sizeof rendered,rendered}}};
    for (int i=0;i<4;i++) peaks[i]=0;
    for (int j=0;j<16;++j) {
        out->output(&dst,ASClock());
        if (j>=10) for (int i=0;i<480*4;i++) peaks[i%4]=max(peaks[i%4],abs(rendered[i]));
        this_thread::sleep_for(chrono::milliseconds(10));
    }
}

// Real HAL output clocks, zero-filled hardware buffers. Generated test samples
// are written only to a separate fixed-size stereo scratch buffer.
static OSStatus silentMeter(AudioDeviceID,const AudioTimeStamp *now,const AudioBufferList *,
                            const AudioTimeStamp *,AudioBufferList *out,const AudioTimeStamp *,void *ctx) {
    if (!out) return noErr;
    for (unsigned j=0;j<out->mNumberBuffers;j++) {
        auto &buf=out->mBuffers[j];
        if (buf.mData) memset(buf.mData,0,buf.mDataByteSize);
    }
    auto n=lane(out,0).frames;
    if (!n || n>8192) return noErr;
    float scratch[8192*2];
    AudioBufferList copy{1,{{2,UInt32(n*2*sizeof(float)),scratch}}};
    static_cast<ASRoute*>(ctx)->output(&copy,now->mHostTime*secondsPerTick);
    return noErr;
}
extern "C" OSStatus startSilentMeter(ASRoute *route,AudioDeviceID device) {
    return route->open(device,silentMeter,route,true);
}
