package studio.stereolab;
public final class ExternalCurveTest {
    public static void main(String[] args) {
        float[] gains={-3,3,1,0,0,1,-2,2};
        for(int i=0;i<8;i++) assert ExternalCurve.sample(gains,Processor.HZ[i])==gains[i];
        assert Math.abs(ExternalCurve.sample(gains,Math.sqrt(50*100)))<.0001;
        assert ExternalCurve.sample(gains,1)==-3 && ExternalCurve.sample(gains,22050)==2;
        assert ExternalCurve.level(gains,50,(short)-400,(short)400)==-400;
        for(int hz=20;hz<20000;hz++) assert ExternalCurve.level(gains,hz,(short)-900,(short)900)<=0;
        assert ExternalCurve.balance(0,100)==-24 && ExternalCurve.balance(1,100)==0;
        assert ExternalCurve.balance(1,-50)==-12 && ExternalCurve.balance(0,-50)==0;
        System.out.println("PASS external EQ interpolation, limits, balance and gain compensation");
    }
}
