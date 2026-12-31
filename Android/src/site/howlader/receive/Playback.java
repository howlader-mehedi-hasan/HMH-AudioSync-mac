package site.howlader.receive;

import android.app.*;
import android.content.*;
import android.media.*;
import android.os.*;
import java.net.*;
import java.util.UUID;

/** Only this foreground service owns the audio track and the connection. */
public final class Playback extends Service {
    private static final String CHANNEL="listen";
    static volatile boolean active,muted;
    static volatile int volume=35,level;
    static volatile String status="Ready to pair";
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
        track.pause();
        track.flush();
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
                if(change==AudioManager.AUDIOFOCUS_LOSS) { status="Playback stopped by another app"; stopSelf(); }
            }).build();
        active=true; status="Connecting…";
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
                    Wire wire=new Wire(s,intent.getStringExtra("code"),UUID.fromString(intent.getStringExtra("uuid")),intent.getStringExtra("name"));
                    byte[] pcm=new byte[1920];
                    int written=0;
                    while(!stopped) {
                        boolean playing=wire.read(pcm);
                        if(stopped) return;
                        authenticated=valid=true;
                        attempt=0;
                        if(!playing) {
                            releaseTrack();
                            if(focusHeld) { focusHeld=false; manager.abandonAudioFocusRequest(focus); }
                            status="Connected · Select this phone in Outputs";
                            continue;
                        }
                        if(track==null) {
                            synchronized(this) {
                                if(stopped) return;
                                focusHeld=manager.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
                                if(!focusHeld) { lastError="Audio in use · try again"; return; }
                                int min=AudioTrack.getMinBufferSize(48000,AudioFormat.CHANNEL_OUT_STEREO,AudioFormat.ENCODING_PCM_16BIT);
                                track=new AudioTrack.Builder().setAudioAttributes(media).setAudioFormat(new AudioFormat.Builder()
                                    .setSampleRate(48000).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                                    .setTransferMode(AudioTrack.MODE_STREAM).setBufferSizeInBytes(Math.max(min,1920*12)).build();
                                applyLevel();
                                written=0;
                            }
                        }
                        int peak=0;
                        for(int i=0;i<pcm.length;i+=2) peak=Math.max(peak,Math.abs((short)((pcm[i]&255)|(pcm[i+1]<<8))));
                        level=peak*100/32768;
                        status=focusHeld?"Receiving · Stereo 48 kHz":"Muted by Android";
                        // Hold ~60 ms before first play, discard bursts after a network stall.
                        int queued=written-track.getPlaybackHeadPosition();
                        if(queued>4800) continue;
                        if(track.write(pcm,0,pcm.length)!=pcm.length) throw new java.io.IOException("Track write");
                        written+=480;
                        if(written==2880) track.play();
                    }
                } catch(Exception e) {
                    if(stopped) return;
                    lastError=authenticated?"Connection lost · Check Mac and code":"Check Mac address, Wi-Fi and code";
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
            if(!stopped) { status=lastError; stopSelf(); }
        }
    }
    @Override public void onDestroy() {
        stopped=true;
        active=false;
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
