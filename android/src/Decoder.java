package studio.stereolab;

import android.content.Context;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.net.Uri;
import java.io.Closeable;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Decode documents selected by the user, without opening network URLs or scanning storage. */
final class Decoder implements Closeable {
    private final MediaExtractor extractor=new MediaExtractor();
    private final MediaCodec.BufferInfo info=new MediaCodec.BufferInfo();
    private MediaCodec codec;
    private int held=-1, channels, bytes;
    private ByteBuffer buffer;
    private boolean inputEnd, outputEnd;
    private long skipUntilUs;
    int rate;
    long durationMs;

    Decoder(Context context,Uri uri) throws IOException {
        try {
            extractor.setDataSource(context,uri,null);
            for(int i=0;i<extractor.getTrackCount();i++) {
                MediaFormat f=extractor.getTrackFormat(i);
                String mime=f.getString(MediaFormat.KEY_MIME);
                if(mime==null || !mime.startsWith("audio/")) continue;
                extractor.selectTrack(i);
                if(f.containsKey(MediaFormat.KEY_DURATION)) durationMs=f.getLong(MediaFormat.KEY_DURATION)/1000;
                format(f);
                if(!mime.equals("audio/raw")) {
                    codec=MediaCodec.createDecoderByType(mime);
                    codec.configure(f,null,null,0);
                    codec.start();
                }
                return;
            }
            throw new IOException("未找到音轨");
        } catch(IOException|RuntimeException e) {
            close(); throw e;
        }
    }

    private void format(MediaFormat f) throws IOException {
        int sr=f.getInteger(MediaFormat.KEY_SAMPLE_RATE);
        if(sr<8000 || sr>192000 || (rate!=0 && sr!=rate)) throw new IOException("不支持此采样率");
        rate=sr;
        channels=f.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
        if(channels!=1 && channels!=2) throw new IOException("仅支持单声道或立体声");
        int mode=f.containsKey(MediaFormat.KEY_PCM_ENCODING)? f.getInteger(MediaFormat.KEY_PCM_ENCODING):AudioFormat.ENCODING_PCM_16BIT;
        if(mode==AudioFormat.ENCODING_PCM_16BIT) bytes=2;
        else if(mode==AudioFormat.ENCODING_PCM_FLOAT) bytes=4;
        else throw new IOException("不支持此 PCM 格式");
    }
    private void releaseBuffer() {
        if(held>=0) { buffer=null; codec.releaseOutputBuffer(held,false); held=-1; }
    }
    void seek(long ms) {
        releaseBuffer(); buffer=null;
        if(codec!=null) codec.flush();
        skipUntilUs=ms*1000;
        extractor.seekTo(skipUntilUs,MediaExtractor.SEEK_TO_PREVIOUS_SYNC);
        inputEnd=false; outputEnd=false;
    }
    private float sample() {
        return bytes==2?buffer.getShort()/32768f:buffer.getFloat();
    }
    // One bounded codec poll per iteration so stop and pause remain responsive.
    int read(float[] target) throws IOException {
        if(buffer==null || buffer.remaining()<channels*bytes) {
            releaseBuffer();
            if(outputEnd) return -1;
            long pts;
            if(codec==null) {
                if(buffer==null) buffer=ByteBuffer.allocateDirect(262144).order(ByteOrder.nativeOrder());
                buffer.clear();
                int size=extractor.readSampleData(buffer,0);
                if(size<0) return -1;
                pts=extractor.getSampleTime(); extractor.advance();
                buffer.position(0).limit(size);
            } else {
                if(!inputEnd) {
                    int in=codec.dequeueInputBuffer(0);
                    if(in>=0) {
                        int size=extractor.readSampleData(codec.getInputBuffer(in),0);
                        inputEnd=size<0;
                        codec.queueInputBuffer(in,0,Math.max(0,size),inputEnd?0:extractor.getSampleTime(),
                                inputEnd?MediaCodec.BUFFER_FLAG_END_OF_STREAM:0);
                        if(!inputEnd) extractor.advance();
                    }
                }
                int out=codec.dequeueOutputBuffer(info,5000);
                if(out==MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) format(codec.getOutputFormat());
                if(out<0) return 0;
                held=out;
                outputEnd=(info.flags&MediaCodec.BUFFER_FLAG_END_OF_STREAM)!=0;
                if(info.size==0) return 0;
                pts=info.presentationTimeUs;
                buffer=codec.getOutputBuffer(out).order(ByteOrder.nativeOrder());
                buffer.position(info.offset).limit(info.offset+info.size);
            }
            if(pts<skipUntilUs) {
                int skip=(int)Math.min(buffer.remaining()/(channels*bytes),(skipUntilUs-pts)*rate/1000000);
                buffer.position(buffer.position()+skip*channels*bytes);
            }
        }
        int count=Math.min(target.length/2,buffer.remaining()/(channels*bytes));
        for(int i=0;i<count;i++) {
            float l=sample(); target[2*i]=l; target[2*i+1]=channels==1?l:sample();
        }
        return count;
    }
    @Override public void close() {
        try { if(codec!=null) codec.release(); } finally { extractor.release(); }
    }
}
