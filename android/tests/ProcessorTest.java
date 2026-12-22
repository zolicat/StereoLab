package studio.stereolab;
import java.util.Arrays;

public final class ProcessorTest {
    static float[] signal(Processor.Mix m,boolean tone,int rate) {
        float[] a=new float[rate*2];
        if(!tone) for(int i=0;i<rate;i++) a[i*2]=(float)(.25*Math.sin(2*Math.PI*1000*i/rate));
        Processor p=new Processor(rate);
        p.set(m,tone); p.process(a,rate,1);
        return a;
    }
    static double rms(float[] a,int ch) {
        double sum=0;
        for(int i=a.length/2+ch;i<a.length;i+=2) sum+=a[i]*a[i];
        return Math.sqrt(sum*4/a.length);
    }
    static double hz(float[] a,int ch) {
        int n=0;
        for(int i=2+ch;i<a.length;i+=2) if(a[i-2]<=0 && a[i]>0) n++;
        return n;
    }
    public static void main(String[] args) {
        for(int rate:new int[]{22050,44100,48000,96000,192000}){
            Processor.Mix s=new Processor.Mix(); s.level=0;
            float[] a=signal(s,false,rate);
            double ref=rms(a,0);
            assert Math.abs(ref-.176777)<.0002 && rms(a,1)==0;
            s.swap=true;
            a=signal(s,false,rate);
            assert rms(a,0)==0 && Math.abs(rms(a,1)-ref)<.0002;
            s.width=0;
            a=signal(s,false,rate);
            assert Math.abs(rms(a,0)-rms(a,1))<1e-5;
            s.pan=-100;
            assert rms(signal(s,false,rate),1)==0;
            s.bypass=true;
            assert Math.abs(rms(signal(s,false,rate),0)-ref)<.0002;
            s=new Processor.Mix();
            a=signal(s,true,rate);
            assert hz(a,0)==200 && hz(a,1)==210;
            s.level=0; s.left[4]=6;
            assert Math.abs(rms(signal(s,false,rate),0)/ref-1.995)<.005;
            s=new Processor.Mix(); s.delayL=10;
            a=new float[rate*2]; a[rate]=.5f;
            Processor delay=new Processor(rate); delay.set(s,false); delay.process(a,rate,1);
            assert a[rate]==0 && a[rate+2*Math.round(rate*.01f)]>.08;
            s.delayL=0; s.cross=45;
            assert rms(signal(s,false,rate),1)>.001;
            for(int room=1;room<=5;room++){
                Processor p=new Processor(rate); s=new Processor.Mix(); s.room=room;
                p.set(s,false); Arrays.fill(a,0); a[rate]=.2f;
                p.process(a,rate,1);
                boolean tail=false;
                for(int i=rate+2;i<a.length;i++) if(Math.abs(a[i])>.00001) tail=true;
                assert tail;
                Arrays.fill(a,0);a[rate*2-2]=.55f;p.process(a,rate,1);
                // A previous room must not replay its tail after a long dry period.
                Processor.Mix dry=new Processor.Mix(s); dry.wet=0;
                Arrays.fill(a,0);p.set(dry,false);p.process(a,rate,1);
                Arrays.fill(a,0);p.set(s,false);p.process(a,rate,1);
                assert p.peakL<1e-6f && p.peakR<1e-6f : "stale reverberation "+room+" at "+rate;
            }
            Processor p=new Processor(rate);
            for(int i=0;i<8;i++){
                s=Processor.Mix.preset(i); s.delayL=30; s.delayR=29.5f;
                Arrays.fill(s.left,12); s.level=0;
                p.set(s,false); Arrays.fill(a,3); a[0]=Float.NaN; a[3]=Float.POSITIVE_INFINITY;
                p.process(a,rate,1);
                for(float x:a) assert Float.isFinite(x) && Math.abs(x)<.981;
                p.process(a,rate,0); assert p.peakL==0 && p.peakR==0;
            }
            System.out.println("PASS "+rate+" Hz   EQ / L-R / width / pan / dry / beats / delay / crossfeed / rooms / limiter / fade");
        }
    }
}
