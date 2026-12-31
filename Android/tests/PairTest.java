package site.howlader.receive;
import java.io.*;
import java.net.*;
import java.util.*;
public final class PairTest {
    static int port;
    static String code;
    static final Map<UUID,java.security.KeyPair> keys=new HashMap<>();
    static final UUID reject=UUID.randomUUID();
    static final UUID first=UUID.randomUUID(),second=UUID.randomUUID();
    static class Client implements AutoCloseable {
        Socket socket;
        Wire wire;
        byte[] samples=new byte[1920];
        Client(UUID id,String pass) throws Exception {
            socket=new Socket("127.0.0.1",port);
            socket.setSoTimeout(3500);
            if(!keys.containsKey(id))keys.put(id,Wire.generate());
            wire=new Wire(socket,keys.get(id),id,id.equals(reject)?"Reject":id.equals(first)?"Left":"Right",pass,
                digits->System.out.println("Verify "+digits));
        }
        int read() throws Exception {
            if(!wire.read(samples)) return -1;
            int peak=0;
            for(int i=0;i<1920;i+=4) {
                if(samples[i]!=samples[i+2] || samples[i+1]!=samples[i+3]) throw new AssertionError("Stereo");
                peak=Math.max(peak,Math.abs((short)((samples[i]&255)|(samples[i+1]<<8))));
            }
            return peak;
        }
        public void close() throws IOException { socket.close(); }
    }
    public static void main(String[] args) throws Exception {
        BufferedReader in=new BufferedReader(new InputStreamReader(System.in));
        port=Integer.parseInt(in.readLine()); code=in.readLine();
        try(Client bad=new Client(reject,code)) {
            try { bad.read(); throw new AssertionError("Rejected device"); } catch(EOFException | SocketException ok) { }
        }
        try(Client a=new Client(first,code)) {
            if(a.read()!=-1) throw new AssertionError("Should be idle");
            try(Client b=new Client(second,code)) {
                int[] peak=new int[2];
                for(int j=0;j<105;j++) {
                    int l=a.read(),r=b.read();
                    peak[0]=Math.max(peak[0],l);
                    peak[1]=Math.max(peak[1],r);
                    if(l>0 && r>0 || (j<40 && r>0) || (j>55 && l>0)) throw new AssertionError("Isolation");
                }
                if(peak[0]<7000 || peak[1]<2200 || peak[1]>4000) throw new AssertionError(Arrays.toString(peak));
                System.out.println("PASS: actual Java decoder + two Swift phone outputs, encrypted stereo, separate timed tones, gain and isolation");
            }
            Thread.sleep(300);
            try(Client b=new Client(second,code)) {
                int peak=0;
                for(int j=0;j<50;j++) peak=Math.max(peak,b.read());
                if(peak<2200) throw new AssertionError("Reconnect");
            }
            Thread.sleep(300);
            try(Client forgotten=new Client(first,code)) {
                try { forgotten.read(); throw new AssertionError("Remembered forgotten phone"); }
                catch(EOFException | SocketException ok) { }
            }
            System.out.println("PASS: Forget requires fresh approval before playback");
            System.out.println("PASS: first-time denial, idle heartbeat, Android disconnect and rejoin by stable ID");
        }
    }
}
