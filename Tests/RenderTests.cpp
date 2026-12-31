#include "../Sources/Render.cpp"
#include <cassert>
#include <cstdio>

int main(int argc, char**) {
    constexpr unsigned n=480, rate=48000;
    {
        ASBus mix(rate,1);
        ASRoute input(mix,rate,0);
        ASPrepareInput(&input,2,true);
        ASAppGain(&input,0,.5f);
        ASAppGain(&input,1,0);
        float channels[n*6];
        for (unsigned i=0;i<n;++i) {
            float frame[]={.1f,.1f,.4f,0,0,.6f};
            copy_n(frame,6,channels+6*i);
        }
        AudioBufferList stems{1,{{6,sizeof channels,channels}}};
        input.capture(&stems,1);
        assert(mix.written==0 && ASFrames(&input)>0);
        ASActivateInput(&input);
        input.capture(&stems,2);
        Stereo x=mix.read(42,n);
        assert(abs(x.l-.3f)<1e-5 && abs(x.r-.1f)<1e-5);
        ASAppGain(&input,0,0); ASAppGain(&input,1,.25f);
        input.capture(&stems,3);
        x=mix.read(2*n-5,2*n);
        assert(abs(x.l-.1f)<1e-5 && abs(x.r-.25f)<1e-5);
        puts("PASS: capture warmup, residual once, independent app levels, live mute swap");
    }
    {
        ASBus monitor(rate,2);
        assert(!ASMonitorInput(&monitor,0,.032));
        auto mic=ASMonitorInput(&monitor,1,.032);
        assert(mic && monitor.queueSeconds==.032);
        ASMonitorGain(mic,2);
        unsigned pair[]={2};
        auto one=ASOutput(&monitor,48000,0,1,pair);
        auto two=ASOutput(&monitor,44100,1,1,pair);
        ASSet(&monitor,0,1,0);
        ASSet(&monitor,1,.5,12);
        float voice[n],a[2*n]{},b[2*441]{};
        fill_n(voice,n,.13f);
        AudioBufferList in{1,{{1,sizeof voice,voice}}}, out1{1,{{2,sizeof a,a}}},out2{1,{{2,sizeof b,b}}};
        for (int j=0;j<45;++j) {
            auto t=5+j*.01;
            mic->capture(&in,llround(t/secondsPerTick));
            one->output(&out1,t);
            two->output(&out2,t);
        }
        for (auto v:a) assert(abs(v-.26f)<1e-5);
        for (auto v:b) assert(abs(v-.13f)<1e-5);
        assert(ASRawPeak(mic,0)==.13f);
        ASSet(&monitor,0,0,0);
        for (int j=45;j<54;++j) {
            auto t=5+j*.01;
            mic->capture(&in,llround(t/secondsPerTick));
            one->output(&out1,t);
        }
        for (auto v:a) assert(v==0);
        ASClose(one); ASClose(two); ASClose(mic);
        puts("PASS: live mono input x2 gain on 48/44.1 kHz stereo outputs, independent levels, delay and mute");
        ASBus linked(rate,1);
        auto interface=ASMonitorInput(&linked,4,.032);
        ASMonitorGain(interface,4);
        float values[4*n]{};
        for(unsigned i=0;i<n;i++) {
            values[i*4]=.6f; values[i*4+1]=-.3f; values[i*4+2]=1; values[i*4+3]=1;
        }
        AudioBufferList channels{1,{{4,sizeof values,values}}};
        for(int j=0;j<35;j++) interface->capture(&channels,j);
        auto sample=linked.read(34*n+30,35*n);
        assert(abs(sample.l-.8f)<1e-5 && abs(sample.r+.4f)<1e-5);
        values[0]=NAN;
        interface->capture(&channels,36);
        sample=linked.read(35*n,36*n);
        assert(sample.l==0 && sample.r==0);
        ASInvalidate(interface);
        interface->capture(&channels,37);
        assert(ASCaptured(&linked)==36*n);
        ASClose(interface);
        puts("PASS: input monitor selects first stereo pair, linked peak limit, nonfinite rejection and invalidation");
    }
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
    // Six-channel display with a preferred stereo pair, then USB mono and Bluetooth stereo.
    unsigned layout[]={6,1,2};
    auto multi=ASOutput(&bus,rate,0,3,layout);
    assert(multi && ASSetPair(multi,0,4,2));
    assert(!ASSetPair(multi,0,2,2) && !ASSetPair(multi,0,1,6));
    float wide[n*9];
    AudioBufferList surround{1,{{9,sizeof wide,wide}}};
    fill_n(wide,9*n,1.f);
    ASSet(&bus,2,.5,0);
    ASCalibrating(&bus,true);
    ASPing(&bus,-2,4,1,false);
    multi->output(&surround,4.01);
    float peaks[9]={};
    for (unsigned i=0;i<n*9;++i) peaks[i%9]=max(peaks[i%9],abs(wide[i]));
    for (unsigned i:{0,1,3,5}) assert(peaks[i]==0);
    for (unsigned i:{2,4,6,7,8}) assert(peaks[i]>.01f);
    ASInvalidate(multi);
    assert(ASInvalidated(multi));
    multi->output(&surround,4.02);
    for (float sample:wide) assert(sample==0);
    ASClose(multi);
    puts("PASS: preferred display channels, unused channels silent, adjacent mono/stereo and jack cutoff");
    ASBus other(rate,2);
    ASRoute producer(other,rate,0);
    auto a=ASOutput(&other,44100,0,1,widths), b=ASOutput(&other,48000,1,1,widths);
    ASSet(&other,0,.6,0); ASSet(&other,1,.6,0);
    float small[441*2], full[480*2];
    AudioBufferList f{1,{{2,sizeof small,small}}}, g{1,{{2,sizeof full,full}}};
    for (unsigned i=0;i<n;++i) in[2*i]=in[2*i+1]=float(sin(i*2*M_PI/48.));
    ASPrepareInput(&producer,1,false);
    uint8_t both[]={0,1,0,1};
    ASRouting(&producer,2,both);
    float routed[4*n]{};
    for (unsigned i=0;i<n;++i) routed[4*i+2]=routed[4*i+3]=in[2*i];
    AudioBufferList simultaneous{1,{{4,sizeof routed,routed}}};
    unsigned steps=argc>1?720000:1000;
    double t1=0,t2=0;
    for (unsigned i=0;i<steps;++i) {
        double t=i*.01;
        producer.capture(&simultaneous,llround((t+10)/secondsPerTick));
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
