#include "../Sources/Render.cpp"
#include <cassert>
#include <cstdio>

int main(int argc, char**) {
    constexpr unsigned n=480, rate=48000;
    ASBus bus(rate,3);
    unsigned widths[]={2,2,2};
    auto *route=ASOutput(&bus,rate,0,3,widths);
    ASRoute tap(bus,rate,0);
    float in[n*2], out[n*6];
    AudioBufferList src{1,{{2,sizeof in,in}}}, dst{1,{{6,sizeof out,out}}};
    ASSet(&bus,0,.5,0);
    ASSet(&bus,1,.25,20);
    ASSet(&bus,2,0,10);
    for (int i=0;i<55;++i) {
        fill_n(in,2*n,0.f);
        if (i==20) { in[200]=.8f; in[201]=-.8f; }
        U64 at=llround((2+i*.01)/secondsPerTick);
        tap.capture(&src,at);
        route->output(&dst,at*secondsPerTick);
        if (i==31) { assert(abs(out[600]-.4f)<.001); assert(abs(out[601]+.4f)<.001); }
        if (i==33) { assert(abs(out[602]-.2f)<.001); assert(abs(out[603]+.2f)<.001); }
        for (unsigned j=0;j<n;++j) {
            assert(out[j*6+4]==0 && out[j*6+5]==0);
            if (i!=31) assert(abs(out[j*6])<.001);
            if (i!=33) assert(abs(out[j*6+2])<.001);
        }
    }
    ASPing(&bus,1,3,3,false);
    ASCalibrating(&bus,true);
    ASPing(&bus,1,3,3,false);
    route->output(&dst,3.01);
    float peak=0;
    for (unsigned j=0;j<n;++j) {
        assert(out[j*6]==0 && out[j*6+4]==0);
        peak=max(peak,abs(out[j*6+2]));
    }
    assert(peak>.04);
    ASCalibrating(&bus,false);
    ASClose(route);
    assert(ASOutput(&bus,rate,2,3,widths)==nullptr);
    puts("PASS: distinct stereo channels, volume ratio, mute, delay, room-specific chirps");
    ASBus other(rate,2);
    ASRoute producer(other,rate,0);
    auto a=ASOutput(&other,44100,0,1,widths), b=ASOutput(&other,48000,1,1,widths);
    ASSet(&other,0,.6,0); ASSet(&other,1,.6,0);
    float small[441*2], full[480*2];
    AudioBufferList f{1,{{2,sizeof small,small}}}, g{1,{{2,sizeof full,full}}};
    for (unsigned i=0;i<n;++i) in[2*i]=in[2*i+1]=float(sin(i*2*M_PI/48.));
    unsigned steps=argc>1?720000:1000;
    double t1=0,t2=0;
    for (unsigned i=0;i<steps;++i) {
        double t=i*.01;
        producer.capture(&src,llround((t+10)/secondsPerTick));
        while (t1<=t) { a->output(&f,10+t1); t1+=.010001; }
        while (t2<=t) { b->output(&g,10+t2); t2+=.009999; }
        if (i>200) {
            assert(abs((a->cursor-b->cursor)/rate-(t1-t2))<.001);
            assert(isfinite(small[0]) && isfinite(full[0]));
        }
    }
    assert(a->resets==0 && b->resets==0);
    printf("PASS: %u simulated seconds of 44.1/48 kHz drift, opposing 100 ppm clocks, <1 ms relative cursor error, no hard resets\n", steps/100);
    ASClose(a); ASClose(b);
}
