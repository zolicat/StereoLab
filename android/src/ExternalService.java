package studio.stereolab;

import android.app.*;
import android.content.*;
import android.media.audiofx.AudioEffect;
import android.os.*;

/** User-started, notification-visible effects only. No audio capture or audio focus. */
public final class ExternalService extends Service {
    static final String SESSION="studio.stereolab.SESSION", GLOBAL="studio.stereolab.GLOBAL", STOP="studio.stereolab.DISCONNECT";
    static final String PREF="external";
    static boolean active;
    private static ExternalService instance;
    static String status="尚未开启";
    static String detail="先开启会话模式，再打开播放器播放音乐。";
    static boolean stereo, linked, global;
    private ExternalRack rack;
    private int id=-1;
    private String player="";
    private final Handler main=new Handler(Looper.getMainLooper());
    private final Runnable expire=()->{if(active && rack==null) end("等待超时，已关闭");};
    private final Runnable update=()->{
        if(rack==null) return;
        try {
            if(!rack.ready()) throw new IllegalStateException();
            rack.configure(gains(this),pan(this));
        } catch(RuntimeException e) {end("系统已撤回音效控制，已关闭");}
    };
    private final BroadcastReceiver sessions=new BroadcastReceiver() {
        @Override public void onReceive(Context context,Intent intent){
            if(!active || global) return;
            int sid;String pkg;
            try {
                sid=intent.getIntExtra(AudioEffect.EXTRA_AUDIO_SESSION,-1);
                pkg=intent.getStringExtra(AudioEffect.EXTRA_PACKAGE_NAME);
            } catch(RuntimeException bad){return;}
            if(sid<=0 || pkg==null || pkg.length()>160 || !pkg.matches("[a-zA-Z0-9_.]+") || getPackageName().equals(pkg))return;
            if(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION.equals(intent.getAction())){
                if(id==sid && player.equals(pkg)) waitForPlayer();
            } else if(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION.equals(intent.getAction())){
                if(rack!=null && (!pkg.equals(player) || id==sid))return;
                connect(sid,pkg);
            }
        }
    };

    static float[] gains(Context c){
        SharedPreferences prefs=c.getSharedPreferences(PREF,MODE_PRIVATE);
        float[] a=new float[8];
        for(int i=0;i<8;i++) a[i]=prefs.getInt("g"+i,0);
        return a;
    }
    static int pan(Context c){return c.getSharedPreferences(PREF,MODE_PRIVATE).getInt("pan",0);}
    static void apply(){
        if(instance!=null && linked){
            instance.main.removeCallbacks(instance.update);
            instance.main.postDelayed(instance.update,45);
        }
    }
    static void disconnect(Context c){
        if(instance!=null) instance.end("已关闭");
        else c.stopService(new Intent(c,ExternalService.class));
    }
    @Override public IBinder onBind(Intent i){return null;}
    @Override public void onCreate(){
        super.onCreate();
        instance=this;
        getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel(PREF,"外部音效控制",NotificationManager.IMPORTANCE_LOW));
        IntentFilter filter=new IntentFilter(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION);
        filter.addAction(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION);
        if(Build.VERSION.SDK_INT>=33)registerReceiver(sessions,filter,Context.RECEIVER_EXPORTED);
        else registerReceiver(sessions,filter);
    }
    @Override public int onStartCommand(Intent i,int flags,int startId) {
        if(i==null || STOP.equals(i.getAction())){end("已关闭");return START_NOT_STICKY;}
        active=true;
        global=GLOBAL.equals(i.getAction());
        try {
            status="正在启动"; notifyState();
            if(global)connect(0,"");else waitForPlayer();
        } catch(RuntimeException denied) {end("设备不允许后台音效服务");}
        return START_NOT_STICKY;
    }
    private void notifyState(){
        PendingIntent open=PendingIntent.getActivity(this,11,new Intent(this,ExternalActivity.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop=PendingIntent.getService(this,12,new Intent(this,ExternalService.class).setAction(STOP),PendingIntent.FLAG_IMMUTABLE);
        Notification n=new Notification.Builder(this,PREF).setContentTitle("声场 · 外部音效")
                .setContentText(status).setSmallIcon(R.drawable.wave).setContentIntent(open).setOnlyAlertOnce(true)
                .addAction(android.R.drawable.ic_menu_close_clear_cancel,"关闭",stop).setOngoing(true).build();
        startForeground(12,n);
    }
    private void clear(){
        main.removeCallbacksAndMessages(null);
        id=-1;player="";stereo=false;linked=false;
        if(rack!=null){rack.close();rack=null;}
    }
    private void waitForPlayer(){
        clear();
        status="等待播放器开放会话";
        detail="现在去网易云播放一首歌。若已在播放，请彻底关闭播放器再打开。等待 10 分钟后自动结束。";
        main.postDelayed(expire,600000);notifyState();
    }
    private void connect(int sid,String pkg){
        clear();
        try{
            rack=ExternalRack.attach(sid,gains(this),pan(this));
            id=sid;player=pkg;stereo=rack.stereo;linked=true;
            status=global?"系统混音效果已启用":"已连接播放器会话";
            detail=rack.label+(global?" · 设备可能让部分音轨跳过处理，请听辨验证。":" · "+pkg+" · 会话 "+sid);
            rack.effect.setControlStatusListener((e,granted)->main.post(()->{
                if(!granted && rack!=null && rack.effect==e) end("音效已由其他应用控制");
            }));
            rack.effect.setEnableStatusListener((e,on)->main.post(()->{
                if(!on && rack!=null && rack.effect==e) end("系统已关闭音效");
            }));
            notifyState();
        } catch(RuntimeException error) {
            end(global?"当前设备未开放全局均衡或已有音效占用":"未能连接该会话，检查播放器内置音效");
        }
    }
    private void end(String why){
        clear();active=false;global=false;status=why;
        detail="未处理外部音频，可重新选择模式。";
        stopForeground(STOP_FOREGROUND_REMOVE);stopSelf();
    }
    @Override public void onDestroy(){
        unregisterReceiver(sessions);clear();
        if(active){status="服务已停止";detail="请重新开启外部音效。";}
        instance=null;active=false;global=false;
        super.onDestroy();
    }
}
