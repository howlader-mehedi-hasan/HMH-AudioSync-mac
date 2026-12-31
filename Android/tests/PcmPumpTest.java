package site.howlader.receive;

import java.io.IOException;
public final class PcmPumpTest {
    static final class Fake implements PcmPump.Output {
        int threshold,queued,played,limit=1920;
        boolean started,consuming;
        Fake(int size){threshold=size;}
        public void play(){ started=true; }
        public int position(){return played;}
        public int write(byte[] buf,int start,int bytes){
            int count=Math.min(Math.min(bytes,limit)/4,threshold-queued);
            queued+=count;
            if(queued>=threshold && started) consuming=true;
            return count*4;
        }
        void tick(){
            if(!consuming)return;
            if(queued<480){consuming=false;return;}
            queued-=480;played+=480;
        }
    }
    static void check(boolean ok){if(!ok)throw new AssertionError();}
    public static void main(String[] args)throws Exception{
        byte[] packet=new byte[1920];
        Fake old=new Fake(5760);
        int written=0;
        for(int i=0;i<200;i++){
            if(written-old.position()<=4800){
                written+=old.write(packet,0,1920)/4;
                if(written==2880)old.play();
            }
            old.tick();
        }
        check(old.played==0 && old.queued==5280);
        System.out.println("PASS: reproduced 1.1.0 silent start with 5280 of 5760 frames");
        for(int frames:new int[]{1920,2880,5760,9600}){
            Fake f=new Fake(frames); f.limit=320;
            PcmPump pump=new PcmPump(f,0);
            for(int i=0;i<100;i++){pump.push(packet,i*10); f.tick();}
            check(f.played>0);
            for(int i=0;i<30;i++)f.tick();
            int before=f.played;
            check(!f.consuming);
            for(int i=0;i<100;i++){pump.push(packet,1300+i*10);f.tick();}
            check(f.played>before);
        }
        System.out.println("PASS: four native buffer sizes, short writes, startup, starvation and rebuffer");
        Fake f=new Fake(5760);
        PcmPump pump=new PcmPump(f,0);
        check(!pump.push(packet,100));
        try{pump.push(packet,1900);throw new AssertionError("Stalled head");}catch(IOException ok){}
        System.out.println("PASS: stalled playback detected even when packets arrive");
    }
}
