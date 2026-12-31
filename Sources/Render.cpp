#include "Render.h"
#include <mach/mach_time.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>
#include <memory>
#include <thread>
#include <vector>

using namespace std;
using U64 = uint64_t;
static_assert(atomic<U64>::is_always_lock_free && atomic<double>::is_always_lock_free);
static const double secondsPerTick = []{
    mach_timebase_info_data_t t{};
    mach_timebase_info(&t);
    return double(t.numer) / t.denom / 1.e9;
}();
double ASClock() { return mach_absolute_time()*secondsPerTick; }

struct Stereo { float l, r; };
static U64 pack(Stereo s) { U64 n; memcpy(&n,&s,sizeof n); return n; }
static Stereo unpack(U64 n) { Stereo s; memcpy(&s,&n,sizeof s); return s; }
static Stereo blend(Stereo a, Stereo b, float f) {
    return {a.l+(b.l-a.l)*f, a.r+(b.r-a.r)*f};
}
static float chirp(double sec) {
    if (sec<0 || sec>=.04) return 0;
    return float(.5*(1-cos(2*M_PI*sec/.04))*sin(2*M_PI*sec*(850+40000*sec)));
}
void ASChirp(float *dst, uint32_t n, double rate) {
    for (unsigned i=0; i<n; ++i) dst[i]=chirp(i/rate);
}

#include "DSP.hpp"

struct Room {
    ToneDSP tone;
    atomic<U64> floor{0};
    U64 observedFloor=0;
    atomic<float> level{0}, rendered{0};
    atomic<bool> processing{false}, ducking{false};
    // Only the active input writes the envelope, once per destination frame.
    float musicGain=1;
    unsigned holdFrames=0;
    atomic<double> delay{0};
    atomic<double> lastSignal{0};
    float gain=0;
    double current=0, next=0;
    float fade=1;
};
struct ASBus {
    const double rate;
    const U64 size;
    double queueSeconds=.120;
    unique_ptr<atomic<U64>[]> ring;
    vector<Room> rooms;
    // Only control code waits. A capture callback that collides with a swap skips that block.
    atomic_flag writing=ATOMIC_FLAG_INIT;
    atomic<bool> held{false};
    void edit() { while(writing.test_and_set(memory_order_acquire)) this_thread::yield(); }
    void done() { writing.clear(memory_order_release); }
    atomic<U64> seq{0}, written{0}, stamp{0};
    atomic<float> level{0};
    atomic<bool> calibration{false}, useDelay{false};
    atomic<int> test{-1}, repeats{0};
    atomic<double> start{0};
    ASBus(double sr, unsigned n): rate(sr), size(U64(sr*3)), ring(new atomic<U64>[size*n]{}), rooms(n) {}
    Stereo read(double pos, U64 end, unsigned index=0, U64 floor=0) const {
        if (!(pos>=floor && pos+1<end && pos+size>end+2)) return {};
        U64 i=U64(pos);
        return blend(unpack(ring[index*size+i%size].load(memory_order_relaxed)),
                     unpack(ring[index*size+(i+1)%size].load(memory_order_relaxed)),float(pos-i));
    }
};
ASBus *ASCreate(double rate, uint32_t rooms) {
    if (!(rate>=8000 && rate<=192000) || rooms==0) return nullptr;
    return new ASBus(rate,rooms);
}
void ASDestroy(ASBus *b) { delete b; }
// The output callbacks are stopped first. Allocate and release off the audio thread.
void ASResize(ASBus *b, unsigned rooms) {
    vector<Room> next(rooms);
    auto rings=make_unique<atomic<U64>[]>(rooms*b->size);
    b->edit();
    b->held=true;
    b->rooms.swap(next);
    b->ring.swap(rings);
    b->done();
}
void ASHold(ASBus *b) {
    b->edit();
    b->held=true;
    for (auto &room:b->rooms) room.floor=b->written.load();
    b->done();
}
double ASLastSignal(ASBus *b, unsigned i) {
    return i < b->rooms.size() ? b->rooms[i].lastSignal.load():0;
}
void ASSet(ASBus *b, unsigned idx, float gain, double ms) {
    if (idx>=b->rooms.size()) return;
    b->rooms[idx].level.store(isfinite(gain) ? clamp(gain,0.f,1.f):0);
    b->rooms[idx].delay.store(isfinite(ms) ? clamp(ms,0.,1000.)*.001:0);
}
void ASSetTone(ASBus *b,unsigned index,double rate,bool enabled,float boost,float bass,const float *db,float balance,bool night,float intensity) {
    if (index<b->rooms.size() && db && rate>=8000 && rate<=192000)
        b->rooms[index].tone.publish(rate,enabled,boost,bass,db,balance,night,intensity);
}
void ASCalibrating(ASBus *b, bool enabled) { b->test=-1; b->calibration=enabled; }
void ASPing(ASBus *b, int room, double when, int count, bool delayed) {
    b->test=-1; b->start=when; b->repeats=count; b->useDelay=delayed; b->test=room;
}
float ASLevel(ASBus *b) { return b->level.load(); }
U64 ASCaptured(ASBus *b) { return b->written.load(); }

