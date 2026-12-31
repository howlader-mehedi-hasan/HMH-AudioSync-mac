#pragma once
#include <array>

// Coefficients are designed on the control thread. The audio thread takes at
// most one snapshot per callback and keeps its previous settings on contention.
struct Coeff {
    double b0=1,b1=0,b2=0,a1=0,a2=0;
    static Coeff design(double sr,double hz,double db,bool shelf) {
        if (db==0 || hz>=sr*.48) return {};
        double a=pow(10.,db/40.), w=2*M_PI*hz/sr, c=cos(w), s=sin(w);
        if (shelf) {
            double k=sqrt(2*a)*s, d=(a+1)+(a-1)*c+k;
            return {a*((a+1)-(a-1)*c+k)/d,2*a*((a-1)-(a+1)*c)/d,
                    a*((a+1)-(a-1)*c-k)/d,-2*((a-1)+(a+1)*c)/d,((a+1)+(a-1)*c-k)/d};
        }
        double alpha=s/(2*1.4), d=1+alpha/a;
        return {(1+alpha*a)/d,-2*c/d,(1-alpha*a)/d,-2*c/d,(1-alpha/a)/d};
    }
};
struct Biquad {
    double z1[2]{},z2[2]{};
    double tick(double x,unsigned ch,const Coeff &c) {
        double y=c.b0*x+z1[ch];
        z1[ch]=c.b1*x-c.a1*y+z2[ch];
        z2[ch]=c.b2*x-c.a2*y;
        return y;
    }
};
// Headphone simulation: immediate direct path, a low-passed opposite ear
// and two asymmetric early reflections. Per-room history, never shared.
struct Headphones {
    array<Stereo,4096> history{};
    unsigned head=0, valid=0, ear=0, wall=0, rear=0;
    Stereo shadow{};
    float alpha=0;
    void configure(double rate) {
        ear=unsigned(rate*.00036+.5);
        wall=unsigned(rate*.0061+.5);
        rear=unsigned(rate*.0107+.5);
        alpha=float(1-exp(-2*M_PI*1500/rate));
    }
    Stereo past(unsigned n) const {
        return valid<n ? Stereo{} : history[(head-n)&4095];
    }
    Stereo tick(Stereo in) {
        auto across=past(ear), a=past(wall), b=past(rear);
        shadow=blend(shadow,across,alpha);
        history[head]=in;
        head=(head+1)&4095;
        if (valid<4096) valid++;
        return {.84f*in.l+.26f*shadow.r+.11f*a.l-.07f*b.r,
                .84f*in.r+.26f*shadow.l+.11f*b.r-.07f*a.l};
    }
    void clear() { valid=0; shadow={}; }
};
struct ToneBank {
    static constexpr unsigned bands=11;
    Coeff coeff[bands];
    Biquad state[bands];
    double boost=1, balance=0, ceiling=.98;
    bool enabled=false;
    float spatial=0;
    Stereo run(Stereo dry) {
        if (!enabled) return dry;
        double l=dry.l,r=dry.r;
        for (unsigned i=0;i<bands;i++) {
            if (coeff[i].b0==1) continue;
            l=state[i].tick(l,0,coeff[i]);
            r=state[i].tick(r,1,coeff[i]);
        }
        return {float(l*boost*(1-max(0.,balance))),float(r*boost*(1+min(0.,balance)))};
    }
};
struct ToneDSP {
    static_assert(atomic<float>::is_always_lock_free);
    atomic<unsigned> revision{0};
    atomic<double> params[ToneBank::bands][5]{};
    atomic<double> multiplier{1}, recovery{0};
    atomic<bool> on{false}, night{false};
    atomic<double> pan{0};
    atomic<float> depth{0};
    Headphones field;
    unsigned seen=0;
    ToneBank bank{},previous{};
    float fade=1, fadeStep=1;
    double limit=1, release=0;
    void publish(double sr,bool enabled,float boost,float bass,const float *db,float balance=0,bool quiet=false,float intensity=0) {
        static constexpr double hz[]={31.25,62.5,125,250,500,1000,2000,4000,8000,16000,110};
        auto safe=[](float v,float low,float high) { return isfinite(v)?clamp(v,low,high):0.f; };
        revision.fetch_add(1);
        for (unsigned i=0;i<ToneBank::bands;++i) {
            bool shelf=i==10;
            auto c=Coeff::design(sr,hz[i],shelf?safe(bass,0,12):safe(db[i],-12,12),shelf);
            params[i][0]=c.b0; params[i][1]=c.b1; params[i][2]=c.b2;
            params[i][3]=c.a1; params[i][4]=c.a2;
        }
        multiplier=pow(10.,safe(boost,0,12)/20.);
        recovery=1-exp(-1./(.080*sr));
        depth=safe(intensity,0,1);
        pan=safe(balance,-1,1); night=quiet;
        on=enabled;
        revision.fetch_add(1);
    }
    void flush() {
        field.clear();
        for (auto &z:bank.state) z={};
        for (auto &z:previous.state) z={};
        limit=1;
    }
    bool begin(double rate) {
        unsigned v=revision.load();
        if (v!=seen && !(v&1) && fade>=1) {
            ToneBank next{};
            next.enabled=on.load();
            next.boost=multiplier.load();
            next.balance=pan.load();
            next.spatial=next.enabled?depth.load():0;
            next.ceiling=night.load()?.32:.98;
            double rel=recovery.load();
            for (unsigned i=0;i<ToneBank::bands;++i) {
                auto &p=params[i];
                next.coeff[i]={p[0],p[1],p[2],p[3],p[4]};
            }
            if (revision.load()==v) {
                if (!bank.spatial && next.spatial) { field.clear(); field.configure(rate); }
                previous=bank;
                fadeStep=1.f/float(rate*.012);
                fade=seen && (bank.enabled || next.enabled)?0.f:1.f;
                seen=v; bank=next; release=rel;
                if (!bank.enabled && fade>=1) limit=1;
            }
        }
        return bank.enabled || fade<1;
    }
    Stereo tick(Stereo dry) {
        Stereo space=dry;
        if (bank.spatial || (fade<1 && previous.spatial)) space=field.tick(dry);
        Stereo wet=bank.run(blend(dry,space,bank.spatial));
        if (fade<1) {
            wet=blend(previous.run(blend(dry,space,previous.spatial)),wet,fade);
            fade+=fadeStep;
        }
        if (!bank.enabled && fade>=1) { limit=1; return dry; }
        // Stereo-linked peak limiter, instant attack and 80 ms release. No lookahead.
        double peak=max(abs(wet.l),abs(wet.r));
        if (!isfinite(peak)) return {};
        limit=min(limit+(1-limit)*release,peak>bank.ceiling?bank.ceiling/peak:1.);
        return {float(wet.l*limit),float(wet.r*limit)};
    }
};
