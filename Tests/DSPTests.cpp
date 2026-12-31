#include "../Sources/Render.cpp"
#include <cassert>
#include <cstdio>

static double response(double rate,double hz,int band,float bass,float gain=0) {
    float db[10]{};
    if (band>=0) db[band]=6;
    ToneDSP dsp;
    dsp.publish(rate,true,gain,bass,db);
    assert(dsp.begin(rate));
    double dry=0,wet=0;
    for (unsigned i=0;i<rate;i++) {
        float x=.01*sin(2*M_PI*hz*i/rate);
        auto y=dsp.tick({x,0});
        assert(y.r==0);
        if (i>=rate/2) { dry+=x*x; wet+=y.l*y.l; }
    }
    return 10*log10(wet/dry);
}

static void headphoneIsolation(unsigned sr) {
    ASBus bus(sr,2);
    ASRoute input(bus,sr,0);
    unsigned widths[]={2,2};
    auto route=ASOutput(&bus,sr,0,2,widths);
    float db[10]{};
    ASSet(&bus,0,1,0); ASSet(&bus,1,1,0);
    ASSetTone(&bus,1,sr,true,0,0,db,0,false,1);
    float source[960]{},rendered[1920]{};
    unsigned n=sr/100;
    AudioBufferList in{1,{{2,8*n,source}}}, out{1,{{4,16*n,rendered}}};
    int dry=-1,wet=-1,ear=-1;
    for (int j=0;j<55;j++) {
        source[0]=j==20?.5f:0.f;
        double now=10+j*.01;
        input.capture(&in,llround(now/secondsPerTick));
        route->output(&out,now);
        for (unsigned i=0;i<n;i++) {
            int frame=j*n+i;
            auto x=rendered+4*i;
            if (abs(x[0])>.01 && dry<0) dry=frame;
            if (abs(x[2])>.01 && wet<0) wet=frame;
            if (abs(x[3])>.001 && ear<0) ear=frame;
            assert(abs(x[0]-(frame==int(31*n)?.5:0.))<.0001 && x[1]==0);
        }
    }
    assert(dry>0 && wet==dry && ear-wet==int(sr*.00036+.5));
    assert(!ASResets(route));
    ASClose(route);
    ToneDSP none,half,full;
    none.publish(sr,true,0,0,db,0,false,0);
    half.publish(sr,true,0,0,db,0,false,.5);
    full.publish(sr,true,0,0,db,0,false,1);
    none.begin(sr); half.begin(sr); full.begin(sr);
    for (unsigned i=0;i<sr*.02;i++) {
        Stereo x{i==0?.5f:0.f,0};
        Stereo a=none.tick(x),b=half.tick(x),c=full.tick(x);
        assert(a.l==x.l && a.r==0);
        assert(abs(b.l-(a.l+c.l)/2)<.00001 && abs(b.r-c.r/2)<.00001);
    }
    printf("PASS: %u Hz, spatial 0/50/100%%, other stereo output unchanged, same onset, opposite ear +%d frames\n",sr,ear-wet);
}

static void mixedOutputs() {
    ASBus bus(48000,2);
    ASRoute input(bus,48000,0);
    ASPrepareInput(&input,2,false);
    uint8_t matrix[]={0,1,0, 0,1,0};
    ASRouting(&input,2,matrix);
    ASAppGain(&input,0,.5f);
    ASAppGain(&input,1,0);
    unsigned width=2;
    auto hdmi=ASOutput(&bus,48000,0,1,&width);
    auto bt=ASOutput(&bus,44100,1,1,&width);
    ASSet(&bus,0,.65,104);
    ASSet(&bus,1,.8,0);
    float music[]={2,2,1,0,-1,0,1,1,2,1};
    float voice[]={-8,-6,-4,-2,0,2,4,3,0,-2};
    ASSetTone(&bus,0,48000,true,0,0,voice,0,false,0);
    ASSetTone(&bus,1,44100,true,0,1.5,music,.25,false,.65);
    float source[480*6]{},display[480*2]{},wireless[441*2]{};
    AudioBufferList in{1,{{6,sizeof source,source}}};
    AudioBufferList first{1,{{2,sizeof display,display}}}, second{1,{{2,sizeof wireless,wireless}}};
    double a=-1,b=-1;
    for (unsigned j=0;j<100;++j) {
        for (int i=0;i<480;i++) {
            source[6*i+2]=j==30 && i<48?.4f:0.f;
            source[6*i+5]=.7f; // Muted second app must not trigger either output.
        }
        double now=2+j*.01;
        input.capture(&in,llround(now/secondsPerTick));
        hdmi->output(&first,now); bt->output(&second,now);
        for (unsigned i=0;i<480;i++) if (a<0 && abs(display[i*2])>.01) a=now+i/48000.;
        for (unsigned i=0;i<441;i++) if (b<0 && abs(wireless[i*2])>.01) b=now+i/44100.;
    }
    double gap=abs((a+.019)-(b+.123))*1000;
    assert(a>2.4 && b>2.4 && gap<.05 && !ASResets(bt) && !ASResets(hdmi));
    printf("PASS: simulated HDMI 48 kHz / Bluetooth 44.1 kHz incl. app mix, profiles, spatial, 104 ms correction, modeled gap %.4f ms\n",gap);
    ASClose(hdmi); ASClose(bt);
}

int main() {
    mixedOutputs();
    for (double sr:{44100.,48000.}) {
        headphoneIsolation(sr);
        double hz=31.25;
        for (int i=0;i<10;i++,hz*=2)
            assert(abs(response(sr,hz,i,0)-6)<.05);
        assert(response(sr,40,-1,9)>8 && abs(response(sr,2000,-1,9))<.05);
        assert(abs(response(sr,500,-1,0,12)-12)<.01);
        ToneDSP dsp;
        float db[10]{};
        dsp.publish(sr,true,12,0,db);
        assert(dsp.begin(sr));
        Stereo impulse=dsp.tick({1,-.5});
        assert(abs(impulse.l-.98)<1e-6 && abs(impulse.r+.49)<1e-6);
        fill_n(db,10,12.f);
        dsp.publish(sr,true,12,12,db);
        assert(dsp.begin(sr));
        for (int i=0;i<sr;++i) {
            float x=sin(2*M_PI*40*i/sr);
            auto y=dsp.tick({x,-x});
            assert(isfinite(y.l) && abs(y.l)<=.980001 && abs(y.r)<=.980001);
        }
        dsp.publish(sr,false,12,12,db);
        assert(dsp.begin(sr));
        for (int i=0;i<1000;i++) dsp.tick({});
        assert(!dsp.begin(sr));
        auto y=dsp.tick({.3f,.7f});
        assert(y.l==.3f && y.r==.7f);
        float zero[10]{};
        ToneDSP left,right,night;
        left.publish(sr,true,0,0,zero,-1);
        right.publish(sr,true,0,0,zero,1);
        night.publish(sr,true,0,0,zero,0,true);
        left.begin(sr); right.begin(sr); night.begin(sr);
        auto a=left.tick({.8f,.4f}), b=right.tick({.8f,.4f}), quiet=night.tick({.8f,.4f});
        assert(a.l==.8f && a.r==0 && b.l==0 && b.r==.4f);
        assert(abs(quiet.l-.32f)<1e-6 && abs(quiet.r-.16f)<1e-6);
        puts("PASS: L/R isolation, Night peak ceiling and linked stereo ratio");
        printf("PASS: %.0f Hz, 10 EQ centers +6 dB, bass shelf, +12 dB, linked peak <=0.98, zero-sample onset, dry bypass\n",sr);
    }
}
