package studio.stereolab;

/** Map the eight user bands to the actual bands exposed by the device. */
final class ExternalCurve {
    static float sample(float[] db, double hz) {
        if (hz <= Processor.HZ[0]) return db[0];
        for (int i=1;i<Processor.HZ.length;i++) {
            double hi=Processor.HZ[i],lo=Processor.HZ[i-1];
            if(hz<=hi) return (float)(db[i-1]+(db[i]-db[i-1])*Math.log(hz/lo)/Math.log(hi/lo));
        }
        return db[db.length-1];
    }
    static float trim(float[] db) {
        float peak=0;
        for(float value:db) peak=Math.max(peak,value);
        return peak;
    }
    static short level(float[] db, double hz, short lo,short hi) {
        return (short)Math.max(lo,Math.min(hi,Math.round((sample(db,hz)-trim(db))*100)));
    }
    static float balance(int channel,int pan) {
        return -Math.max(0,channel==0?pan:-pan)*.24f;
    }
}
