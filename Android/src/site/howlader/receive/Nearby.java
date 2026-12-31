package site.howlader.receive;

import android.content.Context;
import android.net.*;
import android.net.nsd.*;
import android.net.wifi.WifiManager;
import android.os.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.function.Consumer;

// All result mutations are serialized on the UI thread. Each new network
// invalidates stale resolution callbacks before a fresh search starts.
final class Nearby {
    static final String TYPE="_hmhsync._tcp.";
    static final class Mac {
        final String id,name,host;
        final boolean old;
        Mac(String id,String name,String host,boolean old) {
            this.id=id;this.name=name;this.host=host;this.old=old;
        }
    }
    private final Handler ui=new Handler(Looper.getMainLooper());
    private final ConnectivityManager networks;
    private final NsdManager nsd;
    private final Consumer<List<Mac>> update;
    private final WifiManager.MulticastLock lock;
    private final android.content.SharedPreferences saved;
    private String lastResults="";
    private final Map<String,Mac> services=new LinkedHashMap<>(), replies=new LinkedHashMap<>();
    private final Map<String,Long> expiry=new HashMap<>();
    private final Map<String,NsdServiceInfo> queue=new LinkedHashMap<>();
    private NsdManager.DiscoveryListener listener;
    private volatile int epoch;
    private boolean resolving,started;
    private final ConnectivityManager.NetworkCallback callback=new ConnectivityManager.NetworkCallback(){
        @Override public void onAvailable(Network n){ui.post(()->{if(started) restart();});}
        @Override public void onLost(Network n){ui.post(()->{if(started) restart();});}
    };
    Nearby(Context context,Consumer<List<Mac>> update){
        this.update=update;
        saved=context.getSharedPreferences("receiver",Context.MODE_PRIVATE);
        nsd=context.getSystemService(NsdManager.class);
        networks=context.getSystemService(ConnectivityManager.class);
        WifiManager wifi=context.getApplicationContext().getSystemService(WifiManager.class);
        lock=wifi==null ? null:wifi.createMulticastLock("hmh.discovery");
    }
    void start(){
        if(started) return;
        started=true;
        try { if(lock!=null) lock.acquire(); } catch(RuntimeException ignored) {}
        try { networks.registerDefaultNetworkCallback(callback); } catch(RuntimeException ignored) {}
        restart();
    }
    void stop(){
        if(!started) return;
        started=false;
        try { networks.unregisterNetworkCallback(callback); } catch(RuntimeException ignored) {}
        try { if(lock!=null && lock.isHeld())lock.release(); } catch(RuntimeException ignored) {}
        reset();
    }
    private void reset(){
        epoch++;
        ui.removeCallbacksAndMessages(null);
        if(listener!=null) try {nsd.stopServiceDiscovery(listener);}catch(RuntimeException ignored){}
        listener=null; resolving=false;
        queue.clear();services.clear();replies.clear();expiry.clear();
    }
    void restart(){
        if(!started)return;
        reset();lastResults="force";emit();
        int token=epoch;
        ui.postDelayed(()->{if(token==epoch) browse(token);},180);
        new Thread(()->probe(token),"HMH discovery").start();
    }
    private void emit(){
        Map<String,Mac> list=new LinkedHashMap<>();
        for(Mac m:services.values()) list.put(m.id,m);
        for(Mac m:replies.values()) list.put(m.id,m);
        StringBuilder signature=new StringBuilder();
        for(Mac m:list.values())signature.append(m.id).append(m.name).append(m.host).append('|');
        if(lastResults.contentEquals(signature))return;
        lastResults=signature.toString();
        update.accept(new ArrayList<>(list.values()));
    }
    private void browse(int token){
        listener=new NsdManager.DiscoveryListener(){
            public void onDiscoveryStarted(String s){}
            public void onDiscoveryStopped(String s){}
            public void onStopDiscoveryFailed(String s,int error){}
            public void onStartDiscoveryFailed(String s,int error){
                ui.postDelayed(()->{if(listener==this && epoch==token) browse(token);},2500);
            }
            public void onServiceFound(NsdServiceInfo info){
                ui.post(()->{
                    if(listener!=this || token!=epoch) return;
                    String n=info.getServiceName();
                    if(n.startsWith("HMH2-") || n.startsWith("HMH AudioSync")) {
                        queue.put(n,info); next(token);
                    }
                });
            }
            public void onServiceLost(NsdServiceInfo info){
                ui.post(()->{
                    if(listener!=this || token!=epoch)return;
                    queue.remove(info.getServiceName());
                    services.remove(info.getServiceName());emit();
                });
            }
        };
        try { nsd.discoverServices(TYPE,NsdManager.PROTOCOL_DNS_SD,listener); }
        catch(RuntimeException e) { ui.postDelayed(()->{if(token==epoch)browse(token);},3000); }
    }
    private void next(int token){
        if(resolving || queue.isEmpty() || token!=epoch) return;
        resolving=true;
        NsdServiceInfo info=queue.values().iterator().next();
        String key=info.getServiceName();
        NsdManager.ResolveListener task=new NsdManager.ResolveListener(){
            boolean finished;
            private void finish(NsdServiceInfo x){
                if(token!=epoch || finished) return;
                finished=true;
                resolving=false;
                if(queue.get(key)==info) {
                    queue.remove(key);
                    if(x!=null && x.getHost()!=null && x.getPort()==47727) {
                        InetAddress a=x.getHost();
                        if(Build.VERSION.SDK_INT>=34) for(InetAddress v:x.getHostAddresses())
                            if(v instanceof Inet4Address) {a=v;break;}
                        boolean old=!key.startsWith("HMH2-");
                        String[] parts=key.split("-",3);
                        if(old || parts.length==3) {
                            services.put(key,new Mac(old?key:parts[1],old?key:parts[2],a.getHostAddress(),old));
                            emit();
                        }
                    }
                }
                next(token);
            }
            public void onResolveFailed(NsdServiceInfo i,int e){ui.post(()->finish(null));}
            public void onServiceResolved(NsdServiceInfo i){ui.post(()->finish(i));}
        };
        try { nsd.resolveService(info,task); }
        catch(RuntimeException e) { task.onResolveFailed(info,0); }
        ui.postDelayed(()->task.onResolveFailed(info,0),4000);
    }
    static boolean sameSubnet(InterfaceAddress local,InetAddress remote) {
        int bits=local.getNetworkPrefixLength();
        if(bits<=0 || bits>32)return false;
        int a=java.nio.ByteBuffer.wrap(local.getAddress().getAddress()).getInt();
        int b=java.nio.ByteBuffer.wrap(remote.getAddress()).getInt();
        return (a >>> (32-bits))==(b >>> (32-bits));
    }
    private void probe(int token){
        while(epoch==token) {
            try(DatagramSocket socket=new DatagramSocket()) {
                socket.setBroadcast(true); socket.setSoTimeout(600);
                Set<InetAddress> targets=new HashSet<>();
                targets.add(InetAddress.getByName("255.255.255.255"));
                for(NetworkInterface device: Collections.list(NetworkInterface.getNetworkInterfaces())) {
                    if(!device.isUp() || device.isLoopback() || device.isPointToPoint())continue;
                    for(InterfaceAddress address:device.getInterfaceAddresses())
                        if(address.getBroadcast()!=null) {
                            targets.add(address.getBroadcast());
                            String recent=saved.getString("recentHost","");
                            if(recent.matches("[0-9.]{7,15}") && address.getAddress() instanceof Inet4Address) {
                                InetAddress host=InetAddress.getByName(recent);
                                if(host instanceof Inet4Address && host.isSiteLocalAddress() &&
                                    sameSubnet(address,host))targets.add(host);
                            }
                        }
                }
                String nonce=UUID.randomUUID().toString();
                byte[] ask=("HMH? "+nonce).getBytes(StandardCharsets.UTF_8);
                for(InetAddress target:targets) try {
                    if(epoch==token)socket.send(new DatagramPacket(ask,ask.length,target,47728));
                } catch(Exception ignored){}
                long until=SystemClock.elapsedRealtime()+1000;
                while(epoch==token && SystemClock.elapsedRealtime()<until) {
                    DatagramPacket response=new DatagramPacket(new byte[256],256);
                    socket.receive(response);
                    String[] fields=new String(response.getData(),0,response.getLength(),StandardCharsets.UTF_8).split(" ",4);
                    if(fields.length!=4 || !fields[0].equals("HMH2") || !fields[1].equals(nonce)
                        || !fields[2].matches("[0-9a-f]{12}") || response.getPort()!=47728)continue;
                    Mac mac=new Mac(fields[2],fields[3],response.getAddress().getHostAddress(),false);
                    ui.post(()->{
                        if(epoch!=token || replies.size()>=32 && !replies.containsKey(mac.id))return;
                        replies.put(mac.id,mac);expiry.put(mac.id,SystemClock.elapsedRealtime()+10000);
                        emit();
                    });
                }
            } catch(Exception ignored){}
            ui.post(()->{
                if(token!=epoch)return;
                if(replies.keySet().removeIf(id->expiry.get(id)<SystemClock.elapsedRealtime()))emit();
            });
            try {Thread.sleep(2600);}catch(InterruptedException e){return;}
        }
    }
}
