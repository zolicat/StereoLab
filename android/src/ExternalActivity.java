package studio.stereolab;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import static studio.stereolab.Controls.*;

public final class ExternalActivity extends Activity {
    private final Handler handler=new Handler(Looper.getMainLooper());
    private TextView status,detail,session,global,stop,balance;
    private SeekBar pan;
    private LinearLayout sliders;
    private String last="";
    private SharedPreferences prefs;
    private final Runnable refresh=new Runnable(){
        @Override public void run(){ sync(); handler.postDelayed(this,500); }
    };
    private int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    private LinearLayout line(boolean column){
        LinearLayout l=new LinearLayout(this);
        if(column)l.setOrientation(LinearLayout.VERTICAL);
        else l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }
    private TextView text(String s,int size,int color,boolean bold){
        TextView t=new TextView(this);t.setText(s);t.setTextColor(color);t.setTextSize(size);
        if(bold)t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setGravity(Gravity.CENTER_VERTICAL);return t;
    }
    private TextView button(String label,Runnable r){
        TextView t=text(label,14,INK,true);t.setGravity(Gravity.CENTER);
        t.setBackground(press(SURFACE,dp(7)));t.setFocusable(true);t.setOnClickListener(v->r.run());return t;
    }
    private void space(LinearLayout box,int n){box.addView(new Space(this),dp(n),dp(n));}
    private void fit(LinearLayout row,View v,int h){row.addView(v,new LinearLayout.LayoutParams(0,dp(h),1));}
    private void start(boolean mix){
        Intent i=new Intent(this,ExternalService.class).setAction(mix?ExternalService.GLOBAL:ExternalService.SESSION);
        try{startForegroundService(i);}
        catch(RuntimeException e){Toast.makeText(this,"系统不允许开启，请返回前台重试。",Toast.LENGTH_LONG).show();}
    }
    private void confirm(){
        new AlertDialog.Builder(this).setTitle("尝试系统混音均衡？")
            .setMessage("可能同时影响游戏、视频及提示音。请先调低音量。部分手机和直通输出会忽略该效果，关闭即可解除。")
            .setNegativeButton("取消",null).setPositiveButton("尝试开启",(d,i)->start(true)).show();
    }
    private void sync(){
        String state=ExternalService.status+ExternalService.detail;
        if(last.equals(state)) return;
        last=state;
        status.setText("●  "+ExternalService.status);
        status.setTextColor(ExternalService.linked?SIGNAL:PAPER);
        detail.setText(ExternalService.detail);
        session.setBackground(press(ExternalService.active&&!ExternalService.global?SIGNAL:SURFACE,dp(7)));
        global.setBackground(press(ExternalService.global?SIGNAL:SURFACE,dp(7)));
        session.setEnabled(!ExternalService.active || ExternalService.global);
        global.setEnabled(!ExternalService.global);
        stop.setEnabled(ExternalService.active);stop.setAlpha(ExternalService.active?1:.45f);
        pan.setEnabled(ExternalService.stereo);
        balance.setText(ExternalService.stereo?"左右平衡":"左右平衡 · 需播放器提供双声道处理");
        ((View)pan.getParent()).setVisibility(ExternalService.stereo?View.VISIBLE:View.GONE);
    }
    private void preset(int i){
        SharedPreferences.Editor e=prefs.edit();
        for(int k=0;k<8;k++){
            int db=i<0?(k<4?-9:0):Math.round(Processor.Mix.preset(i).left[k]);
            e.putInt("g"+k,db);
        }
        e.putInt("pan",0).apply();
        bindSliders();ExternalService.apply();last="";sync();
    }
    private void bindSliders(){
        sliders.removeAllViews();
        float[] values=ExternalService.gains(this);
        for(int i=0;i<8;i++){
            int hz=Processor.HZ[i];
            addSlider(hz+" Hz","g"+i,(int)values[i],12);
        }
        balance=text("",13,MUTED,true); sliders.addView(balance);
        pan=addSlider("L / R","pan",ExternalService.pan(this),100);
    }
    private SeekBar addSlider(String title,String key,int value,int max){
        LinearLayout row=line(false);
        TextView label=text(title,12,INK,true);label.setTypeface(Typeface.MONOSPACE);
        TextView reading=text("",13,RUST,true);reading.setGravity(Gravity.CENTER_VERTICAL|Gravity.END);
        row.addView(label,dp(70),dp(42));
        SeekBar bar=new SeekBar(this);
        bar.setMax(2*max);bar.setProgress(value+max);bar.setContentDescription(title);
        bar.setThumbTintList(android.content.res.ColorStateList.valueOf(SIGNAL));
        bar.setProgressTintList(android.content.res.ColorStateList.valueOf(RUST));
        String unit=max==100?"%":" dB";
        reading.setText(value+unit);
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar b){}
            public void onStopTrackingTouch(SeekBar b){}
            public void onProgressChanged(SeekBar b,int progress,boolean fromUser){
                if(!fromUser)return;
                int n=progress-max;
                reading.setText(n+unit);
                prefs.edit().putInt(key,n).apply();ExternalService.apply();
            }
        });
        fit(row,bar,44);row.addView(reading,dp(53),dp(42));sliders.addView(row);return bar;
    }

    @Override protected void onCreate(Bundle saved){
        super.onCreate(saved);prefs=getSharedPreferences(ExternalService.PREF,MODE_PRIVATE);
        ScrollView scroller=new ScrollView(this);scroller.setBackgroundColor(PAPER);
        if(Build.VERSION.SDK_INT>=30){
            getWindow().setDecorFitsSystemWindows(false);
            scroller.setOnApplyWindowInsetsListener((v,w)->{
                Insets p=w.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout());
                v.setPadding(p.left,p.top,p.right,p.bottom);return w;
            });
        }
        getWindow().setStatusBarColor(PAPER);getWindow().setNavigationBarColor(PAPER);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        LinearLayout root=line(true);int m=dp(Math.max(16,(getResources().getConfiguration().screenWidthDp-600)/2));
        root.setPadding(m,dp(12),m,dp(22));scroller.addView(root);
        LinearLayout top=line(false);top.addView(button("‹  返回",this::finish),dp(65),dp(42));space(top,14);
        fit(top,text("外部音效",22,INK,true),46);
        stop=button("关闭",()->ExternalService.disconnect(this));top.addView(stop,dp(60),dp(42));
        root.addView(top);space(root,12);
        LinearLayout deck=line(true);deck.setBackground(panel(INK,dp(13)));deck.setPadding(dp(16),dp(15),dp(16),dp(15));
        status=text("",17,PAPER,true);detail=text("",13,0xffd5d5c7,false);
        deck.addView(status);space(deck,7);deck.addView(detail);root.addView(deck);
        space(root,12);
        LinearLayout modes=line(false);
        session=button("播放器会话",()->start(false));global=button("全局兼容",this::confirm);
        fit(modes,session,46);space(modes,8);fit(modes,global,46);root.addView(modes);
        space(root,12);root.addView(text("播放器不提供会话时可试全局兼容。点「低频测试」再切回「原声」，比较同一段音乐。",13,MUTED,false));
        space(root,16);root.addView(text("外部均衡",18,INK,true));space(root,9);
        LinearLayout presetRow=line(false);
        fit(presetRow,button("原声",()->preset(0)),42);space(presetRow,5);
        fit(presetRow,button("人声",()->preset(1)),42);space(presetRow,5);
        fit(presetRow,button("摇滚",()->preset(4)),42);space(presetRow,5);
        fit(presetRow,button("低频测试",()->preset(-1)),42);
        root.addView(presetRow);space(root,8);
        sliders=line(true);root.addView(sliders);bindSliders();
        space(root,12);
        root.addView(text("八个调节点会适配设备的频段，并为增益预留余量。参数保存在本机。外部模式不录音，不提供本地播放器的混响、延时和节拍。",13,MUTED,false));
        setContentView(scroller);
    }
    @Override protected void onResume(){super.onResume();handler.post(refresh);}
    @Override protected void onPause(){handler.removeCallbacks(refresh);super.onPause();}
}
