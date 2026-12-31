// Standalone host for the compiled bundle. No registration with coreaudiod.
#include "DriverHost.h"
#include <CoreAudio/AudioServerPlugIn.h>
#include <cassert>
#include <cmath>
#include <cstring>
#include <cstdio>
#include <unistd.h>

namespace {
using ID=AudioObjectID;
using Addr=AudioObjectPropertyAddress;
constexpr UInt32 global=kAudioObjectPropertyScopeGlobal;
AudioServerPlugInDriverRef driver;
ID device,stream,level,mute;
UInt32 changes=0;
OSStatus notify(AudioServerPlugInHostRef,ID id,UInt32 n,const Addr* a) {
    assert((id==level && n==2) || (id==mute && n==1));
    if(id==level) assert(a[0].mSelector==kAudioLevelControlPropertyScalarValue &&
                          a[1].mSelector==kAudioLevelControlPropertyDecibelValue);
    else assert(a[0].mSelector==kAudioBooleanControlPropertyValue);
    ++changes;
    return noErr;
}
AudioServerPlugInHostInterface host={notify,nullptr,nullptr,nullptr,nullptr};
template<class T> T readValue(ID obj,UInt32 selector,UInt32 scope=global,T value={}) {
    Addr address{selector,scope,0};
    UInt32 size=0;
    auto &d=**driver;
    assert(d.HasProperty(driver,obj,0,&address));
    assert(d.GetPropertyDataSize(driver,obj,0,&address,0,nullptr,&size)==0 && size==sizeof(T));
    assert(d.GetPropertyData(driver,obj,0,&address,0,nullptr,sizeof(T),&size,&value)==0 && size==sizeof(T));
    return value;
}
template<class T> OSStatus writeValue(ID obj,UInt32 selector,T v) {
    Addr address{selector,global,0};
    Boolean writable=false;
    auto &d=**driver;
    assert(d.IsPropertySettable(driver,obj,0,&address,&writable)==noErr && writable);
    return d.SetPropertyData(driver,obj,0,&address,0,nullptr,sizeof(T),&v);
}
}
extern "C" float FixtureVolume() {return readValue<float>(level,kAudioLevelControlPropertyScalarValue);}
extern "C" bool FixtureMuted() {return readValue<UInt32>(mute,kAudioBooleanControlPropertyValue)!=0;}
extern "C" void SetFixtureVolume(float v) {assert(writeValue(level,kAudioLevelControlPropertyScalarValue,v)==noErr);}
extern "C" void SetFixtureMuted(bool v) {assert(writeValue(mute,kAudioBooleanControlPropertyValue,UInt32(v))==noErr);}
extern "C" UInt32 FixtureChanges() {return changes;}
extern "C" void LoadDriverFixture(const char *path) {
    auto url=CFURLCreateFromFileSystemRepresentation(nullptr,reinterpret_cast<const UInt8*>(path),strlen(path),true);
    auto plugin=CFPlugInCreate(nullptr,url);
    assert(plugin);
    auto factories=CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID,plugin);
    assert(factories && CFArrayGetCount(factories)==1);
    auto factory=static_cast<CFUUIDRef>(CFArrayGetValueAtIndex(factories,0));
    driver=static_cast<AudioServerPlugInDriverRef>(CFPlugInInstanceCreate(nullptr,factory,kAudioServerPlugInTypeUUID));
    assert(driver && *driver);
    auto &d=**driver;
    void *verified=nullptr;
    assert(d.QueryInterface(driver,CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID),&verified)==0 && verified==driver);
    d.Release(driver);
    assert(d.Initialize(driver,&host)==0);
    device=readValue<ID>(kAudioObjectPlugInObject,kAudioPlugInPropertyDeviceList);
    assert(readValue<ID>(device,kAudioObjectPropertyClass)==kAudioDeviceClassID);
    CFStringRef uid=readValue<CFStringRef>(device,kAudioDevicePropertyDeviceUID);
    assert(CFEqual(uid,CFSTR("site.howlader.AudioSync.NativeOutput")));
    Addr translate{kAudioPlugInPropertyTranslateUIDToDevice,global,0};
    ID translated=0;
    UInt32 n=0;
    assert(d.GetPropertyData(driver,kAudioObjectPlugInObject,0,&translate,sizeof(uid),&uid,4,&n,&translated)==0 && translated==device);
    CFRelease(uid);
    assert(readValue<UInt32>(device,kAudioDevicePropertyDeviceCanBeDefaultDevice,kAudioObjectPropertyScopeOutput)==1);
    assert(readValue<UInt32>(device,kAudioDevicePropertyDeviceCanBeDefaultDevice,kAudioObjectPropertyScopeInput)==0);
    Addr input{kAudioDevicePropertyStreams,kAudioObjectPropertyScopeInput,0};
    assert(d.GetPropertyDataSize(driver,device,0,&input,0,nullptr,&n)==0 && n==0);
    stream=readValue<ID>(device,kAudioDevicePropertyStreams,kAudioObjectPropertyScopeOutput);
    auto fmt=readValue<AudioStreamBasicDescription>(stream,kAudioStreamPropertyVirtualFormat);
    assert(fmt.mSampleRate==48000 && fmt.mChannelsPerFrame==2 && fmt.mBytesPerFrame==8);
    Addr list{kAudioObjectPropertyControlList,global,0};
    ID controls[2]{};
    assert(d.GetPropertyData(driver,device,0,&list,0,nullptr,sizeof controls,&n,controls)==0 && n==sizeof controls);
    for (auto c:controls) {
        auto type=readValue<UInt32>(c,kAudioObjectPropertyClass);
        assert(readValue<UInt32>(c,kAudioControlPropertyScope)==kAudioObjectPropertyScopeOutput);
        assert(readValue<UInt32>(c,kAudioControlPropertyElement)==0);
        if (type==kAudioVolumeControlClassID) level=c;
        if (type==kAudioMuteControlClassID) mute=c;
    }
    assert(level && mute);
    puts("PASS: signed CFPlugIn factory, UID translation, stereo output-only default eligibility, volume and mute discovery");
    assert(writeValue(level,kAudioLevelControlPropertyScalarValue,NAN)!=noErr);
    assert(writeValue(level,kAudioLevelControlPropertyScalarValue,UInt16(2))==kAudioHardwareBadPropertySizeError);
    SetFixtureVolume(1.5f); assert(FixtureVolume()==1);
    SetFixtureVolume(-1); assert(FixtureVolume()==0);
    SetFixtureVolume(.5f);
    auto num=FixtureChanges();
    SetFixtureVolume(.5f);assert(FixtureChanges()==num);
    float db=readValue<float>(level,kAudioLevelControlPropertyDecibelValue);
    assert(fabs(db+6.0206f)<.001f);
    assert(fabs(readValue<float>(level,kAudioLevelControlPropertyConvertDecibelsToScalar,global,db)-.5f)<.0001f);
    assert(writeValue(level,kAudioLevelControlPropertyDecibelValue,0.f)==0 && FixtureVolume()==1);
    SetFixtureMuted(true);assert(FixtureMuted());SetFixtureMuted(false);
    puts("PASS: writable scalar/dB, mute, notifications, malformed sizes and nonfinite values");
    assert(d.StartIO(driver,device,1)==0 && d.StartIO(driver,device,2)==0);
    assert(readValue<UInt32>(device,kAudioDevicePropertyDeviceIsRunning));
    Float64 t0,t1;UInt64 h0,h1,s0,s1;
    assert(!d.GetZeroTimeStamp(driver,device,1,&t0,&h0,&s0));
    usleep(35000);
    assert(!d.GetZeroTimeStamp(driver,device,2,&t1,&h1,&s1));
    assert(t1>t0 && h1>h0 && s1==s0 && fmod(t1,512)==0);
    Boolean will=false, inplace=false;
    constexpr UInt32 op=kAudioServerPlugInIOOperationWriteMix;
    assert(!d.WillDoIOOperation(driver,device,1,op,&will,&inplace) && will && inplace);
    float pcm[2]={.75f,-.75f};
    AudioServerPlugInIOCycleInfo info{};
    SetFixtureVolume(.5f);
    assert(!d.BeginIOOperation(driver,device,1,op,1,&info));
    assert(!d.DoIOOperation(driver,device,stream,1,op,1,&info,pcm,nullptr));
    assert(!d.EndIOOperation(driver,device,1,op,1,&info));
    assert(pcm[0]==.75f && pcm[1]==-.75f);
    assert(!d.StopIO(driver,device,1) && readValue<UInt32>(device,kAudioDevicePropertyDeviceIsRunning));
    assert(!d.StopIO(driver,device,2) && !readValue<UInt32>(device,kAudioDevicePropertyDeviceIsRunning));
    assert(d.StopIO(driver,device,2)!=0);
    puts("PASS: multi-client clock, frame period, no PCM rewrite or second gain");
    CFRelease(factories);CFRelease(url);
    // Keep the plug-in loaded while Swift exercises the same instance.
}
