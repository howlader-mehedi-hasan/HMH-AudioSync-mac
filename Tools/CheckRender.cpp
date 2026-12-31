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
