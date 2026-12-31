package site.howlader.receive;

import android.app.*;
import android.content.*;
import android.media.*;
import android.os.*;
import java.net.*;
import java.util.UUID;
import android.util.Base64;
import java.security.*;
import java.security.spec.*;

/** Only this foreground service owns the audio track and the connection. */
public final class Playback extends Service {
    private static final String CHANNEL="listen";
    static volatile boolean active,muted;
    static volatile int volume=35,level;
    static volatile String status="",digits="",macName="",failure="";
    static volatile boolean connected;
    private KeyPair identity() throws Exception {
        SharedPreferences store=getSharedPreferences("receiver",MODE_PRIVATE);
        String priv=store.getString("identity.private",null),pub=store.getString("identity.public",null);
        if(priv!=null && pub!=null) {
            KeyFactory factory=KeyFactory.getInstance("EC");
            return new KeyPair(factory.generatePublic(new X509EncodedKeySpec(Base64.decode(pub,0))),
                factory.generatePrivate(new PKCS8EncodedKeySpec(Base64.decode(priv,0))));
        }
        KeyPair pair=Wire.generate();
        if(!store.edit().putString("identity.private",Base64.encodeToString(pair.getPrivate().getEncoded(),Base64.NO_WRAP))
                .putString("identity.public",Base64.encodeToString(pair.getPublic().getEncoded(),Base64.NO_WRAP)).commit())
            throw new java.io.IOException("Cannot store identity");
        return pair;
    }
    private volatile Socket socket;
    private volatile AudioTrack track;
    private volatile boolean stopped,focusHeld;
    private AudioManager manager;
    private AudioFocusRequest focus;
    private Thread worker;
    private static volatile Playback instance;

