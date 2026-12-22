package studio.stereolab;

import android.app.*;
import android.content.*;
import android.media.*;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.net.Uri;
import android.os.*;
import java.io.IOException;
import java.util.Arrays;
import java.util.concurrent.atomic.AtomicLong;

public final class PlaybackService extends Service {
    static final int DEMO=0, FILE=1, PURE=2;
    static final String CHANNEL="playback";
    final class Connection extends Binder { PlaybackService service(){return PlaybackService.this;} }
    private final Connection binder=new Connection();
    private final Handler main=new Handler(Looper.getMainLooper());
    private AudioManager audio;
    private AudioFocusRequest focus;
    private MediaSession session;
    private final AudioAttributes attr=new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build();
    private final BroadcastReceiver noisy=new BroadcastReceiver(){
        @Override public void onReceive(Context c,Intent i){
            if(AudioManager.ACTION_AUDIO_BECOMING_NOISY.equals(i.getAction())) pause("耳机已断开，请确认输出");
        }
    };
    private final Runnable expire=()->{ if(paused()) stop("已暂停 10 分钟，播放已停止"); };
    private Engine engine;
    volatile Processor.Mix mix=new Processor.Mix();
    int source=DEMO;
    String title="内置试听";
    String message="";
    Uri file;
    int minutes;
    private String fileTitle;
    private static final String TOGGLE="studio.stereolab.TOGGLE", STOP="studio.stereolab.STOP";

