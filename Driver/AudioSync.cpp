// Output-only AudioServerPlugIn. The mixer captures process audio upstream of
// WriteMix. This endpoint publishes the clock and hardware-style controls only.
// No loopback, IPC, audio storage, or second volume multiplication here.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <mach/mach_time.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstring>
#include <mutex>

namespace {
using Ref = AudioServerPlugInDriverRef;
using ID = AudioObjectID;
using Addr = AudioObjectPropertyAddress;
constexpr ID plugin=kAudioObjectPlugInObject, device=2, stream=3, volume=4, mute=5;
constexpr UInt32 global=kAudioObjectPropertyScopeGlobal, output=kAudioObjectPropertyScopeOutput;
constexpr double rate=48000;
constexpr UInt32 period=512;
constexpr float minDB=-96.f;
constexpr OSStatus invalid=kAudioHardwareIllegalOperationError, unknown=kAudioHardwareUnknownPropertyError;
constexpr OSStatus badSize=kAudioHardwareBadPropertySizeError, badID=kAudioHardwareBadObjectError;
#define DEVICE_UID CFSTR("site.howlader.AudioSync.NativeOutput")
extern AudioServerPlugInDriverInterface interface;
AudioServerPlugInDriverInterface *table=&interface;
Ref self=&table;
AudioServerPlugInHostRef host=nullptr;
std::atomic<ULONG> refs{1};
std::atomic<UInt32> running{0}, muted{0}, active{1};
std::atomic<float> gain{.45f};
std::atomic<UInt64> origin{0};
static_assert(std::atomic<UInt64>::is_always_lock_free);
std::mutex ioLock;
double ticksPerFrame=0;

ULONG retain(void *p) { return p==self ? ++refs:0; }
ULONG release(void *p) {
    if (p!=self) return 0;
    auto n=refs.load();
    while(n>1 && !refs.compare_exchange_weak(n,n-1)) {}
    return n>1?n-1:1; // process-lifetime singleton
}
HRESULT query(void *p,REFIID iid, LPVOID *result) {
    if (!result) return E_POINTER;
    *result=nullptr;
    CFUUIDRef uuid=CFUUIDCreateFromUUIDBytes(nullptr,iid);
    if (!uuid) return E_NOINTERFACE;
    bool ok=p==self && (CFEqual(uuid,IUnknownUUID) || CFEqual(uuid,kAudioServerPlugInDriverInterfaceUUID));
    CFRelease(uuid);
    if (!ok) return E_NOINTERFACE;
    retain(p); *result=self; return S_OK;
}
OSStatus initialize(Ref p,AudioServerPlugInHostRef h) {
    if (p!=self || !h) return invalid;
    mach_timebase_info_data_t info{};
    if (mach_timebase_info(&info)!=KERN_SUCCESS || !info.numer) return invalid;
    ticksPerFrame=1e9*double(info.denom)/info.numer/rate;
    origin=mach_absolute_time(); host=h;
    return noErr;
}
OSStatus create(Ref,CFDictionaryRef,const AudioServerPlugInClientInfo*,ID*) {return kAudioHardwareUnsupportedOperationError;}
OSStatus destroy(Ref,ID) {return kAudioHardwareUnsupportedOperationError;}
OSStatus client(Ref p,ID id,const AudioServerPlugInClientInfo*) {return p==self && id==device ? noErr:badID;}
OSStatus config(Ref p,ID id,UInt64,void*) {return p==self && id==device ? noErr:badID;}

AudioStreamBasicDescription format() {
    return {rate,kAudioFormatLinearPCM,kAudioFormatFlagsNativeFloatPacked,8,1,8,2,32,0};
}
float db(float v) {return v<=0 ? minDB:std::max(minDB,20.f*std::log10(v));}
float scalar(float v) {return v<=minDB ? 0.f:std::pow(10.f,std::min(v,0.f)/20.f);}
struct Data {
    UInt32 capacity;
    UInt32 *length;
    void *dst;
    bool sizing;
    OSStatus bytes(const void *src,UInt32 n) const {
        if (!sizing && n && (!dst || capacity<n)) return badSize;
        *length=n;
        if (!sizing && n) std::memcpy(dst,src,n);
        return noErr;
    }
    template <class T> OSStatus put(T value) const {return bytes(&value,sizeof(value));}
    OSStatus number(UInt32 v) const { return put(v); }
    OSStatus text(CFStringRef v) const {
        if (!sizing && (!dst || capacity<sizeof(v))) return badSize;
        if (!sizing) CFRetain(v);
        return put(v);
    }
    OSStatus list(const ID *ids,UInt32 count) const {
        return bytes(ids,sizeof(ID)*(sizing ? count:std::min(count,UInt32(capacity/sizeof(ID)))));
    }
};
OSStatus property(ID id,const Addr& a,UInt32 qsize,const void *q,Data data) {
    const auto key=a.mSelector;
    const bool in=a.mScope==kAudioObjectPropertyScopeInput;
    if (id<plugin || id>mute) return badID;
    if (a.mElement!=kAudioObjectPropertyElementMain) return unknown;
    if (a.mScope!=global && (id!=device || (!in && a.mScope!=output))) return unknown;
    constexpr UInt32 classes[]={0,kAudioPlugInClassID,kAudioDeviceClassID,kAudioStreamClassID,kAudioVolumeControlClassID,kAudioMuteControlClassID};
    constexpr UInt32 bases[]={0,kAudioObjectClassID,kAudioObjectClassID,kAudioObjectClassID,kAudioLevelControlClassID,kAudioBooleanControlClassID};
    constexpr ID owned[]={stream,volume,mute};
    switch (key) {
        case kAudioObjectPropertyClass: return data.number(classes[id]);
        case kAudioObjectPropertyBaseClass: return data.number(bases[id]);
        case kAudioObjectPropertyOwner: return data.number(id==plugin ? 0:id==device ? plugin:device);
        case kAudioObjectPropertyManufacturer: return data.text(CFSTR("HMH"));
        case kAudioObjectPropertyName:
            return data.text(id==volume ? CFSTR("Master volume"):id==mute ? CFSTR("Mute"):
                             id==stream ? CFSTR("Stereo output"):CFSTR("HMH AudioSync"));
        case kAudioObjectPropertyOwnedObjects:
            if (id==plugin) return data.put(device);
            if (id==device && !in) {
                if (!qsize) return data.list(owned,3);
                if (!q || qsize%sizeof(UInt32)) return badSize;
                ID filtered[3]; UInt32 count=0;
                for (ID obj:owned) {
                    for (UInt32 i=0;i<qsize/sizeof(UInt32);i++) {
                        UInt32 type=static_cast<const UInt32*>(q)[i];
                        if (type==classes[obj] || type==bases[obj] || type==kAudioObjectClassID ||
                            (obj>=volume && type==kAudioControlClassID)) {filtered[count++]=obj;break;}
                    }
                }
                return data.list(filtered,count);
            }
            return data.bytes(nullptr,0);
    }
    if (id==plugin) switch (key) {
        case kAudioPlugInPropertyBundleID: return data.text(CFSTR("site.howlader.AudioSync.Driver"));
        case kAudioPlugInPropertyResourceBundle: return data.text(CFSTR(""));
        case kAudioPlugInPropertyDeviceList: return data.put(device);
        case kAudioPlugInPropertyBoxList:
        case kAudioPlugInPropertyClockDeviceList: return data.bytes(nullptr,0);
        case kAudioPlugInPropertyTranslateUIDToDevice: {
            if (data.sizing) return data.put(device);
            if (!q || qsize!=sizeof(CFStringRef)) return badSize;
            CFStringRef uid=nullptr; std::memcpy(&uid,q,sizeof(uid));
            return data.number(uid && CFEqual(uid,DEVICE_UID) ? device:0);
        }
    }
    if (id==device) switch (key) {
        case kAudioDevicePropertyDeviceUID: return data.text(DEVICE_UID);
        case kAudioDevicePropertyModelUID: return data.text(CFSTR("site.howlader.AudioSync.Stereo48"));
        case kAudioDevicePropertyTransportType: return data.number(kAudioDeviceTransportTypeVirtual);
        case kAudioDevicePropertyRelatedDevices: return data.put(device);
        case kAudioDevicePropertyDeviceIsAlive:
        case kAudioDevicePropertyWantsControlsRestored:
        case kAudioDevicePropertyClockIsStable: return data.number(1);
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice: return data.number(!in);
        case kAudioDevicePropertyDeviceIsRunning: return data.number(running.load()>0);
        case kAudioDevicePropertyClockDomain:
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyIsHidden: return data.number(0);
        case kAudioDevicePropertyStreams: return data.list(owned,in ? 0:1);
        case kAudioObjectPropertyControlList: return data.list(owned+1,in ? 0:2);
        case kAudioDevicePropertyNominalSampleRate: return data.put(rate);
        case kAudioDevicePropertyAvailableNominalSampleRates: return data.put(AudioValueRange{rate,rate});
        case kAudioDevicePropertyPreferredChannelsForStereo: {
            UInt32 channels[]={1,2}; return in ? unknown:data.bytes(channels,sizeof(channels));
        }
        case kAudioDevicePropertyPreferredChannelLayout: {
            if (in) return unknown;
            AudioChannelLayout layout{};
            layout.mChannelLayoutTag=kAudioChannelLayoutTag_Stereo;
            return data.bytes(&layout,offsetof(AudioChannelLayout,mChannelDescriptions));
        }
        case kAudioDevicePropertyZeroTimeStampPeriod: return data.number(period);
        case kAudioDevicePropertyClockAlgorithm: return data.number(kAudioDeviceClockAlgorithmRaw);
    }
    if (id==stream) switch(key) {
        case kAudioStreamPropertyIsActive: return data.number(active.load());
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyLatency: return data.number(0);
        case kAudioStreamPropertyStartingChannel: return data.number(1);
        case kAudioStreamPropertyTerminalType: return data.number(kAudioStreamTerminalTypeSpeaker);
        case kAudioStreamPropertyPhysicalFormat:
        case kAudioStreamPropertyVirtualFormat: return data.put(format());
        case kAudioStreamPropertyAvailableVirtualFormats:
        case kAudioStreamPropertyAvailablePhysicalFormats: return data.put(AudioStreamRangedDescription{format(),{rate,rate}});
    }
    if (id==volume || id==mute) {
        if (key==kAudioControlPropertyScope) return data.number(output);
        if (key==kAudioControlPropertyElement) return data.number(kAudioObjectPropertyElementMain);
    }
    if (id==mute && key==kAudioBooleanControlPropertyValue) return data.number(muted.load());
    if (id==volume) switch (key) {
        case kAudioLevelControlPropertyScalarValue: return data.put(gain.load());
        case kAudioLevelControlPropertyDecibelValue: return data.put(db(gain.load()));
        case kAudioLevelControlPropertyDecibelRange: return data.put(AudioValueRange{minDB,0});
        case kAudioLevelControlPropertyConvertScalarToDecibels:
        case kAudioLevelControlPropertyConvertDecibelsToScalar: {
            Float32 v=0;
            if (!data.sizing) {
                if (!data.dst || data.capacity<sizeof(v)) return badSize;
                std::memcpy(&v,data.dst,sizeof(v));
                if (!std::isfinite(v)) return invalid;
            }
            return data.put(key==kAudioLevelControlPropertyConvertScalarToDecibels ? db(std::clamp(v,0.f,1.f)):scalar(v));
        }
    }
    return unknown;
}
OSStatus sizeOf(Ref p,ID id,pid_t,const Addr *a,UInt32 n,const void *q,UInt32 *len) {
    if (p!=self || !a || !len) return invalid;
    *len=0;
    return property(id,*a,n,q,{0,len,nullptr,true});
}
Boolean has(Ref p,ID id,pid_t pid,const Addr *a) {
    UInt32 n=0; return sizeOf(p,id,pid,a,0,nullptr,&n)==noErr;
}
OSStatus readProperty(Ref p,ID id,pid_t,const Addr *a,UInt32 n,const void *q,UInt32 cap,UInt32 *len,void *dst) {
    if (p!=self || !a || !len) return invalid;
    *len=0;
    return property(id,*a,n,q,{cap,len,dst,false});
}
OSStatus canSet(Ref p,ID id,pid_t pid,const Addr *a,Boolean *allowed) {
    if (!allowed || !a) return invalid;
    if (!has(p,id,pid,a)) return unknown;
    const auto k=a->mSelector;
    *allowed=(id==volume && (k==kAudioLevelControlPropertyScalarValue || k==kAudioLevelControlPropertyDecibelValue))
        || (id==mute && k==kAudioBooleanControlPropertyValue)
        || (id==stream && k==kAudioStreamPropertyIsActive);
    return noErr;
}
OSStatus writeProperty(Ref p,ID id,pid_t pid,const Addr *a,UInt32,const void*,UInt32 bytes,const void *src) {
    Boolean writable=false;
    auto result=canSet(p,id,pid,a,&writable);
    if (result!=noErr) return result;
    if (!writable) return kAudioHardwareUnsupportedOperationError;
    if (!src || bytes!=4) return badSize;
    Addr changes[2]={*a,{}};
    UInt32 count=1;
    if (id==volume) {
        float v; std::memcpy(&v,src,sizeof(v));
        if (!std::isfinite(v)) return invalid;
        v=a->mSelector==kAudioLevelControlPropertyDecibelValue ? scalar(v):std::clamp(v,0.f,1.f);
        if (gain.exchange(v)==v) return noErr;
        changes[0]={kAudioLevelControlPropertyScalarValue,global,0};
        changes[1]={kAudioLevelControlPropertyDecibelValue,global,0};
        count=2;
    } else {
        UInt32 v; std::memcpy(&v,src,sizeof(v)); v=!!v;
        if ((id==mute?muted:active).exchange(v)==v) return noErr;
    }
    if (host) host->PropertiesChanged(host,id,count,changes);
    return noErr;
}
OSStatus start(Ref p,ID id,UInt32) {
    if (p!=self || id!=device) return badID;
    std::lock_guard lock(ioLock);
    if (!running.load()) origin=mach_absolute_time();
    ++running;
    return noErr;
}
OSStatus stop(Ref p,ID id,UInt32) {
    if (p!=self || id!=device) return badID;
    std::lock_guard lock(ioLock);
    if (!running.load()) return invalid;
    --running;
    return noErr;
}
OSStatus timestamp(Ref p,ID id,UInt32,Float64 *samples,UInt64 *time,UInt64 *seed) {
    if (p!=self || id!=device || !samples || !time || !seed || !ticksPerFrame) return invalid;
    UInt64 base=origin.load();
    UInt64 now=mach_absolute_time();
    UInt64 periods=UInt64(double(now-base)/(ticksPerFrame*period));
    *samples=double(periods*period);
    *time=base+UInt64(*samples*ticksPerFrame);
    *seed=base;
    return noErr;
}
OSStatus willDo(Ref p,ID id,UInt32,UInt32 op,Boolean *will,Boolean *inPlace) {
    if (p!=self || id!=device || !will || !inPlace) return invalid;
    *will=op==kAudioServerPlugInIOOperationWriteMix;
    *inPlace=true;
    return noErr;
}
OSStatus boundary(Ref p,ID id,UInt32,UInt32,UInt32,const AudioServerPlugInIOCycleInfo*) {
    return p==self && id==device ? noErr:badID;
}
OSStatus perform(Ref p,ID id,ID sid,UInt32,UInt32 op,UInt32,const AudioServerPlugInIOCycleInfo*,void*,void*) {
    if (p!=self || id!=device || sid!=stream) return badID;
    return op==kAudioServerPlugInIOOperationWriteMix ? OSStatus(noErr):OSStatus(kAudioHardwareUnsupportedOperationError);
}
AudioServerPlugInDriverInterface interface={nullptr,query,retain,release,initialize,create,destroy,client,client,
    config,config,has,canSet,sizeOf,readProperty,writeProperty,start,stop,timestamp,willDo,boundary,perform,boundary};
}
extern "C" __attribute__((visibility("default"))) void *HMHAudioSyncFactory(CFAllocatorRef,CFUUIDRef type) {
    if (!type || !CFEqual(type,kAudioServerPlugInTypeUUID)) return nullptr;
    retain(self);
    return self;
}