    static void adjust(int value,boolean mute) {
        volume=value; muted=mute;
        Playback player=instance;
        if(player!=null) player.applyLevel();
    }
    private synchronized void applyLevel() {
        if(track!=null) track.setVolume(muted || !focusHeld ? 0 : volume/100f);
    }
    private synchronized void releaseTrack() {
        if(track==null) return;
        if(track.getState()==AudioTrack.STATE_INITIALIZED) {
            track.pause();
            track.flush();
        }
        track.release();
        track=null;
        level=0;
    }
    @Override public void onCreate() {
        super.onCreate();
        instance=this;
        manager=getSystemService(AudioManager.class);
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL,"Listening",NotificationManager.IMPORTANCE_LOW));
    }
    @Override public int onStartCommand(Intent intent,int flags,int startId) {
        if(intent==null || "stop".equals(intent.getAction())) { stopSelf(); return START_NOT_STICKY; }
        if(worker!=null) return START_NOT_STICKY;
        PendingIntent open=PendingIntent.getActivity(this,1,new Intent(this,MainActivity.class),PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop=PendingIntent.getService(this,2,new Intent(this,Playback.class).setAction("stop"),PendingIntent.FLAG_IMMUTABLE);
        startForeground(7,new Notification.Builder(this,CHANNEL).setSmallIcon(R.drawable.notification)
            .setContentTitle("HMH Audio Receive").setContentText("Mac audio · "+intent.getStringExtra("name"))
            .setContentIntent(open).setOngoing(true).addAction(new Notification.Action.Builder(null,"Disconnect",stop).build()).build());
        AudioAttributes media=new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build();
        focus=new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN).setAudioAttributes(media)
            .setOnAudioFocusChangeListener(change->{
                focusHeld=change==AudioManager.AUDIOFOCUS_GAIN;
                applyLevel();
                if(change==AudioManager.AUDIOFOCUS_LOSS) { failure="Playback stopped by another app"; stopSelf(); }
            }).build();
        failure="";macName=intent.getStringExtra("mac"); digits=""; connected=false; active=true; status="Connecting…";
        worker=new Thread(()->listen(intent,media),"HMH stream");
        worker.start();
        return START_NOT_STICKY;
    }
    private void listen(Intent intent,AudioAttributes media) {
        boolean authenticated=false;
        String lastError="Connection lost";
        try {
            for(int attempt=0;!stopped && attempt<4;attempt++) {
                boolean valid=false;
                try(Socket s=new Socket()) {
                    socket=s;
                    if(stopped) return;
                    s.setTcpNoDelay(true);
                    s.setSoTimeout(4200);
                    s.connect(new InetSocketAddress(intent.getStringExtra("host"),47727),3000);
                    SharedPreferences prefs=getSharedPreferences("receiver",MODE_PRIVATE);
                    String id=intent.getStringExtra("id");
                    Wire wire=new Wire(s,identity(),UUID.fromString(intent.getStringExtra("uuid")),intent.getStringExtra("name"),
                        prefs.getString("mac."+id,id),value->{digits=value;status="Waiting for Mac approval";});
                    s.setSoTimeout(48000);
                    byte[] pcm=new byte[1920];
                    PcmPump pump=null;
                    int recoveries=0;
                    long lastSignal=0, lastInfo=0;
                    String route="";
                    while(!stopped) {
                        boolean playing=wire.read(pcm);
                        if(stopped) return;
                        if(!valid) {
                            s.setSoTimeout(4200);
                            prefs.edit().putString("mac."+id,wire.serverID)
                                .putString("recentHost",intent.getStringExtra("host")).apply();
                            digits=""; connected=true;
                        }
                        authenticated=valid=true;
                        attempt=0;
                        if(!playing) {
                            releaseTrack();
                            pump=null;
                            lastSignal=lastInfo=0;
                            if(focusHeld) { focusHeld=false; manager.abandonAudioFocusRequest(focus); }
                            status="Connected · Select this phone in Outputs";
                            continue;
                        }
                        if(pump==null) {
                            synchronized(this) {
                                if(stopped) return;
                                if(!focusHeld) focusHeld=manager.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
                                if(!focusHeld) { lastError="Audio in use · try again"; return; }
                                int min=AudioTrack.getMinBufferSize(48000,AudioFormat.CHANNEL_OUT_STEREO,AudioFormat.ENCODING_PCM_16BIT);
                                if(min<=0) {lastError="Android does not support this audio format";return;}
                                final AudioTrack player=new AudioTrack.Builder().setAudioAttributes(media).setAudioFormat(new AudioFormat.Builder()
                                    .setSampleRate(48000).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                                    .setTransferMode(AudioTrack.MODE_STREAM).setBufferSizeInBytes(Math.max(min,1920*12)).build();
                                track=player;
                                // No fixed queue cap: some devices require all 5760+ frames
                                // before the first sample, and again after an underrun.
                                if(Build.VERSION.SDK_INT>=31) {
                                    player.setStartThresholdInFrames(Math.min(PcmPump.START_FRAMES,player.getBufferSizeInFrames()));
                                } else {
                                    player.setBufferSizeInFrames(Math.max(min/4,PcmPump.START_FRAMES));
                                }
                                applyLevel();
                                pump=new PcmPump(new PcmPump.Output(){
                                    public void play(){player.play();}
                                    public int position(){return player.getPlaybackHeadPosition();}
                                    public int write(byte[] audio,int off,int len){
                                        return player.write(audio,off,len,AudioTrack.WRITE_NON_BLOCKING);
                                    }
                                },SystemClock.elapsedRealtime());
                                lastInfo=0;
                            }
                        }
                        int peak=0;
                        for(int i=0;i<pcm.length;i+=2) peak=Math.max(peak,Math.abs((short)((pcm[i]&255)|(pcm[i+1]<<8))));
                        long now=SystemClock.elapsedRealtime();
                        if(peak>0)lastSignal=now;
                        level=Math.max(peak*100/32768,level*9/10);
                        boolean playingNow;
                        try {
                            playingNow=pump.push(pcm,now);
                        } catch(java.io.IOException e) {
                            if(stopped)return;
                            releaseTrack();
                            pump=null;
                            if(++recoveries>2) { lastError="Playback stalled · Check phone output and reconnect";return; }
                            status="Restarting phone audio…";
                            continue;
                        }
                        if(now-lastInfo>=200) {
                            lastInfo=now;
                            AudioDeviceInfo d=track.getRoutedDevice();
                            route=d==null ? "Android audio":d.getType()==AudioDeviceInfo.TYPE_BUILTIN_SPEAKER ?
                                "Phone speaker":d.getProductName().toString();
                            if(muted || volume==0) status="Phone muted · "+route;
                            else if(manager.getStreamVolume(AudioManager.STREAM_MUSIC)==0)status="Raise Android media volume";
                            else if(!focusHeld)status="Muted by Android";
                            else if(!playingNow)status="Buffering · "+route;
                            else if(lastSignal==0 || now-lastSignal>1500)status="No signal · Check Mac volume and routing";
                            else status="Playing · "+route;
                        }
                    }
                } catch(Exception e) {
                    if(stopped) return;
                    digits="";connected=false;
                    lastError=authenticated?"Connection lost · Tap your Mac again":"Not connected · Check approval on Mac";
                    if(!valid && !authenticated) break;
                    status="Reconnecting…";
                } finally {
                    socket=null;
                    releaseTrack();
                    if(focusHeld) { focusHeld=false; manager.abandonAudioFocusRequest(focus); }
                }
                if(!stopped) Thread.sleep(1000);
            }
        } catch(InterruptedException ignored) {
            Thread.currentThread().interrupt();
        } finally {
            if(!stopped) { failure=lastError; stopSelf(); }
        }
    }
    @Override public void onDestroy() {
        stopped=true;
        active=false; connected=false; digits="";
        instance=null;
        if(focus!=null) manager.abandonAudioFocusRequest(focus);
        focusHeld=false;
        applyLevel();
        if(worker!=null) worker.interrupt();
        Socket s=socket;
        if(s!=null) new Thread(()->{try {s.close();} catch(Exception ignored) {}}).start();
        stopForeground(STOP_FOREGROUND_REMOVE);
        super.onDestroy();
    }
    @Override public IBinder onBind(Intent i) { return null; }
}
