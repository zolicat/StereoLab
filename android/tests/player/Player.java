package studio.reference.player;
import android.app.Activity;
import android.content.Intent;
import android.media.*;
import android.media.audiofx.AudioEffect;
import android.os.Bundle;
import android.widget.Button;

public final class Player extends Activity {
    private AudioTrack track;
    private boolean advertise;
    private void broadcast(String action){
        if(advertise) sendBroadcast(new Intent(action)
                .putExtra(AudioEffect.EXTRA_AUDIO_SESSION,track.getAudioSessionId())
                .putExtra(AudioEffect.EXTRA_PACKAGE_NAME,getPackageName()));
    }
    @Override public void onCreate(Bundle b){
        super.onCreate(b);
        advertise=getIntent().getBooleanExtra("session",true);
        short[] pcm=new short[96000];
        for(int i=0;i<48000;i++){
            pcm[2*i]=pcm[2*i+1]=(short)(600*(Math.sin(i*2*Math.PI*125/48000)+Math.sin(i*2*Math.PI*2500/48000)));
        }
        track=new AudioTrack.Builder().setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA).build()).setAudioFormat(new AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                .setSampleRate(48000).build()).setBufferSizeInBytes(pcm.length*2)
                .setTransferMode(AudioTrack.MODE_STATIC).build();
        track.write(pcm,0,pcm.length);track.setLoopPoints(0,48000,-1);
        Button stop=new Button(this);
        stop.setText((advertise?"Open session ":"No broadcast ")+track.getAudioSessionId()+"  /  Stop");
        stop.setOnClickListener(v->finish());setContentView(stop);
        track.play();
        broadcast(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION);
    }
    @Override public void onDestroy(){
        broadcast(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION);
        track.stop();track.release();super.onDestroy();
    }
}
