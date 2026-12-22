#import <Foundation/Foundation.h>
#include "../Bridge.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include <unistd.h>
// Optional physical output test. Supply only the synthetic 40 s stereo fixture.
struct Check {
    ~Check(){labStop();}
    bool route(){
        char name[512];double sr=0;
        labDevice(name,sizeof(name),&sr);
        return strstr(name,"MOMENTUM 4") && sr>=44100 && sr<=48000;
    }
    double seconds=0,length=0;float peaks[4]{},spectrum[56]{};
    bool read(){
        if(!route() || labStatus()!=0)return false;
        labMeters(peaks,spectrum,56,&seconds,&length);
        printf("position %.3f / %.2f   in %.1f %.1f   out %.1f %.1f dBFS\n",seconds,length,
            20*log10(fmax(.00001f,peaks[2])),20*log10(fmax(.00001f,peaks[3])),
            20*log10(fmax(.00001f,peaks[0])),20*log10(fmax(.00001f,peaks[1])));
        return true;
    }
};
int main(int argc,char **argv){
    @autoreleasepool{
        Check test;
        if(argc!=2 || !test.route())return 1;
        Band eq[8]{};
        for(auto &v:eq)v={500,1,0,0};
        Mix m{};m.level=-16;m.tone=m.noise=-90;m.width=1;
        labUpdate(m,eq);
        if(labStart(1,argv[1]))return 2;
        usleep(1460000);
        if(!test.read() || test.seconds<1 || fabs(test.length-40)>.2 || test.peaks[0]<=0 ||
           test.peaks[1]<=0 || fabs(test.peaks[0]/test.peaks[1]-2)>.2)return 3;
        labPause(1);usleep(600000);if(!test.read())return 4;
        double t=test.seconds;
        usleep(660000);
        if(!test.read() || fabs(test.seconds-t)>.001 || test.peaks[0]>.00001)return 5;
        labPause(0);usleep(1080000);
        if(!test.read() || test.seconds-t<.8 || test.peaks[0]<=0)return 6;
        labStop();
        if(labStatus()!=-1 || !test.route())return 7;
        m.level=-26;labUpdate(m,eq);
        if(labStart(0,nullptr))return 8;
        usleep(1150000);
        if(!test.read() || test.peaks[0]<=0 || test.peaks[1]<=0)return 9;
        labStop();
        if(!test.route())return 10;
        m.level=-8;m.carrier=200;m.beat=10;m.tone=-38;labUpdate(m,eq);
        if(labStart(3,nullptr))return 11;
        usleep(900000);
        if(!test.read() || test.peaks[2]!=0 || test.peaks[3]!=0 || fabs(20*log10(test.peaks[0])+46)>.15 ||
           fabs(20*log10(test.peaks[1])+46)>.15)return 12;
        labStop();
        puts("PASS stereo file, resampling, pause, resume, stop, synth demo, pure beats on MOMENTUM 4");
    }
    return 0;
}
