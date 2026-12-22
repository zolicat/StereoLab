#import <Foundation/Foundation.h>
#include "../Bridge.h"
#include <unistd.h>
#include <cstdio>
int main(){
    @autoreleasepool{
        char name[512];double sr=0;
        labDevice(name,sizeof(name),&sr);
        printf("Device sample rate: %.0f Hz\n",sr);
        if(!sr)return 1;
        Band bands[8]{};
        for(auto& b:bands)b={1000,1,0,0};
        Mix mix{};
        mix.level=-100;mix.tone=-100;mix.noise=-100;mix.width=1;
        labUpdate(mix,bands);
        for(int i=0;i<3;i++){
            int err=labStart(3,nullptr);
            if(err){printf("open error %d\n",err);return 2;}
            usleep(420000);
            double t=0,d=0;float peaks[4]{},spectrum[56]{};
            labMeters(peaks,spectrum,56,&t,&d);
            err=labStatus();
            labStop();
            printf("Cycle %d · render %.3f s · peaks %.1f / %.1f · status %d\n",i+1,t,peaks[0],peaks[1],err);
            if(t<0.05||peaks[0]!=0||peaks[1]!=0||err||labStatus()!=-1)return 3;
        }
        puts("PASS silent Core Audio output, stop and reopen");
    }
    return 0;
}
