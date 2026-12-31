package site.howlader.receive;

import java.io.IOException;

/** Feeds a streaming track. Only the native track knows when its buffer is full. */
final class PcmPump {
    static final int BLOCK_FRAMES=480, START_FRAMES=6*BLOCK_FRAMES;
    static final int BYTES_PER_FRAME=4;
    interface Output {
        void play();
        int write(byte[] pcm,int start,int size);
        int position();
    }
    private final Output output;
    private int lastPosition;
    private long lastProgress;
    private boolean advancing;
    PcmPump(Output output,long now) {
        this.output=output;
        lastProgress=now;
        lastPosition=output.position();
        // Start first so even a device with a small buffer can consume data.
        // AudioTrack starts presenting once its own threshold is reached.
        output.play();
    }
    boolean push(byte[] pcm,long now) throws IOException,InterruptedException {
        int offset=0,waits=0;
        while(offset<pcm.length) {
            int n=output.write(pcm,offset,pcm.length-offset);
            if(n<0 || n%BYTES_PER_FRAME!=0 || n>pcm.length-offset)
                throw new IOException("AudioTrack write failed: "+n);
            if(n==0) {
                // Bound the wait for space during route changes or a Wi-Fi burst.
                if(++waits>=6) break;
                Thread.sleep(1);
            }
            offset+=n;
        }
        int position=output.position();
        if(position!=lastPosition) {
            lastProgress=now;
            lastPosition=position;
            advancing=true;
        }
        if(now-lastProgress>1800)throw new IOException("Android playback stalled");
        return advancing && now-lastProgress<500;
    }
}
