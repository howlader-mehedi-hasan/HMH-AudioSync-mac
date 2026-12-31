#include "../Sources/Render.cpp"
#include <cassert>
#include <cstdio>

int main() {
    ASBus bus(48000,4);
    ASRoute input(bus,48000,0);
    ASPrepareInput(&input,3,false);
    ASAppGain(&input,1,.5f);
    // Residual, Chrome, Spotify, Zoom. HDMI shares Chrome and Spotify.
    uint8_t table[]={0,1,1,0, 0,0,1,0, 0,0,1,0, 0,0,0,1};
    ASRouting(&input,4,table);
    unsigned widths[]={2,2,2,2};
    auto out=ASOutput(&bus,48000,0,4,widths);
    float data[480*8]{}, rendered[480*8]{};
    AudioBufferList src{1,{{8,sizeof data,data}}}, dst{1,{{8,sizeof rendered,rendered}}};
    for (unsigned j=0;j<4;j++) ASSet(&bus,j,.5,0);
    for (unsigned i=0;i<480;i++) {
        float frame[]={.85f,.85f, .32f,0, 0,.24f, -.12f,.06f};
        copy_n(frame,8,data+i*8);
    }
    auto tick=[&](unsigned j) {
        double now=2+j*.01;
        input.capture(&src,llround(now/secondsPerTick));
        out->output(&dst,now);
    };
    for (unsigned j=0;j<25;j++) tick(j);
    auto check=[&](float a,float b,float c,float d,float e,float f,float g,float h){
        float expected[]={a,b,c,d,e,f,g,h};
        for (unsigned i=0;i<480*8;i++) assert(abs(rendered[i]-expected[i%8])<.00001f);
    };
    check(.16,.06,0,.06,0,.06,-.06,.03);
    assert(ASRawPeak(&input,0)==.85f && ASRawPeak(&input,1)==.32f && ASRawPeak(&input,2)==.24f);
    assert(ASRawPeak(&input,3)==.12f && ASRawPeak(&input,4)==0 && ASLevel(&bus)==.32f);
    assert(abs(ASOutputPeak(&bus,0)-.16f)<.00001f && abs(ASOutputPeak(&bus,1)-.06f)<.00001f);
    assert(!ASEffectsActive(&bus,0) && ASFormatErrors(&input)==0);
    AudioBufferList incomplete{1,{{2,sizeof data,data}}};
    input.capture(&incomplete,0);
    assert(ASFormatErrors(&input)==1);
    puts("PASS: simultaneous Chrome + Spotify on HDMI, Spotify on two speakers, isolated Zoom headphones, no residual");
    // Switch Chrome to the headset at unity, leaving both Spotify outputs untouched.
    table[1]=0; table[13]=1;
    ASRouting(&input,4,table);
    tick(25);
    check(0,0,0,.06,0,.06,0,0);
    for (unsigned j=26;j<48;j++) tick(j);
    check(0,.06,0,.06,0,.06,.1,.03);
    ASAppGain(&input,1,0);
    // Account for the output queue and meter release after the actual samples go silent.
    for (unsigned j=48;j<170;j++) tick(j);
    check(0,0,0,0,0,0,.1,.03);
    assert(ASRawPeak(&input,2)==.24f && ASOutputPeak(&bus,1)<.00001f);
    puts("PASS: independent input, mix and rendered levels, mute response, rejected channel layout");
    ASHold(&bus);
    tick(170);
    check(0,0,0,0,0,0,0,0);
    ASClose(out);
    ASResize(&bus,2);
    out=ASOutput(&bus,48000,0,2,widths);
    ASSet(&bus,0,1,0); ASSet(&bus,1,1,0);
    uint8_t defaults[]={1,0,0,0, 0,1,0,0};
    ASRouting(&input,2,defaults);
    for (unsigned j=171;j<195;j++) tick(j);
    check(.85,.85,.32,0,0,0,0,0);
    // A call and music share room 0, while room 1 only receives music.
    uint8_t duck[]={0,2,3,0, 0,0,3,0};
    ASAppGain(&input,1,.5f);
    ASRouting(&input,2,duck);
    for (unsigned j=195;j<245;j++) tick(j);
    check(.32,.03,0,.12,0,0,0,0);
    assert(ASDucking(&bus,0) && !ASDucking(&bus,1));
    assert(ASContribution(&input,0,0)>.31f && ASContribution(&input,1,0)==0);
    assert(ASContribution(&input,0,1)<.031f && ASContribution(&input,1,1)>.119f);
    ASAppGain(&input,0,0);
    for (unsigned j=245;j<350;j++) tick(j);
    check(0,.12,0,.12,0,0,0,0);
    assert(!ASDucking(&bus,0) && !ASDucking(&bus,1));
    ASRouting(&input,2,defaults);
    assert(ASContribution(&input,0,1)==0 && ASContribution(&input,2,99)==0);
    puts("PASS: per-room duck attack/hold/release, muted trigger, isolated contribution meters");
    ASClose(out);
    puts("PASS: hot routing drops stale data, unaffected outputs continue, isolated mute, hold, resize, default residual");
}
