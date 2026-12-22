package studio.stereolab;

import java.util.Arrays;

/** Per-track stereo processor. The audio thread owns all filter and delay state. */
final class Processor {
    static final int[] HZ = {50,100,250,500,1000,2500,6000,12000};
    static final String[] ROOMS = {"关闭","录音室","音乐厅","影院","爵士俱乐部","宽阔声场"};
    static final String[] PRESETS = {"原声","清晰人声","古典","爵士","摇滚","电影","阅读","冥想"};
    private static final float[][] CURVES = {
        {0,0,0,0,0,0,0,0}, {-3,-2,-1,0,1,2,1,0}, {0,-1,-1,0,0,1,1.5f,2},
        {1,1,0,0,1.5f,1,.5f,-1}, {2,1,-1,-1,0,1.5f,1,1}, {3,2,0,-1,0,2,1,0},
        {-2,-1,0,0,0,-1,-2,-3}, {0,0,0,0,0,-1,-1,-2}
    };
    static final class Mix {
        float[] left=new float[8], right=new float[8];
        float level=-8, pan, width=100, cross, delayL, delayR, wet=20;
        float beat=10, base=200, tone=-34, noise=-80;
        int room;
        boolean swap, beats, bypass;
        Mix() {}
        Mix(Mix a) {
            left=a.left.clone(); right=a.right.clone();
            level=a.level; pan=a.pan; width=a.width; cross=a.cross;
            delayL=a.delayL; delayR=a.delayR; wet=a.wet; room=a.room;
            beat=a.beat; base=a.base; tone=a.tone; noise=a.noise;
            swap=a.swap; beats=a.beats; bypass=a.bypass;
        }
        static Mix preset(int i) {
            Mix m=new Mix();
            m.left=CURVES[i].clone(); m.right=m.left.clone();
            m.width=new int[]{100,100,110,98,106,120,92,100}[i];
            m.room=new int[]{0,0,2,4,0,3,0,2}[i];
            m.wet=new int[]{20,20,12,16,20,24,20,12}[i];
            m.beats=i>=6;
            if(i==7) m.beat=6;
            return m;
        }
    }

    private static final double TAU=2*Math.PI;
    private static final float[][] SPACE={
        {9,13,17,21,.16f,.03f},{13,17,23,31,.38f,.08f},{37,43,53,71,.82f,.12f},
        {22,31,47,57,.62f,.22f},{19,23,31,43,.56f,.07f},{12,24,37,59,.45f,.52f}
    };
    private static final class Eq {
        double b0,b1,b2,a2,z1,z2;
        void tune(int hz,float gain,int rate) {
            double w=TAU*Math.min(hz,rate*.465)/rate, v=Math.pow(10,gain/40.0);
            double t=Math.sin(w)*.5, a0=1+t/v;
            b0=(1+t*v)/a0; b1=-2*Math.cos(w)/a0; b2=(1-t*v)/a0; a2=(1-t/v)/a0;
        }
        float apply(float x) {
            double y=b0*x+z1;
            z1=b1*(x-y)+z2; z2=b2*x-a2*y;
            return (float)y;
        }
    }

    private final int rate;
    private final float smooth,lowPass;
    private final Eq[] filters=new Eq[16];
    private final float[][] delay=new float[4][16384];
    private final float[] lp=new float[4], hL=new float[8192], hR=new float[8192];
    private final int[] offset=new int[4];
    private Mix p;
    private double phaseL,phaseR;
    private int cursor,validHistory,head,seed=368;
    private float gainL,gainR,tGainL,tGainR,tTone,tNoise,tWet,tWidth,tCross,tDL,tDR;
    private float gainBeat,gainNoise,wet,width,cross,dl,dr,fx,wind,lowL,lowR;
    private boolean solo;
    float peakL,peakR;

