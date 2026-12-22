package studio.stereolab;

import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.*;
import android.view.*;
import android.widget.*;

final class Controls {
    static final int PAPER=0xfff3efe4, INK=0xff222729, MUTED=0xff62645e, LINE=0xffd0ccc0,
            RUST=0xffad411c, SIGNAL=0xffff692f, SURFACE=0xffe7e3d8;
    static GradientDrawable panel(int color,float radius){
        GradientDrawable d=new GradientDrawable();
        d.setColor(color); d.setCornerRadius(radius); return d;
    }
    static Drawable press(int color,float radius){
        StateListDrawable states=new StateListDrawable();
        states.addState(new int[]{android.R.attr.state_pressed},panel(color==INK?0xff484e4d:0xffd1cabc,radius));
        states.addState(new int[]{},panel(color,radius));return states;
    }
    static class Meter extends View {
        private final Paint brush=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float dp;
        private float l,r;
        private final String[] marks={"−60","−48","−36","−24","−12","0"};
        Meter(Context c){
            super(c);dp=getResources().getDisplayMetrics().density;
            brush.setTypeface(Typeface.MONOSPACE);brush.setTextSize(dp*10);
            setContentDescription("左右声道峰值电平，单位 dBFS");
        }
        void update(float a,float b) {
            float x=Math.max(a,l*.73f),y=Math.max(b,r*.73f);
            if(x<.0001f) x=0;if(y<.0001f)y=0;
            if(l!=x || r!=y){l=x;r=y;invalidate();}
        }
        @Override protected void onDraw(Canvas c) {
            super.onDraw(c);
            float left=20*dp, span=getWidth()-left-5*dp;
            for(int j=0;j<2;j++){
                float y=(j==0?5:21)*dp;
                brush.setColor(0xffede9dc);c.drawText(j==0?"L":"R",0,y+8*dp,brush);
                double v=20*Math.log10(Math.max(.0001,j==0?l:r));
                for(int i=0;i<60;i++){
                    brush.setColor(i>=v+60?0xff404745:i>=48?SIGNAL:0xffe3e6d7);
                    float x=left+i*span/60;
                    c.drawRect(x,y,x+span/60-dp,y+9*dp,brush);
                }
            }
            brush.setColor(0xffb4b9af);
            for(int i=0;i<=5;i++){
                float x=left+i*span/5;
                c.drawText(marks[i],x-brush.measureText(marks[i])*.5f,46*dp,brush);
            }
        }
    }
    static class Band extends SeekBar {
        private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        private final float dp;
        private float start,down;
        Band(Context c) {
            super(c);dp=getResources().getDisplayMetrics().density;
            setMax(48);setProgress(24);setKeyProgressIncrement(1);
            setThumb(null);setProgressDrawable(null);setBackground(null);setPadding(0,0,0,0);
        }
        @Override public boolean onTouchEvent(android.view.MotionEvent e){
            switch(e.getActionMasked()){
                case MotionEvent.ACTION_DOWN:
                    getParent().requestDisallowInterceptTouchEvent(true);
                    down=e.getY();start=getProgress(); setPressed(true);
                    if(Math.abs(down-thumb())>17*dp){
                        start=Math.round(48*(getHeight()-12*dp-down)/(getHeight()-24*dp));
                        setProgress((int)start);
                    }
                    break;
                case MotionEvent.ACTION_MOVE:
                    setProgress(Math.round(start+(down-e.getY())*48/(getHeight()-24*dp)));break;
                case MotionEvent.ACTION_UP:performClick();
                case MotionEvent.ACTION_CANCEL:
                    setPressed(false); getParent().requestDisallowInterceptTouchEvent(false);break;
            }
            return true;
        }
        @Override public boolean performClick(){super.performClick();return true;}
        private float thumb(){return getHeight()-12*dp-(getHeight()-24*dp)*getProgress()/48f;}
        @Override protected synchronized void onDraw(Canvas c){
            float h=getHeight(),x=getWidth()*.5f,y=thumb();
            for(int i=0;i<=12;i++){
                float iy=12*dp+i*(h-24*dp)/12;
                float size=(i%3==0?10:6)*dp;
                paint.setColor(i==6?0xff77796e:0xffc5c2b7);
                c.drawRect(x-size,iy-dp*.45f,x+size,iy+dp*.45f,paint);
            }
            paint.setColor(0xffb5b5aa);
            c.drawRoundRect(x-1.5f*dp,11*dp,x+1.5f*dp,h-11*dp,dp,dp,paint);
            paint.setColor(SIGNAL);
            c.drawRect(x-1.5f*dp,Math.min(h/2,y),x+1.5f*dp,Math.max(h/2,y),paint);
            paint.setColor(isPressed()?RUST:INK);
            float w=Math.min(x-2*dp,13*dp);
            c.drawRoundRect(x-w,y-8*dp,x+w,y+8*dp,3*dp,3*dp,paint);
            paint.setColor(getProgress()==24?PAPER:SIGNAL);
            c.drawRect(x-w+4*dp,y-dp,x+w-4*dp,y+dp,paint);
        }
    }
}
