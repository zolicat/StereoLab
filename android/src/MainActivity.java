package studio.stereolab;

import android.app.*;
import android.content.*;
import android.content.res.ColorStateList;
import android.database.Cursor;
import android.graphics.*;
import android.net.Uri;
import android.os.*;
import android.provider.OpenableColumns;
import android.text.TextUtils;
import android.view.*;
import android.widget.*;
import java.util.Locale;
import static studio.stereolab.Controls.*;
import static studio.stereolab.PlaybackService.*;

public final class MainActivity extends Activity {
    private static final int MATCH=-1, WRAP=-2;
    private static final String[] FREQ={"50","100","250","500","1k","2.5k","6k","12k"};
    private final Handler handler=new Handler(Looper.getMainLooper());
    private final ServiceConnection link=new ServiceConnection(){
        @Override public void onServiceConnected(ComponentName n,IBinder b){
            service=((PlaybackService.Connection)b).service();
            if(service.active()) m=new Processor.Mix(service.mix);
            service.mix=new Processor.Mix(m);
            if(pending!=null){pending.run();pending=null;return;}
            render();
        }
        @Override public void onServiceDisconnected(ComponentName n){service=null;}
    };
    private SharedPreferences prefs;
    private Processor.Mix m;
    private PlaybackService service;
    private LinearLayout root;
    private ScrollView scroll;
    private TextView external,output,rate,time,play,stop,timer,presetName,status;
    private Meter meter;
    private SeekBar timeline;
    private boolean seeking,dirty;
    private int tab,channel;
    private String preset;
    private final Runnable save=()->saveMix("last");
    private final Runnable refresh=new Runnable(){
        @Override public void run(){
            if(service!=null && meter!=null) update();
            handler.postDelayed(this,service!=null && service.active() && !service.paused()?90:360);
        }
    };
    @Override protected void onCreate(Bundle state){
        super.onCreate(state);
        prefs=getSharedPreferences("mix",MODE_PRIVATE);
        loadMix("last");
        if(state!=null){tab=state.getInt("tab");channel=state.getInt("channel");}
        getWindow().setStatusBarColor(PAPER);getWindow().setNavigationBarColor(PAPER);
        getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        if(Build.VERSION.SDK_INT>=30) getWindow().setDecorFitsSystemWindows(false);
        root=column();root.setBackgroundColor(PAPER);
        if(Build.VERSION.SDK_INT>=30){
            root.setOnApplyWindowInsetsListener((v,insets)->{
                Insets i=insets.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.displayCutout());
                v.setPadding(i.left,i.top,i.right,i.bottom);return insets;
            });
        }
        setContentView(root); bindService(new Intent(this,PlaybackService.class),link,BIND_AUTO_CREATE);
    }
    @Override protected void onResume(){super.onResume(); handler.post(refresh);}
    @Override protected void onPause(){handler.removeCallbacks(refresh); if(dirty) save.run();super.onPause();}
    @Override protected void onSaveInstanceState(Bundle b){b.putInt("tab",tab);b.putInt("channel",channel);super.onSaveInstanceState(b);}
    @Override protected void onDestroy(){handler.removeCallbacksAndMessages(null); unbindService(link);super.onDestroy();}
    private int dp(float v){return Math.round(v*getResources().getDisplayMetrics().density);}
    private LinearLayout row(){
        LinearLayout v=new LinearLayout(this);v.setGravity(Gravity.CENTER_VERTICAL);return v;
    }
    private LinearLayout column(){LinearLayout v=row();v.setOrientation(LinearLayout.VERTICAL);return v;}
    private void pad(View v,int h,int y){v.setPadding(dp(h),dp(y),dp(h),dp(y));}
    private void gap(LinearLayout v,int height){v.addView(new Space(this),MATCH,dp(height));}
    private void gutter(LinearLayout v,int w){v.addView(new Space(this),dp(w),1);}
    private void line(LinearLayout v){View l=new View(this);l.setBackgroundColor(LINE);v.addView(l,MATCH,Math.max(1,dp(.65f)));}
    private void flex(LinearLayout v,View w,int h){v.addView(w,new LinearLayout.LayoutParams(0,h<0?h:dp(h),1));}
    private TextView text(String s,int size,int color,boolean mono,boolean bold){
        TextView v=new TextView(this);
        v.setText(s);v.setTextSize(size);v.setTextColor(color);v.setGravity(Gravity.CENTER_VERTICAL);
        v.setTypeface(mono?Typeface.MONOSPACE:Typeface.DEFAULT,bold?Typeface.BOLD:Typeface.NORMAL);
        v.setIncludeFontPadding(false);return v;
    }
    private TextView key(String s,int bg,int fg,Runnable action){
        TextView v=text(s,14,fg,false,true);
        pad(v,9,0);v.setGravity(Gravity.CENTER);v.setBackground(press(bg,dp(8)));
        v.setFocusable(true);v.setOnClickListener(w->action.run());return v;
    }
    private TextView option(String s,boolean on,Runnable fn){return key(s,on?INK:SURFACE,on?PAPER:INK,fn);}
    private void note(LinearLayout v,String s){
        TextView t=text(s,13,MUTED,false,false);t.setLineSpacing(dp(3),1);gap(v,10);v.addView(t);
    }
    private interface Choice {void set(int i);}
    private LinearLayout segment(String[] labels,int selected,Choice act){
        LinearLayout r=row();r.setBackground(panel(SURFACE,dp(9)));pad(r,3,3);
        for(int i=0;i<labels.length;i++){
            final int id=i;
            TextView t=option(labels[i],selected==i,()->act.set(id));pad(t,2,0);
            t.setSelected(selected==i);flex(r,t,38);
        }
        return r;
    }
    private void choose(String title,String[] list,Choice select){
        new AlertDialog.Builder(this).setTitle(title).setItems(list,(d,i)->select.set(i))
            .setNegativeButton("取消",null).show();
    }
    private static String clock(long ms){
        return String.format(Locale.ROOT,"%02d:%02d",ms/60000,ms/1000%60);
    }
    private void update(){
        boolean active=service.active(), playing=active&&!service.paused();
        external.setText(ExternalService.active?"● 外部音效":"外部音效  ↗");
        external.setTextColor(ExternalService.active?RUST:INK);
        output.setText("●  "+service.output());output.setTextColor(playing?SIGNAL:PAPER);
        rate.setText(service.rate()>0?String.format(Locale.ROOT,"%.1f kHz  /  2 CH",service.rate()/1000f):"STEREO   /   2 CH");
        meter.update(service.peak(true),service.peak(false));
        long dur=service.duration();
        if(!seeking){
            time.setText(clock(service.position())+(dur>0?"  /  "+clock(dur):""));
            timeline.setProgress(dur==0?0:(int)(service.position()*1000/dur));
        }
        timeline.setVisibility(dur>0?View.VISIBLE:View.GONE);
        play.setText(playing?"Ⅱ   暂停":active?"▶   继续":"▶   播放");
        stop.setEnabled(active);stop.setAlpha(active?1f:.5f);
        timer.setText(service.minutes==0?"定时":clock(service.remaining()));
        String msg=service.message;
        status.setVisibility(msg.isEmpty()?View.GONE:View.VISIBLE);status.setText(msg);
    }
    private void render(){
        if(service==null)return;
        int previous=scroll==null?0:scroll.getScrollY();
        root.removeAllViews();seeking=false;presetName=null;
        int sw=getResources().getConfiguration().screenWidthDp;
        int margin=Math.max(sw<370?13:18,(sw-620)/2);
        LinearLayout top=row();pad(top,margin,10);
        ImageView icon=new ImageView(this);icon.setImageResource(R.drawable.icon);
        top.addView(icon,dp(40),dp(40));gutter(top,6);
        top.addView(text("声场",24,INK,false,true));gutter(top,9);
        external=option("外部音效  ↗",false,()->{
            if(service.active()) service.stop("");
            startActivity(new Intent(this,ExternalActivity.class));
        });
        flex(top,external,38);
        gutter(top,8);
        if(service.source!=PURE) top.addView(option(m.bypass?"原音对比":"音效开启",!m.bypass,()->{
            m.bypass=!m.bypass;changed(false);render();
        }),WRAP,dp(37));
        root.addView(top,MATCH,WRAP);
        scroll=new ScrollView(this); scroll.setVerticalScrollBarEnabled(false);
        LinearLayout content=column();content.setGravity(Gravity.TOP);pad(content,margin,0);
        scroll.addView(content,MATCH,WRAP);root.addView(scroll,new LinearLayout.LayoutParams(MATCH,0,1));
        LinearLayout deck=column();deck.setBackground(panel(INK,dp(15)));pad(deck,17,14);
        LinearLayout r=row();output=text("",13,PAPER,false,true);rate=text("",11,0xffbdc1b6,true,false);
        flex(r,output,WRAP);r.addView(rate);deck.addView(r);gap(deck,13);
        meter=new Meter(this);deck.addView(meter,MATCH,dp(50));gap(deck,12);
        r=row();TextView title=text(service.title,16,PAPER,false,true);
        title.setSingleLine();title.setEllipsize(TextUtils.TruncateAt.END);
        flex(r,title,WRAP);gutter(r,8);time=text("",14,PAPER,true,false);r.addView(time);deck.addView(r);
        timeline=bar(1000,0);
        timeline.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar s){seeking=true;}
            public void onStopTrackingTouch(SeekBar s){seeking=false;service.seek(s.getProgress()*service.duration()/1000);}
            public void onProgressChanged(SeekBar s,int v,boolean user){
                if(user){time.setText(clock(v*service.duration()/1000)); if(!seeking) service.seek(v*service.duration()/1000);}
            }
        });
        timeline.setContentDescription("播放进度");deck.addView(timeline,MATCH,dp(33));
        content.addView(deck);gap(content,12);
        content.addView(segment(new String[]{"均衡器","声道","空间","节拍"},tab,i->{tab=i;scroll.scrollTo(0,0);render();}));
        gap(content,14);
        if(m.bypass) {note(content,"正在对比原音，音效调整将在重新开启时生效。");gap(content,10);}
        if(tab==0) equalizer(content);
        if(tab==1) channels(content);
        if(tab==2) rooms(content);
        if(tab==3) beats(content);
        gap(content,18);
        scroll.post(()->scroll.scrollTo(0,previous));
        line(root);
        LinearLayout footer=column();pad(footer,margin,9);
        status=text("",13,RUST,false,true);status.setPadding(0,0,0,dp(6));footer.addView(status);
        LinearLayout controls=row();
        String src=service.source==FILE?"本地音乐":service.source==PURE?"纯节拍":"试听曲";
        flex(controls,option(src+"  ▾",false,this::sources),49);gutter(controls,7);
        play=key("",SIGNAL,INK,()->{
            if(ExternalService.active) {
                new AlertDialog.Builder(this).setTitle("切回本地播放？").setMessage("先关闭外部音效，避免重复处理。")
                    .setPositiveButton("关闭并播放",(d,i)->{
                        ExternalService.disconnect(this);service.toggle();update();
                    }).setNegativeButton("取消",null).show();
            } else {service.toggle();update();}
        });
        flex(controls,play,49);gutter(controls,7);
        stop=option("停止",false,()->{service.stop("");update();});controls.addView(stop,dp(55),dp(49));
        gutter(controls,7);timer=option("定时",false,this::timers);pad(timer,1,0);controls.addView(timer,dp(64),dp(49));
        footer.addView(controls);root.addView(footer);update();
    }

    private void sources(){
        String[] list=service.file==null?new String[]{"内置试听","选择本地音乐…","纯节拍"}:
                new String[]{"内置试听","选择本地音乐…","纯节拍","上次选择的音乐"};
        choose("播放来源",list,i->{
            if(i==FILE){
                Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("audio/*").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                try{startActivityForResult(intent,7);}catch(ActivityNotFoundException e){toast("未找到系统文件选择器");}
            } else select(i==3?FILE:i,null,null);
        });
    }
    private void select(int mode,Uri uri,String name){
        service.select(mode,uri,name);
        if(mode==PURE){tab=3; m.bypass=false; changed(false);}
        render();
    }
    @Override protected void onActivityResult(int code,int result,Intent data) {
        super.onActivityResult(code,result,data);
        if(code!=7 || result!=RESULT_OK || data==null || data.getData()==null)return;
        Uri uri=data.getData();
        if(!"content".equals(uri.getScheme())){toast("请选择本地音乐文件");return;}
        String title="本地音乐";
        try(Cursor c=getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
            if(c!=null && c.moveToFirst() && c.getString(0)!=null)title=c.getString(0);
        }catch(RuntimeException ignored){/* Some providers omit the display name. */}
        final String name=title;
        if(service!=null)select(FILE,uri,name);
        else pending=()->select(FILE,uri,name);
    }
    private Runnable pending;
    private void timers(){
        choose("定时停止 · 最后 3 秒淡出",new String[]{"关闭定时","1 分钟","5 分钟","10 分钟","15 分钟","30 分钟","60 分钟"},
                i->{service.setTimer(new int[]{0,1,5,10,15,30,60}[i]);update();});
    }
    private void toast(String s){Toast.makeText(this,s,Toast.LENGTH_SHORT).show();}

    private SeekBar bar(int max,int value){
        SeekBar b=new SeekBar(this);b.setMax(max);b.setProgress(value);
        b.setThumbTintList(ColorStateList.valueOf(SIGNAL));
        b.setProgressTintList(ColorStateList.valueOf(RUST));
        b.setProgressBackgroundTintList(ColorStateList.valueOf(LINE));
        return b;
    }
    private interface SetValue {void set(float v);}
    private String val(float x,float step,String unit){
        return String.format(Locale.ROOT,step<1?"%.1f %s":"%.0f %s",x,unit);
    }
    private void adjust(LinearLayout v,String title,float x,float lo,int hi,float step,String unit,SetValue set){
        LinearLayout r=row();flex(r,text(title,14,INK,false,true),WRAP);
        TextView label=text(val(x,step,unit),14,RUST,true,true);r.addView(label);v.addView(r);
        SeekBar s=bar(Math.round((hi-lo)/step),Math.round((x-lo)/step));s.setContentDescription(title);
        s.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar b){}
            public void onStopTrackingTouch(SeekBar b){}
            public void onProgressChanged(SeekBar b,int pos,boolean user){
                if(user){
                    float value=lo+pos*step;set.set(value);
                    label.setText(val(value,step,unit));changed(!title.equals("输出增益"));
                }
            }
        });
        v.addView(s,MATCH,dp(39));gap(v,6);
    }
    private void heading(LinearLayout v,String title,String reset,Runnable fn){
        LinearLayout r=row();flex(r,text(title,19,INK,false,true),WRAP);
        r.addView(option(reset,false,fn),WRAP,dp(38));v.addView(r);gap(v,14);
    }
    private void equalizer(LinearLayout v) {
        LinearLayout r=row();flex(r,text("八段均衡",19,INK,false,true),WRAP);
        presetName=option(preset+"  ▾",false,this::presets);
        r.addView(presetName,WRAP,dp(39));gutter(r,7);
        r.addView(option("保存",false,()->{
            if(!prefs.contains("mine.name")) saveOwn();
            else new AlertDialog.Builder(this).setTitle("覆盖我的预设？").setMessage("将保存当前均衡、声道、空间与节拍设置。")
                .setNegativeButton("取消",null).setPositiveButton("覆盖",(d,i)->saveOwn()).show();
        }),WRAP,dp(39));v.addView(r);
        gap(v,12);v.addView(segment(new String[]{"双声道","左声道","右声道"},channel,i->{channel=i;render();}));
        gap(v,12);
        LinearLayout rack=row();rack.setGravity(Gravity.TOP);
        int height=getResources().getConfiguration().screenHeightDp>790?191:154;
        LinearLayout labels=column();labels.setGravity(Gravity.CENTER_HORIZONTAL);
        labels.addView(text("dB",10,MUTED,true,false),WRAP,dp(23));
        for(String label:new String[]{"+12","0","−12"}){
            TextView t=text(label,10,MUTED,true,false);t.setGravity(Gravity.CENTER);
            labels.addView(t,MATCH,dp(24));
            if(!label.equals("−12"))gap(labels,(height-72)/2);
        }
        labels.addView(text("Hz",10,MUTED,true,false),WRAP,dp(23));rack.addView(labels,dp(27),WRAP);
        for(int i=0;i<8;i++){
            final int band=i;
            LinearLayout strip=column();strip.setGravity(Gravity.CENTER_HORIZONTAL);
            float gain=channel==1?m.left[i]:channel==2?m.right[i]:(m.left[i]+m.right[i])/2;
            boolean split=channel==0 && m.left[i]!=m.right[i];
            TextView label=text(split?"≠":gainText(gain),11,gain==0?MUTED:RUST,true,true);
            label.setGravity(Gravity.CENTER);strip.addView(label,MATCH,dp(23));
            Band b=new Band(this);b.setProgress(Math.round(gain*2)+24);b.setContentDescription(Processor.HZ[i]+" 赫兹");
            b.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
                public void onStartTrackingTouch(SeekBar s){}
                public void onStopTrackingTouch(SeekBar s){}
                public void onProgressChanged(SeekBar s,int value,boolean user){
                    float db=(value-24)/2f;
                    if(channel!=2) m.left[band]=db;
                    if(channel!=1) m.right[band]=db;
                    label.setText(gainText(db));label.setTextColor(db==0?MUTED:RUST);changed(true);
                }
            });
            strip.addView(b,MATCH,dp(height));
            TextView hz=text(FREQ[i],11,INK,true,true);hz.setGravity(Gravity.CENTER);
            strip.addView(hz,MATCH,dp(23));flex(rack,strip,WRAP);
        }
        v.addView(rack);gap(v,9);line(v);gap(v,14);
        adjust(v,"输出增益",m.level,-30,0,1,"dB",x->m.level=x);
        if(channel==0 && !java.util.Arrays.equals(m.left,m.right))note(v,"≠ 表示两侧增益不同，拖动该频段可同步两侧。");
        note(v,"当前为本地面板。要调整其他播放器，请点顶部「外部音效」。");
    }
    private String gainText(float g){
        if(g==0) return "0";
        return String.format(Locale.ROOT,g==(int)g?"%+.0f":"%.1f",g);
    }
    private void presets(){
        String[] list=Processor.PRESETS;
        if(prefs.contains("mine.name")){list=java.util.Arrays.copyOf(list,9);list[8]="我的预设";}
        choose("声音预设",list,i->{
            float gain=m.level;
            if(i==8) loadMix("mine");
            else {m=Processor.Mix.preset(i);preset=Processor.PRESETS[i];}
            m.level=gain; changed(false);render();
        });
    }
    private void saveOwn(){
        preset="我的预设";saveMix("mine");changed(false);render();toast("已保存到我的预设");
    }
    private void channels(LinearLayout v){
        heading(v,"声道控制","复位",()->{m.width=100;m.pan=m.cross=m.delayL=m.delayR=0;m.swap=false;changed(true);render();});
        v.addView(segment(new String[]{"正常左右","左右互换"},m.swap?1:0,i->{m.swap=i==1;changed(true);render();}));
        gap(v,16);
        adjust(v,"左右平衡",m.pan,-100,100,1,"%",x->m.pan=x);
        adjust(v,"立体声宽度",m.width,0,180,1,"%",x->m.width=x);
        adjust(v,"低频串音",m.cross,0,45,1,"%",x->m.cross=x);
        adjust(v,"左侧延时",m.delayL,0,30,.1f,"ms",x->m.delayL=x);
        adjust(v,"右侧延时",m.delayR,0,30,.1f,"ms",x->m.delayR=x);
        note(v,"平衡负值偏左、正值偏右。宽度 0% 合为单声道，100% 保留原立体声。");
    }
    private void rooms(LinearLayout v){
        heading(v,"空间音效","关闭",()->{m.room=0;changed(true);render();});
        for(int j=0;j<3;j++){
            LinearLayout r=row();
            for(int k=0;k<2;k++){
                int i=j*2+k;if(k>0)gutter(r,8);
                flex(r,option(Processor.ROOMS[i],m.room==i,()->{m.room=i;changed(true);render();}),54);
            }
            v.addView(r);gap(v,8);
        }
        gap(v,15);
        if(m.room!=0) adjust(v,"混响比例",m.wet,0,80,1,"%",x->m.wet=x);
        note(v,"选择不同空间，比较早期反射和混响尾音。小比例混响更容易保留人声细节。");
    }
    private void beats(LinearLayout v){
        boolean solo=service.source==PURE;
        heading(v,"双耳节拍",solo?"回到试听":"单独试听",()->select(solo?DEMO:PURE,null,null));
        if(!solo)v.addView(segment(new String[]{"关闭","叠加到音乐"},m.beats?1:0,i->{m.beats=i==1;changed(true);render();}));
        else note(v,"正在使用纯节拍音源。均衡和空间只对音乐生效。");
        gap(v,14);
        LinearLayout r=row();
        int[] values={6,10,14,20};
        for(int i=0;i<4;i++){
            final int hz=values[i];if(i>0) gutter(r,5);
            flex(r,option(hz+" Hz",m.beat==hz,()->{m.beat=hz;if(!solo)m.beats=true;changed(true);render();}),41);
        }
        v.addView(r);gap(v,16);
        adjust(v,"左右频差",m.beat,.5f,40,.5f,"Hz",x->m.beat=x);
        adjust(v,"左耳基频",m.base,80,500,1,"Hz",x->m.base=x);
        adjust(v,"节拍音量",m.tone,-60,-22,1,"dB",x->m.tone=x);
        adjust(v,"背景风声",m.noise,-80,-18,1,"dB",x->m.noise=x);
        note(v,"请戴立体声耳机，从低音量开始。右耳频率等于左耳基频加频差。10 Hz 为 Alpha 频差示例。");
    }
    private void changed(boolean custom){
        if(custom){preset="自定义";if(presetName!=null) presetName.setText(preset+"  ▾");}
        service.mix=new Processor.Mix(m);
        dirty=true;handler.removeCallbacks(save);handler.postDelayed(save,350);
    }
    private void saveMix(String key){
        SharedPreferences.Editor e=prefs.edit();
        e.putString(key+".name",preset);
        for(int i=0;i<8;i++){e.putFloat(key+"L"+i,m.left[i]);e.putFloat(key+"R"+i,m.right[i]);}
        float[] values={m.level,m.pan,m.width,m.cross,m.delayL,m.delayR,m.wet,m.beat,m.base,m.tone,m.noise};
        for(int i=0;i<values.length;i++)e.putFloat(key+"v"+i,values[i]);
        e.putInt(key+"room",m.room).putBoolean(key+"swap",m.swap).putBoolean(key+"beats",m.beats).apply();
        if(key.equals("last")) dirty=false;
    }
    private void loadMix(String key){
        m=new Processor.Mix();preset=prefs.getString(key+".name","原声");
        for(int i=0;i<8;i++){m.left[i]=prefs.getFloat(key+"L"+i,0);m.right[i]=prefs.getFloat(key+"R"+i,0);}
        m.level=prefs.getFloat(key+"v0",-8);m.pan=prefs.getFloat(key+"v1",0);
        m.width=prefs.getFloat(key+"v2",100);m.cross=prefs.getFloat(key+"v3",0);
        m.delayL=prefs.getFloat(key+"v4",0);m.delayR=prefs.getFloat(key+"v5",0);
        m.wet=prefs.getFloat(key+"v6",20);m.beat=prefs.getFloat(key+"v7",10);
        m.base=prefs.getFloat(key+"v8",200);m.tone=prefs.getFloat(key+"v9",-34);
        m.noise=prefs.getFloat(key+"v10",-80);
        m.room=prefs.getInt(key+"room",0);m.swap=prefs.getBoolean(key+"swap",false);
        m.beats=prefs.getBoolean(key+"beats",false);
    }
}