    Processor(int sr) {
        if(sr<8000 || sr>192000) throw new IllegalArgumentException("采样率超出支持范围");
        rate=sr; smooth=(float)(1-Math.exp(-1/(sr*.012)));
        lowPass=(float)(1-Math.exp(-TAU*720/sr));
        for(int i=0;i<filters.length;i++) filters[i]=new Eq();
    }
    private static float db(float v) { return v<=-80?0:(float)Math.pow(10,v*.05); }
    private static float limit(float x) {
        if(!Float.isFinite(x)) return 0;
        if(Math.abs(x)<=.78f) return x;
        return Math.copySign(.78f+.20f*(float)Math.tanh((Math.abs(x)-.78f)*5),x);
    }
    private static float read(float[] history,int pos,float d) {
        int i=(int)d;
        float a=history[(pos-i)&8191];
        return a+(history[(pos-i-1)&8191]-a)*(d-i);
    }
    void set(Mix m,boolean pure) {
        if(m==p && pure==solo) return;
        solo=pure;
        for(int i=0;i<8;i++){
            filters[i].tune(HZ[i],m.left[i],rate);
            filters[i+8].tune(HZ[i],m.right[i],rate);
        }
        for(int i=0;i<4;i++) offset[i]=(int)(rate*SPACE[m.room][i]*.001);
        tGainL=db(m.level)*(1-Math.max(0,m.pan*.01f));
        tGainR=db(m.level)*(1+Math.min(0,m.pan*.01f));
        tTone=pure||m.beats?db(m.tone):0; tNoise=pure||m.beats?db(m.noise):0;
        tWet=m.room==0?0:m.wet*.01f;
        tWidth=m.width*(m.swap?-.01f:.01f); tCross=m.cross*.01f;
        tDL=m.delayL*rate*.001f; tDR=m.delayR*rate*.001f;
        if(p==null) {
            wet=tWet; width=tWidth; cross=tCross; dl=tDL; dr=tDR; fx=m.bypass?0:1;
        }
        p=m;
    }
    void process(float[] data,int frames,float fade) {
        peakL=peakR=0;
        float[] room=SPACE[p.room];
        for(int k=0;k<frames*2;k+=2) {
            float a=Float.isFinite(data[k])?data[k]:0, b=Float.isFinite(data[k+1])?data[k+1]:0;
            float l=a,r=b;
            for(int i=0;i<8;i++){ l=filters[i].apply(l); r=filters[i+8].apply(r); }
            width+=(tWidth-width)*smooth; cross+=(tCross-cross)*smooth;
            float mid=.5f*(l+r),side=.5f*(l-r)*width;
            l=mid+side; r=mid-side;
            lowL+=lowPass*(l-lowL); lowR+=lowPass*(r-lowR);
            float f=cross*(lowR-lowL); l+=f; r-=f;
            wet+=(tWet-wet)*smooth;
            if(wet>1e-6f){
                float sum=0;
                for(int i=0;i<4;i++){
                    float echo=validHistory>=offset[i]?delay[i][(cursor-offset[i])&16383]:0;
                    lp[i]+=.44f*(echo-lp[i]);
                    sum+=.5f*lp[i];
                }
                for(int i=0;i<4;i++){
                    float v=i==0?l:i==1?r:i==2?.68f*l+.32f*r:.68f*r+.32f*l;
                    delay[i][cursor]=Math.max(-6,Math.min(6,v+(lp[i]-sum)*room[4]));
                }
                cursor=(cursor+1)&16383;
                if(validHistory<16384) validHistory++;
                side=(l-r)*room[5];
                l=l*(1-.44f*wet)+wet*(.39f*(lp[0]+lp[2])+side);
                r=r*(1-.44f*wet)+wet*(.39f*(lp[1]+lp[3])-side);
            } else if(validHistory!=0) {
                validHistory=0;
                Arrays.fill(lp,0);
            }
            dl+=(tDL-dl)*smooth; dr+=(tDR-dr)*smooth;
            hL[head]=l; hR[head]=r;
            l=read(hL,head,dl); r=read(hR,head,dr); head=(head+1)&8191;
            gainL+=(tGainL-gainL)*smooth; gainR+=(tGainR-gainR)*smooth;
            fx+=((p.bypass?0:1)-fx)*smooth;
            gainBeat+=(tTone-gainBeat)*smooth; gainNoise+=(tNoise-gainNoise)*smooth;
            // The carriers stay independent even with crossfeed or mono enabled.
            if(gainBeat>1e-6f || gainNoise>1e-6f) {
                seed=1664525*seed+1013904223; wind+=.06f*(seed/2147483648f-wind);
                l+=(float)Math.sin(phaseL)*gainBeat+wind*gainNoise;
                r+=(float)Math.sin(phaseR)*gainBeat+wind*gainNoise;
                phaseL+=TAU*p.base/rate; phaseR+=TAU*(p.base+p.beat)/rate;
                if(phaseL>=TAU) phaseL-=TAU;
                if(phaseR>=TAU) phaseR-=TAU;
            }
            float dry=Math.max(gainL,gainR)*(1-fx);
            data[k]=limit((a*dry+l*gainL*fx)*fade);
            data[k+1]=limit((b*dry+r*gainR*fx)*fade);
            peakL=Math.max(peakL,Math.abs(data[k])); peakR=Math.max(peakR,Math.abs(data[k+1]));
        }
    }

    /** A repeating stereo arpeggio generated locally, with no bundled music. */
    static final class Demo {
        private static final int[][] NOTES={{50,57,60,65,69},{43,55,59,62,69},{48,55,59,64,67},{45,52,55,60,64}};
        private static final int[] ORDER={1,2,4,3,2,1,3,2};
        private final float[][] keys=new float[32][];
        private int at;
        Demo() {
            for(int n=0;n<32;n++){
                int j=n%8; int[] chord=NOTES[n/8];
                double hz=440*Math.pow(2,(chord[ORDER[j]]-69)/12.);
                double bass=440*Math.pow(2,(chord[0]-81)/12.);
                float[] a=keys[n]=new float[36000];
                for(int k=0;k<18000;k++){
                    double t=k/48000., w=t*TAU*hz;
                    double env=(1-Math.exp(-90*t))*Math.exp(-4*t);
                    if(k>15600) env*=(18000-k)/2400.;
                    float x=(float)(.21*env*(Math.sin(w)+.18*Math.sin(2.003*w)+.05*Math.sin(3*w)));
                    float y=j%4==0?(float)(.14*env*Math.sin(t*TAU*bass)):0;
                    a[k*2]=x*(j%2==1?.42f:1)+y; a[k*2+1]=x*(j%2==0?.42f:1)+y;
                }
            }
        }
        void fill(float[] buf,int frames) {
            for(int k=0;k<frames*2;k++) {
                buf[k]=keys[at/36000][at%36000];
                if(++at==32*36000) at=0;
            }
        }
    }
}