    @Override public void onCreate(){
        super.onCreate();
        audio=getSystemService(AudioManager.class);
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN).setAudioAttributes(attr)
                .setOnAudioFocusChangeListener(change->{ if(change<0) pause("音频焦点已切换"); },main).build();
        getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel(CHANNEL,"播放控制",NotificationManager.IMPORTANCE_LOW));
        session=new MediaSession(this,"StereoLab");
        session.setCallback(new MediaSession.Callback(){
            @Override public void onPlay(){ if(paused()) toggle(); }
            @Override public void onPause(){ pause(""); }
            @Override public void onStop(){ stop(""); }
            @Override public void onSeekTo(long ms){ seek(ms); }
        });
        IntentFilter filter=new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
        if(Build.VERSION.SDK_INT>=33) registerReceiver(noisy,filter,Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(noisy,filter);
    }
    @Override public IBinder onBind(Intent i){ return binder; }
    @Override public int onStartCommand(Intent i,int flags,int id){
        if(i!=null && STOP.equals(i.getAction())) stop("");
        else if(i!=null && TOGGLE.equals(i.getAction()) && active()) toggle();
        if(!active()) stopSelf(id);
        return START_NOT_STICKY;
    }
    @Override public void onDestroy(){
        stop(""); session.release(); unregisterReceiver(noisy); super.onDestroy();
    }
    private PendingIntent command(String action) {
        return PendingIntent.getService(this,0,new Intent(this,PlaybackService.class).setAction(action),PendingIntent.FLAG_IMMUTABLE);
    }
    private void notifyPlayer(){
        if(engine==null) return;
        boolean playing=!paused();
        long commands=PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|PlaybackState.ACTION_PLAY_PAUSE|PlaybackState.ACTION_STOP;
        if(duration()>0) commands|=PlaybackState.ACTION_SEEK_TO;
        session.setMetadata(new MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE,title)
                .putLong(MediaMetadata.METADATA_KEY_DURATION,duration()>0?duration():-1).build());
        session.setPlaybackState(new PlaybackState.Builder().setActions(commands)
                .setState(playing?PlaybackState.STATE_PLAYING:PlaybackState.STATE_PAUSED,position(),playing?1:0).build());
        PendingIntent open=PendingIntent.getActivity(this,0,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE);
        Notification n=new Notification.Builder(this,CHANNEL).setSmallIcon(R.drawable.wave).setContentTitle(title)
                .setContentText(playing?"声场 · 正在播放":"声场 · 已暂停").setContentIntent(open).setOnlyAlertOnce(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setOngoing(playing)
                .addAction(playing?android.R.drawable.ic_media_pause:android.R.drawable.ic_media_play,playing?"暂停":"播放",command(TOGGLE))
                .addAction(android.R.drawable.ic_menu_close_clear_cancel,"停止",command(STOP))
                .setStyle(new Notification.MediaStyle().setMediaSession(session.getSessionToken()).setShowActionsInCompactView(0,1)).build();
        startForeground(11,n);
    }
    void select(int mode,Uri uri,String name){
        stop("");
        if(uri!=null) {file=uri; fileTitle=name;}
        source=mode;
        title=mode==DEMO?"内置试听":mode==PURE?"纯节拍":fileTitle;
    }
    boolean active(){return engine!=null;}
    boolean paused(){return active() && engine.hold;}
    float peak(boolean left){return !active()||paused()?0:left?engine.left:engine.right;}
    long position(){return active()?engine.positionMs:0;}
    long duration(){return active()?engine.durationMs:0;}
    long remaining(){return active()?engine.timerMs:minutes*60000L;}
    int rate(){return active()?engine.rate:0;}
    String output(){return !active()?"跟随系统输出":paused()?"已暂停":engine.route;}
    void setTimer(int n){minutes=n; if(engine!=null) engine.timerChange.set(n*60000L);}
    void seek(long ms){
        if(engine!=null && duration()>0) engine.seekTo.set(Math.max(0,Math.min(ms,duration()-1)));
    }
    void toggle(){
        if(active() && !paused()){pause("");return;}
        if(audio.requestAudioFocus(focus)!=AudioManager.AUDIOFOCUS_REQUEST_GRANTED){
            message="暂时无法取得播放权限，请结束通话后再试"; return;
        }
        message=""; main.removeCallbacks(expire);
        if(!active()) {
            engine=new Engine(source,file,minutes);
            try{
                startForegroundService(new Intent(this,PlaybackService.class));
                session.setActive(true); notifyPlayer();
                engine.start();
            } catch(RuntimeException e) {stop("系统暂时无法启动播放服务");}
        } else {
            engine.deviceId=-1; engine.hold=false; notifyPlayer();
        }
    }
    void pause(String why){
        if(engine==null || engine.hold) return;
        engine.hold=true; message=why;
        audio.abandonAudioFocusRequest(focus);
        main.postDelayed(expire,600000); notifyPlayer();
    }
    void stop(String why){
        message=why;
        main.removeCallbacks(expire);
        if(engine!=null) {
            engine.cancelled=true; engine=null;
            audio.abandonAudioFocusRequest(focus);
        }
        session.setPlaybackState(new PlaybackState.Builder()
                .setState(PlaybackState.STATE_STOPPED,0,0).build());
        session.setActive(false);
        session.setMetadata(new MediaMetadata.Builder().build());
        stopForeground(STOP_FOREGROUND_REMOVE); stopSelf();
    }

    static String routeName(int type){
        switch(type){
            case AudioDeviceInfo.TYPE_WIRED_HEADSET:
            case AudioDeviceInfo.TYPE_WIRED_HEADPHONES: return "有线耳机";
            case AudioDeviceInfo.TYPE_LINE_ANALOG: return "模拟线路";
            case AudioDeviceInfo.TYPE_USB_DEVICE:
            case AudioDeviceInfo.TYPE_USB_ACCESSORY:
            case AudioDeviceInfo.TYPE_USB_HEADSET: return "USB 音频";
            case AudioDeviceInfo.TYPE_BLUETOOTH_A2DP:
            case AudioDeviceInfo.TYPE_BLUETOOTH_SCO:
            case AudioDeviceInfo.TYPE_BLE_HEADSET:
            case AudioDeviceInfo.TYPE_BLE_SPEAKER:
            case AudioDeviceInfo.TYPE_BLE_BROADCAST: return "蓝牙音频";
            case AudioDeviceInfo.TYPE_BUILTIN_SPEAKER:
            case AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE: return "设备扬声器";
            case AudioDeviceInfo.TYPE_BUILTIN_EARPIECE: return "听筒";
            default: return "其他输出";
        }
    }
    private final class Engine extends Thread {
        final int mode;
        final Uri uri;
        final AtomicLong seekTo=new AtomicLong(-1),timerChange=new AtomicLong(-1);
        volatile int rate,deviceId=-1;
        volatile boolean hold,cancelled;
        volatile String route="正在连接";
        volatile float left,right;
        volatile long durationMs,positionMs,timerMs;
        Engine(int source,Uri f,int limit) {
            super("StereoLab-Audio");mode=source;uri=f;timerMs=limit*60000L;
        }
        private void routing(AudioRouting sender){
            if(engine!=this || hold || cancelled) return;
            AudioDeviceInfo d=sender.getRoutedDevice();
            if(d==null) return;
            if(deviceId!=-1 && deviceId!=d.getId()) {
                pause("输出设备已改变，请确认后继续"); return;
            }
            route=routeName(d.getType()); deviceId=d.getId();
        }
        @Override public void run(){
            String result="";
            try(Decoder decoder=mode==FILE?new Decoder(PlaybackService.this,uri):null) {
                Processor.Demo demo=mode==DEMO?new Processor.Demo():null;
                if(cancelled) return;
                rate=decoder==null?48000:decoder.rate;
                durationMs=decoder==null?0:decoder.durationMs;
                stream(decoder,demo);
                if(!cancelled) result=timerMs==0 && timed?"定时已结束":"播放结束";
            } catch(Exception e) {
                result="播放失败，请选择可读取的本地单声道或立体声音乐";
            }
            String finalMessage=result;
            main.post(()->{
                if(engine==this) {
                    if(timed && timerMs==0) minutes=0;
                    PlaybackService.this.stop(finalMessage);
                }
            });
        }
        private boolean timed;
        private void stream(Decoder decoder,Processor.Demo demo) throws Exception {
            AudioFormat fmt=new AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_FLOAT)
                    .setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build();
            int min=AudioTrack.getMinBufferSize(rate,AudioFormat.CHANNEL_OUT_STEREO,AudioFormat.ENCODING_PCM_FLOAT);
            if(min<=0) throw new IOException("输出不支持该采样率");
            AudioTrack track=new AudioTrack.Builder().setAudioAttributes(attr).setAudioFormat(fmt)
                    .setTransferMode(AudioTrack.MODE_STREAM).setBufferSizeInBytes(Math.max(min*2,8192)).build();
            AudioRouting.OnRoutingChangedListener listener=this::routing;
            try {
                track.addOnRoutingChangedListener(listener,main);
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO);
                float[] data=new float[1024];
                Processor dsp=new Processor(rate);
                long frames=0,remaining=timerMs*rate/1000;
                timed=remaining>0;
                boolean playing=false;
                while(!cancelled) {
                    long limit=timerChange.getAndSet(-1);
                    if(limit>=0) {remaining=limit*rate/1000; timed=limit>0; timerMs=limit;}
                    long jump=seekTo.getAndSet(-1);
                    if(jump>=0 && decoder!=null){
                        track.pause(); track.flush(); playing=false;
                        decoder.seek(jump); frames=jump*rate/1000; positionMs=jump;
                        dsp=new Processor(rate);
                        main.post(()->{if(engine==this) notifyPlayer();});
                    }
                    if(hold){
                        if(playing) {track.pause();playing=false;}
                        Thread.sleep(35); continue;
                    }
                    if(!playing) {
                        track.play(); playing=true;
                        main.post(()->{if(engine==this){routing(track); notifyPlayer();}});
                    }
                    int n=data.length/2;
                    if(decoder!=null) {
                        n=decoder.read(data);
                        if(n<0) break;
                        if(n==0) continue;
                    } else if(demo!=null) demo.fill(data,n);
                    else Arrays.fill(data,0);
                    if(timed) n=(int)Math.min(n,remaining);
                    dsp.set(mix,mode==PURE);
                    dsp.process(data,n,timed?Math.min(1,remaining/(rate*3f)):1);
                    left=Math.max(dsp.peakL,left*.93f);right=Math.max(dsp.peakR,right*.93f);
                    int at=0;
                    while(at<n*2 && !cancelled) {
                        int count=track.write(data,at,n*2-at,AudioTrack.WRITE_BLOCKING);
                        if(count<=0) throw new IOException("写入音频失败");
                        at+=count;
                    }
                    frames+=n; positionMs=frames*1000/rate;
                    if(timed) {
                        remaining-=n; timerMs=remaining*1000/rate;
                        if(remaining==0) break;
                    }
                }
                if(!cancelled) {
                    long end=SystemClock.elapsedRealtime()+track.getBufferSizeInFrames()*1000L/rate+40;
                    while(!cancelled && SystemClock.elapsedRealtime()<end) Thread.sleep(10);
                }
            } finally {
                track.removeOnRoutingChangedListener(listener);
                track.pause(); track.flush(); track.release();
            }
        }
    }
}
