#include "../Engine.mm"
#include <cassert>
#include <iostream>
#define check(e) do { if(!(e)){ std::cerr<<"Fail: "<<#e<<" line "<<__LINE__<<"\n"; abort();} }while(0)
Settings neutral(){
    Settings s{};
    s.p.width=1;s.p.tone=s.p.noise=-90;
    for(int i=0;i<8;i++)s.bands[i]={float(64<<i),1,0,0};
    return s;
}
auto makeDSP(Settings s,double sr=48000){
    auto d=make_unique<Processor>(sr);d->set(s);
    for(int i=0;i<24000;++i)d->process({});
    return d;
}
void testAudio(){
    auto s=neutral();auto d=makeDSP(s);
    auto x=d->process({.1,-.2});check(fabs(x.l-.1)<.0001 && fabs(x.r+.2)<.0001);
    s.p.swap=1;d=makeDSP(s);x=d->process({.1,-.2});check(x.r>.099 && x.l<-.199);
    s.p.bypass=1;d=makeDSP(s);x=d->process({.1,-.2});check(x.l>.099 && x.r<-.199);
    s=neutral();s.p.width=0;d=makeDSP(s);x=d->process({.1,-.1});check(fabs(x.l)+fabs(x.r)<.00001);
    s=neutral();s.p.pan=1;d=makeDSP(s);x=d->process({.2,.2});check(!x.l && x.r>.19);
    s=neutral();s.p.blend=.4;d=makeDSP(s);x=d->process({.2,0});check(x.r>.003);
    s=neutral();s.p.delayRight=5;d=makeDSP(s);
    for(int i=0;i<241;i++){x=d->process(i?Frame{}:Frame{.1,.1});check((x.r>.099)==(i==240));}
    puts("PASS stereo, balance, mono, crossfeed, bypass, swap, 5 ms delay");
    for(double sr:{44100.,48000.,96000.,192000.}){
        s=neutral();s.bands[2]={1000,1,6,-6};d=makeDSP(s,sr);
        double l=0,r=0;
        for(int i=0;i<int(sr);i++){
            float a=.10*sin(tau*i*1000/sr);
            x=d->process({a,a});l+=x.l*x.l;r+=x.r*x.r;
        }
        check(fabs(10*log10(l/r)-12)<.02);
        check(fabs(labResponse(s.bands,sr,1000,1)+6)<.001);
    }
    puts("PASS independent EQ and displayed response 44.1–192 kHz");
    for(int i=1;i<=5;i++){
        s=neutral();s.p.room=i;s.p.mix=.5;d=makeDSP(s);d->process({.2,0});
        double tail=0;for(int j=0;j<7000;j++)tail+=fabs(d->process({}).r);
        check(tail>.01);
    }
    s=neutral();s.p.width=0;s.p.tone=-34;s.p.beat=10;s.p.carrier=200;
    d=makeDSP(s);int left=0,right=0;
    Frame last{};
    for(int i=0;i<96000;i++){x=d->process({});left+=last.l<0 && x.l>=0;right+=last.r<0 && x.r>=0;last=x;}
    check(abs(left-400)<=1 && abs(right-420)<=1);
    puts("PASS five rooms, independent 200 / 210 Hz carriers after mono matrix");
    for(int i=0;i<128;i++){
        for(auto &b:s.bands)b={i%2?30.f:18000.f,i%3?8.f:.25f,12,-12};
        d->set(s);
        for(int j=0;j<512;j++){x=d->process({j?.9f:NAN,-3});check(isfinite(x.l)&&isfinite(x.r)&&fabs(x.l)<1&&fabs(x.r)<1);}
    }
    puts("PASS peak bounds, nonfinite samples, live filter changes");
    Pipe pipe;Frame f[2]={{.5f,.3f},{.25f,.2f}};
    for(int i=0;i<80000;++i){check(pipe.push(f,2));check(pipe.pull(1,0).l==.5f);check(pipe.pull(1,0,true).l==.25f);}
    auto q=make_unique<Session>(2,0,48000);q->target=1;
    q->mail.send(neutral());
    float first[128],second[128];fill_n(first,128,.2f);fill_n(second,128,-.2f);
    struct List { UInt32 count;AudioBuffer buffers[2]; } in={2,{{1,sizeof(first),first},{1,sizeof(second),second}}};
    Session::input(0,nullptr,(AudioBufferList*)&in,nullptr,nullptr,nullptr,q.get());
    Frame a[64];AudioBufferList out{1,{{2,sizeof(a),a}}};
    Session::render(q.get(),nullptr,nullptr,0,64,&out);
    check(q->meter.peak[2]>.19 && q->meter.peak[3]>.19);
    check(q->meter.peak[0]<q->meter.peak[2] && q->meter.peak[1]<q->meter.peak[3]);
    check(a[60].l>0 && a[60].r<0 && q->error==0);
    in.count=1;in.buffers[0]=out.mBuffers[0];
    Session::input(0,nullptr,(AudioBufferList*)&in,nullptr,nullptr,nullptr,q.get());check(q->received==192);
    puts("PASS ring buffer wrap and simulated planar / interleaved tap callbacks");
    q->source=1;q->paused=true;
    unsigned before=q->pipe.read.load();
    for(int j=0;j<13;j++)Session::render(q.get(),nullptr,nullptr,0,64,&out);
    check(q->pipe.read==before && q->fade==0);
    q->paused=false;
    Session::render(q.get(),nullptr,nullptr,0,64,&out);
    check(q->pipe.read>before && q->fade>0);
    q->source=2;q->ticks=48000*6;
    fill_n(first,128,0);fill_n(second,128,0);
    in.count=2;in.buffers[0]={1,sizeof(first),first};
    Session::input(0,nullptr,(AudioBufferList*)&in,nullptr,nullptr,nullptr,q.get());
    check(q->ticks>q->lastSignal+48000*4);
    for(int v=0;v<80;v++)q->meter.finish(0);
    check(q->meter.peak[2]<.0001f && q->meter.peak[3]<.0001f);
    puts("PASS separate input/output peaks and silence decay");
    second[0]=.2f;
    Session::input(0,nullptr,(AudioBufferList*)&in,nullptr,nullptr,nullptr,q.get());
    check(q->ticks==q->lastSignal);
    puts("PASS pause/resume buffer and silent tap recovery");
}
void fileTest(){
    NSString *path=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".wav"]];
    NSURL *url=[NSURL fileURLWithPath:path];auto fmt=pcm(44100);
    AudioFileID wav=nullptr;
    check(!AudioFileCreateWithURL((__bridge CFURLRef)url,kAudioFileWAVEType,&fmt,kAudioFileFlags_EraseFile,&wav));
    Demo music;Frame data[4410];for(auto &x:data)x=music.next(44100);
    UInt32 len=sizeof(data);check(!AudioFileWriteBytes(wav,false,0,&len,data));
    AudioFileClose(wav);
    Pipe pipe;FilePlayer p;
    check(p.open(path.fileSystemRepresentation,48000,pipe));
    for(int i=0;i<1000&&!p.eof;i++)usleep(1000);
    check(p.eof && !p.failed && abs(int(pipe.written)-4800)<10);
    check([[NSFileManager defaultManager] removeItemAtURL:url error:nil]);
    puts("PASS WAV decode and 44.1 → 48 kHz resampling");
}
int main(){@autoreleasepool{testAudio();fileTest();}return 0;}
