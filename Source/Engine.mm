#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <AudioToolbox/AudioToolbox.h>
#include "Processor.hpp"
#include <thread>
#include <memory>
#include <unistd.h>
using namespace studio;
namespace {
template<typename T> bool get(AudioObjectID id, AudioObjectPropertySelector key, T &out, UInt32 qs=0,const void *q=nullptr){
    AudioObjectPropertyAddress a{key,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
    UInt32 size=sizeof(T);
    return AudioObjectGetPropertyData(id,&a,qs,q,&size,&out)==noErr;
}
AudioDeviceID current(){
    AudioDeviceID d=0;
    get(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice,d);
    return d;
}
double sampleRate(AudioDeviceID d){
    double rate=0;if(d)get(d,kAudioDevicePropertyNominalSampleRate,rate);return rate;
}
AudioStreamBasicDescription pcm(double rate){
    return {rate,kAudioFormatLinearPCM,kAudioFormatFlagIsFloat|kAudioFormatFlagIsPacked,8,1,8,2,32,0};
}
struct FilePlayer {
    ExtAudioFileRef file=nullptr;
    std::thread worker;
    atomic<bool> quit{false},eof{false},failed{false};
    double duration=0;
    ~FilePlayer(){
        quit=true;
        if(worker.joinable())worker.join();
        if(file)ExtAudioFileDispose(file);
    }
    bool open(const char *path,double rate,Pipe &pipe){
        if(!path||!*path)return false;
        NSURL* url=[NSURL fileURLWithPath:[NSString stringWithUTF8String:path]];
        if(ExtAudioFileOpenURL((__bridge CFURLRef)url,&file))return false;
        auto fmt=pcm(rate);
        AudioStreamBasicDescription original{};
        SInt64 length=0;UInt32 size=sizeof(original);
        if(ExtAudioFileGetProperty(file,kExtAudioFileProperty_FileDataFormat,&size,&original) || original.mSampleRate<=0)return false;
        size=sizeof(length);
        if(!ExtAudioFileGetProperty(file,kExtAudioFileProperty_FileLengthFrames,&size,&length))
            duration=length/original.mSampleRate;
        if(ExtAudioFileSetProperty(file,kExtAudioFileProperty_ClientDataFormat,sizeof(fmt),&fmt))return false;
        worker=std::thread([this,&pipe]{
            @autoreleasepool{
                Frame samples[4096];
                while(!quit.load()){
                    if(pipe.freeSpace()<4096){usleep(12000);continue;}
                    UInt32 n=4096;
                    AudioBufferList b{1,{{2,sizeof(samples),samples}}};
                    if(ExtAudioFileRead(file,&n,&b)){failed=true;break;}
                    if(!n)break;
                    pipe.push(samples,n);
                }
                eof=true;
            }
        });
        return true;
    }
};
struct Meter {
    static constexpr unsigned N=2048;
    float peaks[4]{};
    atomic<float> peak[4]{};
    atomic<float> history[N]{};
    atomic<unsigned> count{0};
    void feed(Frame x,unsigned i,Frame input){
        peaks[2]=max(peaks[2],fabsf(input.l));peaks[3]=max(peaks[3],fabsf(input.r));
        peaks[0]=max(peaks[0],fabsf(x.l));peaks[1]=max(peaks[1],fabsf(x.r));
        history[i&(N-1)].store((x.l+x.r)*.5f,memory_order_relaxed);
    }
    void finish(unsigned i){
        count.store(i,memory_order_release);
        for(int ch=0;ch<4;ch++){peak[ch].store(peaks[ch]);peaks[ch]*=.80f;}
    }
    void read(float *out,int n,double sr){
        float a[N];unsigned pos=count.load(memory_order_acquire);
        for(unsigned i=0;i<N;i++)a[i]=history[(pos+i)&(N-1)].load(memory_order_relaxed)*(.5f-.5f*cosf(tau*i/N));
        for(int j=0;j<n;++j){
            double freq=48*pow(min(17000.,sr*.45)/48,j/double(max(1,n-1)));
            double c=2*cos(tau*freq/sr),b=0,d=0;
            for(float x:a){double z=x+c*b-d;d=b;b=z;}
            out[j]=clamp(float((10*log10(1e-16+(b*b+d*d-c*b*d)*16/(N*N))+72)/72),0.f,1.f);
        }
    }
};
struct Session {
    int source;
    AudioDeviceID device=0,aggregate=0;
    AudioObjectID tap=0;
    AudioDeviceIOProcID io=nullptr;
    AudioUnit output=nullptr;
    double rate,ratio=1;
    unsigned target=0;
    Processor dsp;
    Demo demo;
    Mail mail;
    Meter meter;
    Pipe pipe;
    FilePlayer player;
    atomic<int> error{0};
    atomic<uint64_t> ticks{0},received{0};
    atomic<bool> closing{false},paused{false};
    atomic<float> fade{1};
    double started=0;
    uint64_t lastRendered=0;
    std::atomic<uint64_t> lastSignal{0};
    Session(int s,AudioDeviceID d,double sr):source(s),device(d),rate(sr),dsp(sr){}
    ~Session(){
        if(io){AudioDeviceStop(aggregate,io);AudioDeviceDestroyIOProcID(aggregate,io);}
        if(aggregate)AudioHardwareDestroyAggregateDevice(aggregate);
        if(tap)AudioHardwareDestroyProcessTap(tap);
        if(output){AudioOutputUnitStop(output);AudioUnitUninitialize(output);AudioComponentInstanceDispose(output);}
    }
    static OSStatus input(AudioDeviceID,const AudioTimeStamp*,const AudioBufferList *in,const AudioTimeStamp*,AudioBufferList*,const AudioTimeStamp*,void* ctx){
        auto &s=*static_cast<Session*>(ctx);
        if(!in || !in->mNumberBuffers)return noErr;
        const auto &a=in->mBuffers[0];
        bool planar=in->mNumberBuffers==2 && a.mNumberChannels==1 && in->mBuffers[1].mNumberChannels==1;
        if(!planar && !(in->mNumberBuffers==1 && a.mNumberChannels==2)){s.error=6;return noErr;}
        if(!a.mData || (planar && !in->mBuffers[1].mData))return noErr;
        auto l=(const float*)a.mData;
        auto r=planar?(const float*)in->mBuffers[1].mData:l+1;
        unsigned n=a.mDataByteSize/(sizeof(float)*a.mNumberChannels);
        if(planar)n=min(n,in->mBuffers[1].mDataByteSize/4);
        Frame tmp[512];
        bool audible=false;
        for(unsigned off=0;off<n;off+=512){
            unsigned count=min(512u,n-off);
            for(unsigned j=0;j<count;j++){auto k=(off+j)*a.mNumberChannels;tmp[j]={l[k],r[k]};audible|=(fabsf(l[k])+fabsf(r[k])>0.00001f);}
            if(!s.pipe.push(tmp,count)){s.error=8;break;}
        }
        if(audible)s.lastSignal.store(s.ticks.load(memory_order_relaxed),memory_order_relaxed);
        s.received.fetch_add(n,memory_order_relaxed);
        return noErr;
    }
    static OSStatus render(void *ctx,AudioUnitRenderActionFlags*,const AudioTimeStamp*,UInt32,UInt32 n,AudioBufferList *out){
        auto &s=*static_cast<Session*>(ctx);
        if(!out || out->mNumberBuffers!=1 || out->mBuffers[0].mDataByteSize<n*8 || !out->mBuffers[0].mData){
            s.error=6;return kAudio_ParamError;
        }
        Settings next;
        if(s.mail.receive(next))s.dsp.set(next);
        Frame *p=(Frame*)out->mBuffers[0].mData;
        unsigned pos=s.meter.count.load(memory_order_relaxed);
        float envelope=s.fade.load();
        bool pausedNow=s.paused.load();
        bool ending=s.closing.load() || pausedNow;
        for(UInt32 i=0;i<n;++i){
            Frame x;
            if(s.source==0)x=s.demo.next(s.rate);
            if(s.source==1 && !pausedNow)x=s.pipe.pull(1,0,s.player.eof.load(memory_order_relaxed));
            if(s.source==2)x=s.pipe.pull(s.ratio,s.target);
            Frame y=s.dsp.process(x);
            if(ending)envelope=max(0.f,envelope-float(1/(.012*s.rate)));
            else envelope=min(1.f,envelope+float(1/(.012*s.rate)));
            p[i]={y.l*envelope,y.r*envelope};s.meter.feed(p[i],pos++,x);
        }
        s.fade.store(envelope);s.meter.finish(pos);s.ticks.fetch_add(n,memory_order_relaxed);
        return noErr;
    }
    int makeTap(){
        pid_t pid=getpid();AudioObjectID me=0;
        if(!get(kAudioObjectSystemObject,kAudioHardwarePropertyTranslatePIDToProcessObject,me,sizeof(pid),&pid) || !me)return 4;
        auto desc=[[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[@(me)]];
        desc.privateTap=YES;
        desc.name=@"StereoLab · 系统声音";
        desc.muteBehavior=CATapMutedWhenTapped;
        if(AudioHardwareCreateProcessTap(desc,&tap) || !tap)return 5;
        AudioStreamBasicDescription fmt{};
        if(!get(tap,kAudioTapPropertyFormat,fmt) || fmt.mChannelsPerFrame!=2 || fmt.mBitsPerChannel!=32 ||
            !(fmt.mFormatFlags&kAudioFormatFlagIsFloat) || fmt.mSampleRate<16000 || fmt.mSampleRate>192000)return 6;
        NSDictionary *spec=@{
            @kAudioAggregateDeviceNameKey:@"StereoLab · Tap",
            @kAudioAggregateDeviceUIDKey:NSUUID.UUID.UUIDString,
            @kAudioAggregateDeviceIsPrivateKey:@YES,
            // Starting must not wait for another app to begin playback.
            @kAudioAggregateDeviceTapAutoStartKey:@NO,
            @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:desc.UUID.UUIDString}]
        };
        if(AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)spec,&aggregate))return 7;
        double sr=sampleRate(aggregate);
        if(sr<16000||sr>192000)return 6;
        ratio=sr/rate;target=unsigned(sr*.025);
        if(AudioDeviceCreateIOProcID(aggregate,input,this,&io) || AudioDeviceStart(aggregate,io))return 5;
        return 0;
    }
    int start(const char *path){
        if(source==1 && !player.open(path,rate,pipe))return 3;
        AudioComponentDescription desc{kAudioUnitType_Output,kAudioUnitSubType_HALOutput,kAudioUnitManufacturer_Apple,0,0};
        AudioComponent c=AudioComponentFindNext(nullptr,&desc);
        auto fmt=pcm(rate);
        AURenderCallbackStruct cb{render,this};
        if(!c || AudioComponentInstanceNew(c,&output) ||
           AudioUnitSetProperty(output,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&device,sizeof(device)) ||
           AudioUnitSetProperty(output,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&fmt,sizeof(fmt)) ||
           AudioUnitSetProperty(output,kAudioUnitProperty_SetRenderCallback,kAudioUnitScope_Input,0,&cb,sizeof(cb)) ||
           AudioUnitInitialize(output) || AudioOutputUnitStart(output))return 2;
        if(source==2)return makeTap();
        return 0;
    }
};
std::unique_ptr<Session> session;
Settings latest;
}
void labUpdate(Mix params,const Band *eight){
    latest.p=params;
    memcpy(latest.bands,eight,sizeof(latest.bands));
    if(session)session->mail.send(latest);
}
void labDevice(char *name,int capacity,double *rate){
    AudioDeviceID d=current();*rate=sampleRate(d);
    CFStringRef str=nil;
    if(capacity<1)return;
    *name=0;
    if(d && get(d,kAudioObjectPropertyName,str) && str){
        if(!CFStringGetCString(str,name,capacity,kCFStringEncodingUTF8))*name=0;
        CFRelease(str);
    }
}
int labStart(int source,const char *path){
    labStop();
    AudioDeviceID d=current();
    double rate=sampleRate(d);
    if(!d || rate<16000 || rate>192000)return 1;
    session=make_unique<Session>(source,d,rate);
    session->mail.send(latest);
    int result=session->start(path);
    if(result)session.reset();
    else session->started=CFAbsoluteTimeGetCurrent();
    return result;
}
void labPause(int pause){if(session)session->paused=bool(pause);}
void labStop(){
    if(session){
        session->closing=true;
        for(int i=0;i<45 && session->fade.load()>0;i++)usleep(1000);
        session.reset();
    }
}
int labStatus(){
    if(!session)return -1;
    auto &s=*session;
    if(s.error.load())return s.error.load();
    if(current()!=s.device || sampleRate(s.device)!=s.rate)return 9;
    if(s.player.failed)return 3;
    if(s.source==1 && s.player.eof && s.pipe.freeSpace()==Pipe::cap)return -1;
    const auto frames=s.ticks.load();
    if(frames!=s.lastRendered){
        s.lastRendered=frames;
        s.started=CFAbsoluteTimeGetCurrent();
    }else if(CFAbsoluteTimeGetCurrent()-s.started>3)return 2;
    // Silence is valid while a player is paused. Keep the tap ready and
    // tell the UI to distinguish a silent tap from generated beat tones.
    if(s.source==2 && frames>s.lastSignal.load()+s.rate*4)return 10;
    return 0;
}
void labMeters(float *levels,float *spectrum,int count,double *seconds,double *duration){
    if(!session)return;
    auto &s=*session;
    for(int i=0;i<4;++i)levels[i]=s.meter.peak[i].load();
    s.meter.read(spectrum,count,s.rate);
    *seconds=(s.source==1?s.pipe.read.load():s.ticks.load())/s.rate;
    *duration=s.player.duration;
}
float labResponse(const Band *eight,double rate,float frequency,int right){
    Biquad filter;double total=0;
    for(int b=0;b<8;b++){filter.tune(eight[b],right,rate);total+=filter.response(frequency,rate);}
    return float(total);
}
