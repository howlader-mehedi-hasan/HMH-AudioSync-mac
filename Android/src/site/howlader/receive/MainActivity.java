package site.howlader.receive;

import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioManager;
import android.net.nsd.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.UUID;

public final class MainActivity extends Activity {
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final int mint=0xff5ceccd,ink=0xff081819,white=0xffeffdf9,subtle=0xffa8c6c1;
    private EditText name,host,code;
    private Button connect,find;
    private TextView status,hint,percent;
    private ProgressBar meter;
    private SharedPreferences settings;
    private NsdManager nsd;
    private NsdManager.DiscoveryListener search;
    private boolean resolving;
    private int dp(int n) { return Math.round(n*getResources().getDisplayMetrics().density); }
    private GradientDrawable fill(int color,int radius) {
        GradientDrawable d=new GradientDrawable(); d.setColor(color); d.setCornerRadius(dp(radius)); return d;
    }
    private <T extends View> T add(LinearLayout parent,T v,int top) {
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top); parent.addView(v,p); return v;
    }
    private LinearLayout card(LinearLayout parent) {
        LinearLayout l=add(parent,new LinearLayout(this),16); l.setOrientation(LinearLayout.VERTICAL);
        l.setPadding(dp(18),dp(16),dp(18),dp(17)); l.setBackground(fill(0xff102d2e,20)); return l;
    }
    private TextView text(LinearLayout l,String s,int size,int color,int top) {
        TextView t=add(l,new TextView(this),top); t.setText(s); t.setTextColor(color); t.setTextSize(size); return t;
    }
    private EditText field(LinearLayout l,String title,String initial,boolean secret) {
        text(l,title,13,subtle,10);
        EditText e=add(l,new EditText(this),0); e.setSingleLine(true); e.setText(initial);
        e.setTextSize(17); e.setTextColor(white); e.setMinHeight(dp(48));
        e.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS|
            (secret?InputType.TYPE_TEXT_VARIATION_PASSWORD|InputType.TYPE_TEXT_FLAG_CAP_CHARACTERS:0));
        e.setSaveEnabled(!secret);
        if(secret) e.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        return e;
    }
    private Button button(LinearLayout parent,String label,boolean primary) {
        Button b=add(parent,new Button(this),10); b.setText(label); b.setAllCaps(false);
        b.setTextSize(16); b.setTextColor(primary?ink:mint); b.setBackground(fill(primary?mint:0xff1a4041,13)); return b;
    }
    private final Runnable refresh=new Runnable(){
        public void run(){
            boolean on=Playback.active;
            connect.setText(on?"Disconnect":"Connect");
            name.setEnabled(!on); host.setEnabled(!on); code.setEnabled(!on); find.setEnabled(!on);
            status.setText(Playback.status); meter.setProgress(Playback.level);
            ui.postDelayed(this,300);
        }
    };
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        setVolumeControlStream(AudioManager.STREAM_MUSIC);
        settings=getSharedPreferences("receiver",MODE_PRIVATE);
        nsd=getSystemService(NsdManager.class);
        ScrollView page=new ScrollView(this);
        page.setOnApplyWindowInsetsListener((view,insets)->{
            view.setPadding(insets.getSystemWindowInsetLeft(),insets.getSystemWindowInsetTop(),insets.getSystemWindowInsetRight(),insets.getSystemWindowInsetBottom());return insets;
        });
        LinearLayout root=new LinearLayout(this); root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(20),dp(22),dp(20),dp(24)); page.addView(root);
        TextView brand=text(root,"HMH    /    WIRELESS AUDIO",12,mint,0); brand.setLetterSpacing(.14f);
        text(root,"Audio Receive",32,white,5).setTypeface(Typeface.DEFAULT_BOLD);
        status=text(root,"Ready to pair",15,subtle,5);
        LinearLayout devices=card(root);
        text(devices,"01    Pair with your Mac",18,white,0).setTypeface(Typeface.DEFAULT_BOLD);
        hint=text(devices,"একই Wi-Fi-তে Mac → Android চালু করুন।",14,subtle,5);
        name=field(devices,"This phone",settings.getString("name",Build.MODEL),false);
        name.setFilters(new InputFilter[]{new InputFilter.LengthFilter(30)});
        host=field(devices,"Mac address (IP)",settings.getString("host",""),false);
        find=button(devices,"Find Mac",false);
        find.setOnClickListener(v->discover());
        code=field(devices,"Pairing code · Spaces optional","",true);
        connect=button(devices,"Connect",true);
        connect.setOnClickListener(v->{
            if(Playback.active) {
                Playback.status="Disconnected"; stopService(new Intent(this,Playback.class)); return;
            }
            String ip=host.getText().toString().trim(), label=name.getText().toString().trim();
            String secret=Wire.normalize(code.getText().toString());
            if(ip.isEmpty()) { host.setError("Find Mac or enter IP"); return; }
            if(!secret.matches("[A-HJ-NP-Z2-9]{28}")) { code.setError("Enter all 28 characters"); return; }
            if(label.isEmpty()) { name.setError("Name this phone"); return; }
            stopSearch();
            String id=settings.getString("uuid",UUID.randomUUID().toString());
            settings.edit().putString("uuid",id).putString("host",ip).putString("name",label).apply();
            startForegroundService(new Intent(this,Playback.class).putExtra("uuid",id).putExtra("host",ip)
                .putExtra("name",label).putExtra("code",secret));
            if(Build.VERSION.SDK_INT>=33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED)
                requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},9);
        });
        LinearLayout output=card(root);
        text(output,"02    This phone",18,white,0).setTypeface(Typeface.DEFAULT_BOLD);
        meter=add(output,new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal),14);
        percent=text(output,"Volume   "+Playback.volume+"%",15,mint,10);
        SeekBar volume=add(output,new SeekBar(this),4); volume.setMax(100); volume.setProgress(Playback.volume);
        volume.setContentDescription("Receiver volume");
        volume.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar b) {}
            public void onStopTrackingTouch(SeekBar b) {}
            public void onProgressChanged(SeekBar b,int v,boolean user) {
                Playback.adjust(v,Playback.muted);percent.setText("Volume   "+v+"%");
            }
        });
        CheckBox mute=add(output,new CheckBox(this),4);mute.setText("Mute this phone");mute.setChecked(Playback.muted);
        mute.setOnCheckedChangeListener((v,on)->Playback.adjust(Playback.volume,on));
        text(root,"Connect করার পর Mac-এর Outputs থেকে এই ফোনে টিক দিন। এরপর Start Sync চাপুন।",14,subtle,15);
        setContentView(page);
    }
    @Override protected void onStart() { super.onStart();ui.post(refresh); }
    @Override protected void onStop() { stopSearch();ui.removeCallbacksAndMessages(null);super.onStop(); }
    private void stopSearch(){
        NsdManager.DiscoveryListener old=search;search=null;
        if(old!=null) try { nsd.stopServiceDiscovery(old); } catch(RuntimeException ignored) {}
    }
    private void discover(){
        stopSearch(); resolving=false; hint.setText("Looking on this Wi-Fi…");
        search=new NsdManager.DiscoveryListener(){
            public void onDiscoveryStarted(String s){}
            public void onDiscoveryStopped(String s){}
            public void onServiceLost(NsdServiceInfo info){}
            public void onStartDiscoveryFailed(String s,int e){ui.post(()->{if(search==this) stopSearch();});}
            public void onStopDiscoveryFailed(String s,int e){}
            public void onServiceFound(NsdServiceInfo info) {
                ui.post(()->{
                    if(search!=this || resolving || !info.getServiceName().startsWith("HMH AudioSync")) return;
                    resolving=true;
                    NsdManager.DiscoveryListener current=this;
                    nsd.resolveService(info,new NsdManager.ResolveListener(){
                        public void onResolveFailed(NsdServiceInfo x,int e){ ui.post(()->resolving=false); }
                        public void onServiceResolved(NsdServiceInfo x){
                            ui.post(()->{
                                if(search!=current || x.getHost()==null || x.getPort()!=47727) return;
                                host.setText(x.getHost().getHostAddress());
                                hint.setText("Mac found · Check the IP and enter its code");stopSearch();
                            });
                        }
                    });
                });
            }
        };
        NsdManager.DiscoveryListener current=search;
        try { nsd.discoverServices("_hmhsync._tcp.",NsdManager.PROTOCOL_DNS_SD,current); }
        catch(RuntimeException e) { stopSearch();hint.setText("Enter the IP shown on your Mac"); }
        ui.postDelayed(()->{
            if(search==current){stopSearch();hint.setText("Enter the IP shown on your Mac");}
        },7000);
    }
}
