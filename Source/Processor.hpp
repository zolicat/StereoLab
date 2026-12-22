#pragma once
#include "Bridge.h"
#include <cmath>
#include <complex>
#include <array>
#include <algorithm>
#include <atomic>
#include <cstring>
#include <cstdint>

namespace studio {
using namespace std;
constexpr double tau = 6.283185307179586;
struct Settings { Mix p{}; Band bands[8]{}; };
// One publisher, one reader. Each owns a slot. The third slot is exchanged,
// with the dirty bit and slot ID published in a single atomic operation.
struct Mail {
    Settings slots[3]{};
    atomic<unsigned> middle{1};
    unsigned write = 2, read = 0;
    void send(const Settings& s) {
        slots[write] = s;
        write = middle.exchange(write | 4, memory_order_acq_rel) & 3;
    }
    bool receive(Settings &s) {
        if (!(middle.load(memory_order_acquire)&4)) return false;
        read = middle.exchange(read, memory_order_acq_rel)&3;
        s = slots[read];
        return true;
    }
};
struct Biquad {
    double b0=1,b1=0,b2=0,a1=0,a2=0;
    double z1=0,z2=0;
    void tune(Band b, int ch, double rate){
        double w=tau*clamp(double(b.frequency),18.,rate*.465)/rate;
        double v=pow(10.,clamp(double(ch?b.right:b.left),-15.,15.)/40.);
        double t=sin(w)/(2*clamp(double(b.q),.25,8.));
        double a0=1+t/v;
        b0=(1+t*v)/a0; b1=a1=-2*cos(w)/a0; b2=(1-t*v)/a0; a2=(1-t/v)/a0;
    }
    double response(double hz,double rate) const {
        auto r=polar(1.,-tau*hz/rate);
        return 20*log10(max(1e-10,abs((b0+b1*r+b2*r*r)/(1.+a1*r+a2*r*r))));
    }
    float apply(float x) {
        double y=b0*x+z1; z1=b1*x-a1*y+z2; z2=b2*x-a2*y;
        if(!isfinite(y)){z1=z2=0;return 0;}
        return float(y);
    }
};
struct Frame { float l=0,r=0; };
inline Frame lerpf(Frame a,Frame b,float t){return {a.l+(b.l-a.l)*t,a.r+(b.r-a.r)*t};}
inline float db(float d){return d<=-80 ? 0 : powf(10,d*.05f);}
inline float sat(float x){
    if(!isfinite(x))return 0;
    const float v=fabsf(x);
    return v<=.78f ? x : copysignf(.78f+.20f*tanhf((v-.78f)*5),x);
}
struct Spatial {
    float delay[4][32768]{};
    float lp[4]{};
    int cursor=0, offset[4]{};
    float feedback=0,early=0;
    void set(int type,double sr){
        // Four decorrelated paths, orthogonal feedback matrix, low-pass damping.
        static constexpr float rooms[][6]={{9,13,17,21,.16,.03},{13,17,23,31,.38,.08},
            {37,43,53,71,.82,.12},{22,31,47,57,.62,.22},{19,23,31,43,.56,.07},{12,24,37,59,.45,.52}};
        auto &p=rooms[clamp(type,0,5)];
        feedback=p[4]; early=p[5];
        for(int i=0;i<4;++i)offset[i]=int(sr*p[i]*.001);
    }
    Frame process(Frame x,float m){
        float a[4],s=0;
        for(int i=0;i<4;i++){
            lp[i]+=.44f*(delay[i][(cursor-offset[i])&32767]-lp[i]);
            a[i]=lp[i];s+=a[i]*.5f;
        }
        float b[4]={x.l,x.r,.68f*x.l+.32f*x.r,.68f*x.r+.32f*x.l};
        for(int i=0;i<4;i++)delay[i][cursor]=clamp(b[i]+(a[i]-s)*feedback,-6.f,6.f);
        cursor=(cursor+1)&32767;
        float side=(x.l-x.r)*early;
        return {x.l*(1-.44f*m)+m*(.39f*(a[0]+a[2])+side),
                x.r*(1-.44f*m)+m*(.39f*(a[1]+a[3])-side)};
    }
};
struct Processor {
    double rate, phaseL=0,phaseR=0;
    Settings settings{};
    Biquad eq[2][8]{};
    Frame history[8192]{}, low{};
    Spatial space;
    int head=0;
    uint32_t seed=368;
    float gL=0,gR=0,beatGain=0,noiseGain=0,fx=0,swap=0,width=1,cross=0,wet=0,dl=0,dr=0;
    float smooth,lpFactor,tL=0,tR=0,tBeat=0,tNoise=0,wind=0;
    bool ready=false;
    explicit Processor(double sr):rate(sr), smooth(1-exp(-1/(sr*.012))),lpFactor(1-exp(-tau*720/sr)){}
    void set(const Settings &s){
        const auto &p=s.p;
        for(int i=0;i<8;++i) if(!ready || memcmp(&s.bands[i],&settings.bands[i],sizeof(Band))!=0)
            for(int ch=0;ch<2;++ch) eq[ch][i].tune(s.bands[i],ch,rate);
        if(!ready || p.room!=settings.p.room) space.set(int(p.room),rate);
        settings=s;
        tL=db(p.level)*(1-max(0.f,p.pan));
        tR=db(p.level)*(1+min(0.f,p.pan));
        tBeat=db(p.tone);tNoise=db(p.noise);
        if(!ready){ width=p.width; cross=p.blend; wet=p.mix; swap=p.swap;
            dl=p.delayLeft*rate*.001;dr=p.delayRight*rate*.001; fx=1-p.bypass;ready=true; }
    }
    void approach(float &v,float target){v+=(target-v)*smooth;}
    Frame process(Frame raw){
        auto &p=settings.p;
        if(!isfinite(raw.l))raw.l=0;
        if(!isfinite(raw.r))raw.r=0;
        Frame x=raw;
        for(int i=0;i<8;++i){x.l=eq[0][i].apply(x.l);x.r=eq[1][i].apply(x.r);}
        approach(swap,p.swap);approach(width,p.width);approach(cross,p.blend);
        float mid=.5f*(x.l+x.r), side=.5f*(x.l-x.r)*width*(1-2*swap);
        x={mid+side,mid-side};
        low.l+=lpFactor*(x.l-low.l);low.r+=lpFactor*(x.r-low.r);
        float f=cross*(low.r-low.l);
        x={x.l+f,x.r-f};
        approach(wet,p.room==0?0:p.mix);
        x=space.process(x,wet);
        approach(dl,p.delayLeft*rate*.001);approach(dr,p.delayRight*rate*.001);
        history[head]=x;
        auto delayed=[this](float d){
            int i=int(d);
            return lerpf(history[(head-i)&8191],history[(head-i-1)&8191],d-i);
        };
        x={delayed(dl).l,delayed(dr).r};
        head=(head+1)&8191;
        approach(fx,1-p.bypass);approach(gL,tL);approach(gR,tR);
        approach(beatGain,tBeat);approach(noiseGain,tNoise);
        // Generate beats after the matrix so the two carriers never crossfeed.
        if(beatGain>0.000001f || noiseGain>0.000001f){
            seed=1664525*seed+1013904223;
            wind+=.06f*((float(seed)/2147483648.f-1)-wind);
            float ambience=wind*noiseGain;
            x.l+=sin(phaseL)*beatGain+ambience; x.r+=sin(phaseR)*beatGain+ambience;
            phaseL+=tau*p.carrier/rate; phaseR+=tau*(p.carrier+p.beat)/rate;
            if(phaseL>=tau)phaseL-=tau;
            if(phaseR>=tau)phaseR-=tau;
        }
        // Bypass keeps the same preamp headroom, but neutralizes balance and FX.
        x=lerpf({raw.l*dbLevel(),raw.r*dbLevel()},{x.l*gL,x.r*gR},fx);
        return {sat(x.l),sat(x.r)};
    }
    float dbLevel() const {return max(gL,gR);}
};
struct Demo {
    uint64_t position=0;
    Frame next(double sr){
        static constexpr int notes[4][5]={{50,57,60,65,69},{43,55,59,62,69},{48,55,59,64,67},{45,52,55,60,64}};
        double t=position++/sr;
        auto key=[](int n,double t,double decay){
            double w=t*tau*440*exp2((n-69)/12.);
            return float((sin(w)+.18*sin(2.003*w)+.05*sin(3*w))*exp(-t*decay)*(1-exp(-t*90)));
        };
        Frame y{};
        int tick=int(t/.375);
        for(int i=max(0,tick-10);i<=tick;++i){
            int j=i%8;
            auto &chord=notes[(i/8)%4];
            static const int order[]={1,2,4,3,2,1,3,2};
            double age=t-.375*i;
            float a=key(chord[order[j]],age,3.1)*.105f;
            float b=j==0?key(chord[0]-12,age,1.8)*.14f:0;
            y.l+=a*(j%2?.45f:1)+b;y.r+=a*(j%2?1:.45f)+b;
        }
        return y;
    }
};
// Separate audio clocks (process tap / hardware output). A small elastic
// stereo buffer corrects drift without blocking either realtime callback.
struct Pipe {
    static constexpr unsigned cap=65536;
    Frame ring[cap]{};
    atomic<unsigned> written{0},read{0};
    double phase=0; bool running=false;
    unsigned freeSpace() const {return cap-(written.load()-read.load());}
    bool push(const Frame *frames,unsigned n){
        unsigned w=written.load(memory_order_relaxed);
        if(n>cap-(w-read.load(memory_order_acquire)))return false;
        for(unsigned i=0;i<n;i++)ring[(w+i)&(cap-1)]=frames[i];
        written.store(w+n,memory_order_release);
        return true;
    }
    Frame pull(double ratio,unsigned target,bool eof=false){
        unsigned r=read.load(memory_order_relaxed), n=written.load(memory_order_acquire)-r;
        if(!n || (n<2 && !eof)){running=false;return {};}
        if(!running && n<target && !eof)return {};
        running=true;
        if(target>0) ratio*=1+clamp((double(n)-target)*.000002,-.005,.005);
        Frame out=lerpf(ring[r&(cap-1)],ring[(r+(n>1))&(cap-1)],phase);
        phase+=ratio;
        unsigned skip=min(n,unsigned(phase));phase-=unsigned(phase);
        read.store(r+skip,memory_order_release);
        return out;
    }
};
}
