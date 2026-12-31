package site.howlader.receive;

import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.media.AudioManager;
import android.os.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;

public final class MainActivity extends Activity {
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final int mint=0xff55edd1,ink=0xff07131c,white=0xffeffaff,soft=0xffa4becc,panel=0xff102530;
    private SharedPreferences settings;
    private Nearby nearby;
    private LinearLayout root,home,list,player,volumeBox;
    private TextView state,macTitle,status,digits,percent,tip,result;
    private Button mute,disconnect;
    private Signal signal;
    private ScrollView page;
    private boolean playing,waiting;
    private int lastMute=-1;
    private final Runnable help=()->{
        if(!playing && list.getChildCount()==0) tip.setText("Mac → Android চালু রাখুন। একই Wi-Fi ও Local Network অনুমতি দেখুন। Guest Wi-Fi-তে সংযোগ আটকে যেতে পারে।");
    };
    private int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    private GradientDrawable fill(int color,int radius){
        GradientDrawable d=new GradientDrawable();d.setColor(color);d.setCornerRadius(dp(radius));return d;
    }
    private <T extends View> T add(LinearLayout parent,T view,int top){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);
        p.topMargin=dp(top);parent.addView(view,p);return view;
    }
    private LinearLayout box(LinearLayout parent,int top,boolean card){
        LinearLayout l=add(parent,new LinearLayout(this),top); l.setOrientation(LinearLayout.VERTICAL);
        if(card){l.setPadding(dp(18),dp(16),dp(18),dp(16));l.setBackground(fill(panel,22));}
        return l;
    }
    private TextView text(LinearLayout parent,String value,int size,int color,int top){
        TextView t=add(parent,new TextView(this),top);t.setText(value);t.setTextColor(color);t.setTextSize(size);return t;
    }
    private void bold(TextView t){t.setTypeface(Typeface.DEFAULT_BOLD);}
    private void center(TextView t){t.setGravity(Gravity.CENTER);}
    private Button button(LinearLayout parent,String value,boolean primary){
        Button b=add(parent,new Button(this),12);b.setText(value);b.setAllCaps(false);b.setTextSize(16);
        b.setTextColor(primary?ink:mint);b.setBackground(fill(primary?mint:0xff173642,15));b.setMinHeight(dp(52));return b;
    }
    private void rename(){
        EditText edit=new EditText(this);edit.setSingleLine(true);edit.setText(settings.getString("name",Build.MODEL));
        edit.setFilters(new InputFilter[]{new InputFilter.LengthFilter(30)});
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle("Phone name").setView(edit)
            .setPositiveButton("Save",(d,w)->{
                String s=edit.getText().toString().trim();if(s.isEmpty())s=Build.MODEL;
                settings.edit().putString("name",s).apply();state.setText(s+"   ›");
            }).setNegativeButton("Cancel",null).create();
        dialog.show();
    }
    private void results(List<Nearby.Mac> found){
        if(playing || isFinishing())return;
        list.removeAllViews();
        if(found.isEmpty()){
            result.setText("Searching for Macs…");
            tip.setText("Mac-এর HMH AudioSync-এ Android চালু রাখুন।");
            ui.removeCallbacks(help);ui.postDelayed(help,6500);
            return;
        }
        ui.removeCallbacks(help);
        result.setText("Nearby Macs  ·  "+found.size());
        tip.setText("নাম চাপলেই সংযোগ শুরু হবে। প্রথমবার Mac-এ Allow দিন।");
        found.sort(Comparator.comparing((Nearby.Mac m)->m.old).thenComparing(m->!settings.contains("mac."+m.id)).thenComparing(m->m.name));
        for(Nearby.Mac mac:found){
            LinearLayout row=box(list,12,true);row.setOrientation(LinearLayout.HORIZONTAL);row.setGravity(Gravity.CENTER_VERTICAL);
            ImageView monitor=new ImageView(this);monitor.setImageResource(R.drawable.desktop);
            row.addView(monitor,new LinearLayout.LayoutParams(dp(46),dp(46)));
            LinearLayout lines=new LinearLayout(this);lines.setOrientation(LinearLayout.VERTICAL);lines.setPadding(dp(14),0,dp(8),0);
            row.addView(lines,new LinearLayout.LayoutParams(0,-2,1));
            TextView title=text(lines,mac.name,18,white,0);bold(title);title.setMaxLines(2);title.setEllipsize(TextUtils.TruncateAt.END);
            text(lines,mac.old?"Update Mac to 2.9":settings.contains("mac."+mac.id)?"Paired · Tap to connect":"Tap to pair",13,mac.old?soft:mint,4);
            TextView arrow=new TextView(this);arrow.setText(mac.old?"":"›");arrow.setTextSize(30);arrow.setTextColor(mint);row.addView(arrow);
            if(!mac.old){
                row.setOnClickListener(v->connect(mac));
                row.setFocusable(true);
                row.setContentDescription("Connect to "+mac.name);
                android.util.TypedValue ripple=new android.util.TypedValue();
                getTheme().resolveAttribute(android.R.attr.selectableItemBackground,ripple,true);
                row.setForeground(getDrawable(ripple.resourceId));
            }
        }
    }
    private void connect(Nearby.Mac mac){
        if(Playback.active || waiting)return;
        String id=settings.getString("uuid",UUID.randomUUID().toString());
        settings.edit().putString("uuid",id).remove("host").apply();
        waiting=true;
        try {
            startForegroundService(new Intent(this,Playback.class).putExtra("uuid",id)
                .putExtra("name",settings.getString("name",Build.MODEL)).putExtra("host",mac.host)
                .putExtra("mac",mac.name).putExtra("id",mac.id));
            if(Build.VERSION.SDK_INT>=33 && checkSelfPermission("android.permission.POST_NOTIFICATIONS")!=PackageManager.PERMISSION_GRANTED
                && !settings.getBoolean("asked",false)){
                settings.edit().putBoolean("asked",true).apply();
                requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"},9);
            }
        }catch(RuntimeException e){tip.setText("Could not start playback. Tap again.");}
        ui.postDelayed(()->waiting=false,1000);
    }
    private void update(){
        boolean on=Playback.active;
        if(on!=playing){
            playing=on;page.scrollTo(0,0);
            home.setVisibility(on?View.GONE:View.VISIBLE);
            player.setVisibility(on?View.VISIBLE:View.GONE);
            state.setEnabled(!on);
            if(on)nearby.stop();else nearby.start();
        }
        if(on) {
            status.setText(Playback.status);
            macTitle.setText(Playback.macName);
            boolean verify=!Playback.digits.isEmpty();
            digits.setText(verify?Playback.digits+"\nMatch on Mac · Allow":"");
            digits.setVisibility(verify?View.VISIBLE:View.GONE);
            volumeBox.setVisibility(Playback.connected?View.VISIBLE:View.GONE);
            disconnect.setText(Playback.connected?"Disconnect":"Cancel");
            if(lastMute!=(Playback.muted?1:0)){
            lastMute=Playback.muted?1:0;
            mute.setText(Playback.muted?"Unmute this phone":"Mute this phone");
            mute.setTextColor(Playback.muted?ink:mint);
            mute.setBackground(fill(Playback.muted?mint:0xff173642,15));
            }
            signal.level=Playback.muted?0:Playback.level;
            signal.invalidate();
        } else {
            TextView error=(TextView)home.getChildAt(0);
            error.setText(Playback.failure);
            error.setVisibility(Playback.failure.isEmpty()?View.GONE:View.VISIBLE);
        }
    }
    private final Runnable refresh=new Runnable(){public void run(){update();ui.postDelayed(this,250);}};
    @Override protected void onCreate(Bundle saved){
        super.onCreate(saved);
        setVolumeControlStream(AudioManager.STREAM_MUSIC);
        settings=getSharedPreferences("receiver",MODE_PRIVATE);
        nearby=new Nearby(this,this::results);
        page=new ScrollView(this);
        page.setOnApplyWindowInsetsListener((v,i)->{
            v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());return i;});
        root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(22),dp(18),dp(22),dp(26));page.addView(root);
        LinearLayout bar=box(root,0,false);bar.setOrientation(LinearLayout.HORIZONTAL);bar.setGravity(Gravity.CENTER_VERTICAL);
        ImageView logo=new ImageView(this);logo.setImageResource(R.mipmap.launcher);bar.addView(logo,new LinearLayout.LayoutParams(dp(44),dp(44)));
        TextView brand=new TextView(this);brand.setText("  HMH");brand.setTextSize(18);brand.setLetterSpacing(.10f);bold(brand);brand.setTextColor(white);
        bar.addView(brand,new LinearLayout.LayoutParams(0,-2,1));
        state=new TextView(this);state.setText(settings.getString("name",Build.MODEL)+"   ›");state.setSingleLine(true);state.setMaxWidth(dp(165));
        state.setEllipsize(TextUtils.TruncateAt.END);state.setTextSize(14);state.setTextColor(mint);state.setGravity(Gravity.CENTER);state.setMinHeight(dp(48));
        state.setOnClickListener(v->rename());bar.addView(state);
        home=box(root,16,false);
        text(home,"",14,0xffffcb8c,0);
        Signal hero=add(home,new Signal(),6);hero.getLayoutParams().height=dp(166);
        TextView heading=text(home,"Audio Receive",32,white,4);bold(heading);center(heading);
        center(text(home,"Turn this phone into a wireless speaker",15,soft,6));
        result=text(home,"Searching for Macs…",18,white,34);bold(result);
        list=box(home,0,false);
        tip=text(home,"",14,soft,16);tip.setLineSpacing(dp(3),1);
        button(home,"Refresh",false).setOnClickListener(v->{Playback.failure="";nearby.restart();});
        player=box(root,14,false);player.setVisibility(View.GONE);
        status=text(player,"Connecting…",15,mint,12);center(status);
        macTitle=text(player,"",27,white,10);bold(macTitle);center(macTitle);
        signal=add(player,new Signal(),8);signal.getLayoutParams().height=dp(176);
        digits=text(player,"",21,white,4);center(digits);bold(digits);
        volumeBox=box(player,10,true);
        percent=text(volumeBox,"Volume   "+Playback.volume+"%",19,white,0);bold(percent);
        SeekBar volume=add(volumeBox,new SeekBar(this),8);volume.setMax(100);volume.setProgress(Playback.volume);
        volume.setMinimumHeight(dp(48));volume.setContentDescription("Phone volume");
        volume.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener(){
            public void onStartTrackingTouch(SeekBar b) {}
            public void onStopTrackingTouch(SeekBar b) {}
            public void onProgressChanged(SeekBar b,int v,boolean user) {
                Playback.adjust(v,Playback.muted);percent.setText("Volume   "+v+"%");
            }
        });
        mute=button(volumeBox,"Mute this phone",false);mute.setOnClickListener(v->Playback.adjust(Playback.volume,!Playback.muted));
        disconnect=button(player,"Disconnect",false);
        disconnect.setOnClickListener(v->{Playback.failure="";stopService(new Intent(this,Playback.class));});
        center(text(player,"Mac → Outputs থেকে এই ফোনে টিক দিন।\nতারপর Start Sync চাপুন।",14,soft,16));
        setContentView(page);
    }
    @Override protected void onStart(){super.onStart();waiting=false;if(!Playback.active)nearby.start();ui.post(refresh);}
    @Override protected void onStop(){nearby.stop();ui.removeCallbacksAndMessages(null);super.onStop();}
    private final class Signal extends View {
        int level;
        final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
        Signal(){super(MainActivity.this);}
        @Override protected void onDraw(Canvas c) {
            float x=getWidth()/2f,y=getHeight()/2f,r=Math.min(x,y);
            p.setShader(new RadialGradient(x,y,r,new int[]{0xff164e5b,0xff0c2839,ink},null,Shader.TileMode.CLAMP));
            p.setStyle(Paint.Style.FILL);c.drawCircle(x,y,r,p);p.setShader(null);
            p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(dp(1));
            for(int j=1;j<=3;j++){p.setColor(0x495bdabe-(j-1)*0x10000000);c.drawCircle(x,y,r*(.34f+.18f*j),p);}
            p.setStyle(Paint.Style.FILL);p.setColor(0xffbaff90);c.drawCircle(x+r*.51f,y-r*.51f,dp(4),p);
            p.setStrokeCap(Paint.Cap.ROUND);
            int[] h={10,22,34,16,29,12,48,24,62,34,49,24,12,30,18,25,10};
            for(int j=-8;j<=8;j++){
                float length=r*h[j+8]*(this==signal?.15f+level*.024f:1f)/150;
                p.setStrokeWidth(dp(4));p.setColor(j<0?0xff53c9fe:mint);
                c.drawLine(x+j*r*.09f,y-length,x+j*r*.09f,y+length,p);
            }
        }
    }
}