// HAL may supply one stereo buffer or two independent non-interleaved buffers.
struct Lane {
    float *ptr=nullptr;
    unsigned step=0, frames=0;
    float get(unsigned i) const { return ptr && i<frames ? ptr[i*step]:0; }
    void put(unsigned i, float x) const { if (ptr && i<frames) ptr[i*step]=x; }
};
static Lane lane(const AudioBufferList *list, unsigned index) {
    if (!list) return {};
    for (unsigned j=0;j<list->mNumberBuffers;++j) {
        const AudioBuffer &buf=list->mBuffers[j];
        if (index<buf.mNumberChannels) {
            if (!buf.mData) return {};
            return {static_cast<float*>(buf.mData)+index,buf.mNumberChannels,
                    buf.mDataByteSize/(4*buf.mNumberChannels)};
        }
        index-=buf.mNumberChannels;
    }
    return {};
}
struct Stream {
    AudioDeviceID id=0;
    AudioDeviceIOProcID proc=nullptr;
    void close() {
        if (proc) {
            AudioDeviceStop(id,proc);
            AudioDeviceDestroyIOProcID(id,proc);
            proc=nullptr;
        }
    }
    OSStatus open(AudioDeviceID device, AudioDeviceIOProc fn, void *ctx, bool output) {
        id=device;
        auto status=AudioDeviceCreateIOProcID(id,fn,ctx,&proc);
        if (status) return status;
        // Don't open a headset's hands-free input when only playing music.
        AudioObjectPropertyAddress key{kAudioDevicePropertyStreams,kAudioDevicePropertyScopeInput,0};
        UInt32 bytes=0;
        if (output && !AudioObjectGetPropertyDataSize(id,&key,0,nullptr,&bytes) && bytes) {
            unsigned count=bytes/sizeof(AudioStreamID);
            size_t size=offsetof(AudioHardwareIOProcStreamUsage,mStreamIsOn)+count*sizeof(UInt32);
            vector<U64> mem((size+7)/8);
            auto *usage=reinterpret_cast<AudioHardwareIOProcStreamUsage*>(mem.data());
            usage->mIOProc=reinterpret_cast<void*>(proc); usage->mNumberStreams=count;
            key.mSelector=kAudioDevicePropertyIOProcStreamUsage;
            status=AudioObjectSetPropertyData(id,&key,0,nullptr,UInt32(size),usage);
            if (status) return status;
        }
        return AudioDeviceStart(id,proc);
    }
};
struct Stem {
    atomic<float> target{1}, raw{0};
    float peak=0;
    float gain=1, goal=1;
    Stereo sample{};
    Lane l,r;
};
struct ASRoute: Stream {
    vector<Stem> stems;
    atomic<float> residual{0};
    atomic<unsigned> badFormat{0};
    vector<uint8_t> matrix;
    bool hasDucking=false;
    unsigned monitorChannels=0;
    atomic<float> monitorTarget{0};
    float monitorGain=0, monitorLimit=1;
    struct Meter { float block=0; atomic<float> peak{0}; };
    vector<Meter> contributions;
    atomic<bool> waiting{false};
    ASBus &bus;
    double rate, cursor=0;
    unsigned first;
    vector<unsigned> widths;
    vector<pair<unsigned,unsigned>> pairs;
    atomic<bool> invalidated{false};
    atomic<U64> frames{0};
    atomic<unsigned> resets{0};
    bool locked=false;
    ASRoute(ASBus &b,double sr,unsigned begin):bus(b),rate(sr),first(begin) {}
    void capture(const AudioBufferList *in, U64 host) {
        Lane l=lane(in,0),r=monitorChannels==1 ? l:lane(in,1);
        if (monitorChannels && invalidated.load()) return;
        if (!l.frames || l.frames!=r.frames) { ++badFormat; return; }
        unsigned channel=2;
        for (auto &stem:stems) {
            stem.l=lane(in,channel++);
            stem.r=lane(in,channel++);
            if (stem.l.frames!=l.frames || stem.r.frames!=l.frames) { ++badFormat; return; }
            stem.peak=0;
            stem.goal=stem.target.load(memory_order_relaxed);
            if (!frames.load(memory_order_relaxed)) stem.gain=stem.goal;
        }
        if (waiting.load()) { frames.fetch_add(l.frames); return; }
        if (bus.writing.test_and_set(memory_order_acquire)) return;
        const bool silent=bus.held.load();
        const unsigned stride=unsigned(stems.size())+1;
        const bool routed=matrix.size()==stride*bus.rooms.size();
        const float slew=1.f/float(rate*.008);
        const float requested=monitorTarget.load(memory_order_relaxed);
        const float ramp=1.f/float(rate*.05), recovery=1.f/float(rate*.15);
        const float attack=.75f/float(rate*.018), release=.75f/float(rate*.42);
        for (auto &meter:contributions) meter.block=0;
        U64 end=bus.written.load(memory_order_relaxed);
        float peak=0, raw=0;
        for (unsigned i=0;i<l.frames;++i) {
            Stereo s{l.get(i),r.get(i)};
            if (!isfinite(s.l) || !isfinite(s.r)) s={};
            raw=max(raw,max(abs(s.l),abs(s.r)));
            if (monitorChannels) {
                // Smooth input gain, link both channels and leave headroom for other playback.
                monitorGain+=clamp(requested-monitorGain,-ramp,ramp);
                const float level=max(abs(s.l),abs(s.r))*monitorGain;
                const float ceiling=level>.8f ? .8f/level : 1.f;
                monitorLimit=min(ceiling,monitorLimit+recovery);
                const float scale=monitorGain*monitorLimit;
                s={s.l*scale,s.r*scale};
            }
            for (auto &stem:stems) {
                stem.gain+=clamp(stem.goal-stem.gain,-slew,slew);
                float left=stem.l.get(i), right=stem.r.get(i);
                if (!isfinite(left) || !isfinite(right)) left=right=0;
                stem.peak=max(stem.peak,max(abs(left),abs(right)));
                stem.sample={left*stem.gain,right*stem.gain};
            }
            for (unsigned j=0;j<bus.rooms.size();++j) {
                Stereo mix{};
                if (!silent && (routed || matrix.empty())) {
                    const auto *row=routed?matrix.data()+j*stride:nullptr;
                    if (!row || row[0]) mix=s;
                    auto &room=bus.rooms[j];
                    bool trigger=false, music=false;
                    if (row && hasDucking) {
                        for (unsigned k=0;k<stems.size();++k) {
                            if (row[k+1]==3) music=true;
                            if (row[k+1]!=2) continue;
                            const Stereo v=stems[k].sample;
                            if (max(abs(v.l),abs(v.r))>.012f) trigger=true;
                        }
                    }
                    if (trigger && music) room.holdFrames=unsigned(rate*.25);
                    else if (room.holdFrames) --room.holdFrames;
                    const float target=room.holdFrames ? .25f : 1.f;
                    room.musicGain+=clamp(target-room.musicGain,-attack,release);
                    for (unsigned k=0;k<stems.size();++k) if (!row || row[k+1]) {
                        const float factor=row && row[k+1]==3 ? room.musicGain:1.f;
                        auto v=stems[k].sample;
                        mix.l+=v.l*factor;
                        mix.r+=v.r*factor;
                        if (row) {
                            auto &meter=contributions[j*stems.size()+k];
                            meter.block=max(meter.block,max(abs(v.l),abs(v.r))*factor);
                        }
                    }
                }
                peak=max(peak,max(abs(mix.l),abs(mix.r)));
                bus.ring[j*bus.size+end%bus.size].store(pack(mix),memory_order_relaxed);
            }
            ++end;
        }
        for (auto &meter:contributions)
            meter.peak.store(max(meter.block,meter.peak.load(memory_order_relaxed)*.9f),memory_order_relaxed);
        for (auto &room:bus.rooms) room.ducking.store(room.musicGain<.999f,memory_order_relaxed);
        residual=max(raw,residual.load()*.90f);
        for (auto &stem:stems) stem.raw=max(stem.peak,stem.raw.load()*.90f);
        bus.seq.fetch_add(1);
        bus.stamp=host;
        bus.written=end;
        bus.seq.fetch_add(1);
        bus.level=max(peak, bus.level.load()*.90f);
        frames.fetch_add(l.frames,memory_order_relaxed);
        bus.done();
    }
    void output(AudioBufferList *out, double now) {
        // Silence unused HDMI/USB channels and any invalidated jack route, including test tones.
        if (!out) return;
        for (unsigned j=0;j<out->mNumberBuffers;++j) {
            auto &buf=out->mBuffers[j];
            if (buf.mData) memset(buf.mData,0,buf.mDataByteSize);
        }
        if (invalidated.load()) return;
        const unsigned n=lane(out,0).frames;
        if (!n) return;
        // A single producer publishes this frame/host-time pair. Never wait on the audio thread.
        U64 seq=bus.seq.load(), host=bus.stamp.load(), end=bus.written.load();
        double step=bus.rate/rate;
        if (!(seq&1) && seq==bus.seq.load() && host) {
            const double age=now-host*secondsPerTick;
            const double expected=double(end)+(age-bus.queueSeconds)*bus.rate;
            const double error=expected-cursor;
            if (age>.4) { locked=false; }
            else if (!locked || abs(error)>bus.rate*.012) {
                if (locked) ++resets;
                cursor=expected; locked=true;
            } else {
                // Small continuous rate correction keeps independent device clocks together.
                step*=1+clamp(error/bus.rate*.75,-.002,.002);
            }
        }
        const bool measuring=bus.calibration.load();
        const int ping=bus.test.load(), times=bus.repeats.load();
        const double when=bus.start.load();
        const bool delayed=bus.useDelay.load();
        const float slew=1.f/float(rate*.015);
        unsigned channel=0;
        for (unsigned j=0; j<widths.size(); ++j) {
            unsigned index=first+j;
            Room &room=bus.rooms[index];
            auto [leftIndex,rightIndex]=pairs[j];
            Lane l=lane(out,channel+leftIndex), r=widths[j]>1 ? lane(out,channel+rightIndex):Lane{};
            channel+=widths[j];
            if (!l.frames || (widths[j]>1 && !r.frames)) return;
            const U64 floor=room.floor.load();
            if (room.observedFloor!=floor) {
                room.tone.flush();
                room.observedFloor=floor;
                room.lastSignal=0;
                room.rendered=0;
            }
            const float gain=room.level.load();
            bool effects=!measuring && room.tone.begin(rate);
            const double delay=room.delay.load();
            float peak=0;
            if (!frames.load()) room.current=room.next=delay;
            if (room.fade>=1 && delay!=room.current) { room.next=delay; room.fade=0; }
            for (unsigned i=0;i<n;++i) {
                room.gain+=clamp(gain-room.gain,-slew,slew);
                Stereo s{};
                if (locked && !measuring) {
                    double pos=cursor+i*step;
                    s=bus.read(pos-room.current*bus.rate,end,index,floor);
                    if (room.fade<1) s=blend(s,bus.read(pos-room.next*bus.rate,end,index,floor),room.fade);
                }
                if (room.fade<1 && (room.fade+=slew)>=1) room.current=room.next;
                s.l*=room.gain; s.r*=room.gain;
                if (effects) s=room.tone.tick(s);
                if (room.gain==0) s={};
                if (int(index)==ping || ping==-2) {
                    double t=now+i/rate-when-(delayed?delay:0);
                    int k=int(std::floor(t/1.70));
                    if (k>=0 && k<times) {
                        float v=chirp(t-k*1.70)*.32f*room.gain;
                        s.l+=v; s.r+=v;
                    }
                }
                float left=clamp(s.l,-1.f,1.f), right=clamp(s.r,-1.f,1.f);
                if (widths[j]==1) {
                    float mono=(left+right)*.5f;
                    l.put(i,mono); peak=max(peak,abs(mono));
                } else {
                    l.put(i,left); r.put(i,right);
                    peak=max(peak,max(abs(left),abs(right)));
                }
            }
            room.processing=effects;
            room.rendered=max(peak,room.rendered.load()*.90f);
            if (peak>.00001f) room.lastSignal.store(now,memory_order_relaxed);
        }
        cursor+=n*step;
        frames.fetch_add(n,memory_order_relaxed);
    }
};
static OSStatus routeIO(AudioDeviceID,const AudioTimeStamp *now,const AudioBufferList *in,
                        const AudioTimeStamp *,AudioBufferList *out,const AudioTimeStamp *,void *ctx) {
    auto &route=*static_cast<ASRoute*>(ctx);
    if (route.monitorChannels && out) {
        for (unsigned i=0;i<out->mNumberBuffers;++i) {
            auto &b=out->mBuffers[i];
            if (b.mData) memset(b.mData,0,b.mDataByteSize);
        }
    }
    if (route.widths.empty()) route.capture(in,now->mHostTime);
    else route.output(out,now->mHostTime*secondsPerTick);
    return noErr;
}
float ASRawPeak(ASRoute *r,unsigned pair) {
    return !pair?r->residual.load():pair<=r->stems.size()?r->stems[pair-1].raw.load():0.f;
}
unsigned ASFormatErrors(ASRoute *r) { return r->badFormat.load(); }
float ASOutputPeak(ASBus *b,unsigned i) { return i<b->rooms.size()?b->rooms[i].rendered.load():0.f; }
bool ASEffectsActive(ASBus *b,unsigned i) { return i<b->rooms.size() && b->rooms[i].processing.load(); }
ASRoute *ASInput(ASBus *b) { return new ASRoute(*b,b->rate,0); }
ASRoute *ASMonitorInput(ASBus *bus,unsigned channels,double bufferSeconds) {
    if (!bus || !channels || !isfinite(bufferSeconds)) return nullptr;
    auto r=ASInput(bus);
    r->monitorChannels=channels;
    bus->queueSeconds=clamp(bufferSeconds,.025,.25);
    return r;
}
void ASMonitorGain(ASRoute *r,float linear) {
    if (r && r->monitorChannels)
        r->monitorTarget.store(isfinite(linear) ? clamp(linear,0.f,4.f):0.f);
}
void ASPrepareInput(ASRoute *r,unsigned count,bool waiting) {
    vector<Stem>(count).swap(r->stems);
    r->waiting=waiting;
}
void ASAppGain(ASRoute *r,unsigned index,float gain) {
    if (index<r->stems.size()) r->stems[index].target=isfinite(gain)?clamp(gain,0.f,1.f):0;
}
float ASContribution(ASRoute *r,unsigned room,unsigned stem) {
    size_t index=size_t(room)*r->stems.size()+stem;
    return stem<r->stems.size() && index<r->contributions.size() ? r->contributions[index].peak.load():0.f;
}
bool ASDucking(ASBus *b,unsigned room) {
    return room<b->rooms.size() && b->rooms[room].ducking.load();
}
void ASRouting(ASRoute *r,unsigned rooms,const uint8_t *matrix) {
    if (!rooms || !matrix) return;
    const size_t stride=r->stems.size()+1;
    vector<uint8_t> next(matrix,matrix+rooms*stride);
    vector<ASRoute::Meter> meters(rooms*r->stems.size());
    const bool hasDucking=find(next.begin(),next.end(),3)!=next.end();
    auto &b=r->bus;
    b.edit();
    r->hasDucking=hasDucking;
    if (!r->waiting && rooms==b.rooms.size()) {
        for (unsigned i=0;i<rooms;++i) {
            if (r->matrix.size()!=next.size() ||
                memcmp(next.data()+i*stride,r->matrix.data()+i*stride,stride)!=0) {
                b.rooms[i].floor=b.written.load();
                b.rooms[i].holdFrames=0;
                b.rooms[i].musicGain=1;
                b.rooms[i].ducking=false;
            }
        }
        b.held=false;
    }
    r->matrix.swap(next);
    r->contributions.swap(meters);
    b.done();
}
void ASActivateInput(ASRoute *r) {
    r->bus.edit();
    r->bus.held=false;
    r->waiting=false;
    r->bus.done();
}
ASRoute *ASOutput(ASBus *b, double rate, unsigned first, unsigned n, const unsigned *widths) {
    if (!n || first+n>b->rooms.size() || !(rate>=8000 && rate<=192000)) return nullptr;
    for (unsigned i=0;i<n;++i) if (!widths[i]) return nullptr;
    auto route=new ASRoute(*b,rate,first);
    route->widths.assign(widths,widths+n);
    for (auto width:route->widths) route->pairs.emplace_back(0,width>1?1:0);
    return route;
}
void ASRenderPhone(ASRoute *r,float *stereo,unsigned count) {
    if (!stereo || !count || count>480) return;
    AudioBufferList out{1,{{2,unsigned(count*2*sizeof(float)),stereo}}};
    r->output(&out,ASClock());
}
bool ASSetPair(ASRoute *r, unsigned room, unsigned left, unsigned right) {
    if (r->proc || room>=r->widths.size()) return false;
    auto width=r->widths[room];
    if (left>=width || right>=width || (width>1 && left==right)) return false;
    r->pairs[room]={left,right};
    return true;
}
void ASInvalidate(ASRoute *r) { r->invalidated=true; }
bool ASInvalidated(ASRoute *r) { return r->invalidated.load(); }
OSStatus ASStart(ASRoute *r,AudioDeviceID device) { return r->open(device,routeIO,r,!r->widths.empty()); }
void ASClose(ASRoute *r) { if (r) { r->close(); delete r; } }
U64 ASFrames(ASRoute *r) { return r->frames.load(); }
unsigned ASResets(ASRoute *r) { return r->resets.load(); }

