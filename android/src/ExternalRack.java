package studio.stereolab;

import android.media.audiofx.AudioEffect;
import android.media.audiofx.DynamicsProcessing;
import android.media.audiofx.Equalizer;
import android.os.Build;

/** Never enables two effects at once or takes over an already-enabled effect. */
abstract class ExternalRack implements AutoCloseable {
    final AudioEffect effect;
    final String label;
    final boolean stereo;
    private boolean owned;

    ExternalRack(AudioEffect e, String name,boolean stereo) {
        effect=e; label=name; this.stereo=stereo;
    }
    static ExternalRack attach(int session,float[] db,int pan) {
        if(session>0 && Build.VERSION.SDK_INT>=28) {
            try {return Advanced.create(session).open(db,pan);}
            catch(RuntimeException | LinkageError unsupported) { /* Try the device equalizer instead. */ }
        }
        return new Basic(new Equalizer(0,session)).open(db,pan);
    }
    final ExternalRack open(float[] db,int pan){
        try {
            if(!effect.hasControl() || effect.getEnabled()) throw new IllegalStateException();
            configure(db,pan);
            owned=true;
            if(effect.setEnabled(true)!=AudioEffect.SUCCESS || !ready()) throw new IllegalStateException();
            return this;
        } catch(RuntimeException e) {close();throw e;}
    }
    final boolean ready(){return owned && effect.hasControl() && effect.getEnabled();}
    abstract void configure(float[] db,int pan);
    @Override public final void close() {
        try { if(owned && effect.hasControl()) effect.setEnabled(false); }
        catch(RuntimeException ignored) { /* The player may already have destroyed this session. */ }
        finally {owned=false;effect.release();}
    }

    private static final class Basic extends ExternalRack {
        private final Equalizer eq;
        Basic(Equalizer e) {
            super(e,"系统均衡器",false);eq=e;
        }
        @Override void configure(float[] db,int pan) {
            short[] range=eq.getBandLevelRange();
            int n=eq.getNumberOfBands();
            if(n<1 || n>128) throw new IllegalStateException();
            for(short i=0;i<n;i++) {
                short value=ExternalCurve.level(db,eq.getCenterFreq(i)/1000.,range[0],range[1]);
                eq.setBandLevel(i,value);
                if(Math.abs(eq.getBandLevel(i)-value)>100) throw new IllegalStateException();
            }
        }
    }

    @android.annotation.TargetApi(28)
    private static final class Advanced extends ExternalRack {
        final DynamicsProcessing dsp;
        private static final int[] CUTOFF={71,158,354,707,1581,3873,8485,20000};
        Advanced(DynamicsProcessing e) {super(e,"八段均衡 · 左右平衡",true);dsp=e;}
        static Advanced create(int session) {
            DynamicsProcessing.Config cfg=new DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,2,true,8,false,0,false,0,false).build();
            return new Advanced(new DynamicsProcessing(0,session,cfg));
        }
        @Override void configure(float[] db,int pan) {
            if(dsp.getChannelCount()!=2) throw new IllegalStateException();
            float trim=ExternalCurve.trim(db);
            for(int ch=0;ch<2;ch++) {
                float gain=ExternalCurve.balance(ch,pan)-trim;
                dsp.setInputGainbyChannel(ch,gain);
                if(Math.abs(dsp.getInputGainByChannelIndex(ch)-gain)>.5f) throw new IllegalStateException();
            }
            for(int i=0;i<8;i++) {
                dsp.setPreEqBandAllChannelsTo(i,new DynamicsProcessing.EqBand(true,CUTOFF[i],db[i]));
                if(Math.abs(dsp.getPreEqBandByChannelIndex(0,i).getGain()-db[i])>.5f) throw new IllegalStateException();
            }
        }
    }
}