struct ASMic: Stream {
    vector<float> samples;
    double rate, first=0;
    unsigned count=0;
    bool gap=false;
    explicit ASMic(double r):samples(size_t(r*7)),rate(r) {}
};
static OSStatus micIO(AudioDeviceID,const AudioTimeStamp *now,const AudioBufferList *in,
                      const AudioTimeStamp *,AudioBufferList *,const AudioTimeStamp *,void *ctx) {
    auto &m=*static_cast<ASMic*>(ctx);
    Lane a=lane(in,0), b=lane(in,1);
    double t=now->mHostTime*secondsPerTick;
    if (!m.count) m.first=t;
    if (m.count>=m.samples.size()) return noErr;
    if (abs(t-m.first-m.count/m.rate)>.012) m.gap=true;
    for (unsigned i=0;i<a.frames && m.count<m.samples.size();++i)
        m.samples[m.count++]=b.ptr ? .5f*(a.get(i)+b.get(i)):a.get(i);
    return noErr;
}
ASMic *ASOpenMic(double rate) { return rate>=8000 && rate<=192000 ? new ASMic(rate):nullptr; }
OSStatus ASStartMic(ASMic *m, AudioDeviceID device) { return m->open(device,micIO,m,false); }
void ASStopMic(ASMic *m) { m->close(); }
unsigned ASMicCount(ASMic *m) { return m->gap ? 0:m->count; }
double ASMicTime(ASMic *m) { return m->first; }
const float *ASMicSamples(ASMic *m) { return m->samples.data(); }
void ASCloseMic(ASMic *m) { if (m) { m->close(); delete m; } }
