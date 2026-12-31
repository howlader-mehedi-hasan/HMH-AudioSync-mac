package site.howlader.receive;

import java.io.*;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.UUID;
import javax.crypto.Cipher;
import javax.crypto.Mac;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/** Shared by the phone and the local interoperability test. */
public final class Wire {
    private final DataInputStream input;
    private final SecretKeySpec key;
    private final Cipher decrypt=Cipher.getInstance("AES/GCM/NoPadding");
    private final byte[] packet=new byte[1956];
    private final byte[] clear=new byte[1928];
    private long last;
    public static String normalize(String code) {
        return code.toUpperCase(Locale.ROOT).replaceAll("[\\s-]","");
    }
    public Wire(Socket socket,String code,UUID id,String name) throws Exception {
        input=new DataInputStream(socket.getInputStream());
        byte[] challenge=new byte[32];
        input.readFully(challenge);
        Mac mac=Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(normalize(code).getBytes(StandardCharsets.US_ASCII),"HmacSHA256"));
        key=new SecretKeySpec(mac.doFinal(challenge),"AES");
        ByteBuffer header=ByteBuffer.allocate(64);
        header.putInt(0x484d4831).putLong(id.getMostSignificantBits()).putLong(id.getLeastSignificantBits());
        byte[] label=name.getBytes(StandardCharsets.UTF_8);
        int len=Math.min(44,label.length);
        while(len>0 && len<label.length && (label[len]&0xc0)==0x80) len--;
        header.put(label,0,len);
        Cipher encrypt=Cipher.getInstance("AES/GCM/NoPadding");
        encrypt.init(Cipher.ENCRYPT_MODE,key);
        OutputStream out=socket.getOutputStream();
        out.write(encrypt.getIV());
        out.write(encrypt.doFinal(header.array()));
        out.flush();
    }
    // Authenticated sequence followed by 480 frames of little-endian PCM16 stereo.
    public boolean read(byte[] samples) throws Exception {
        input.readFully(packet);
        decrypt.init(Cipher.DECRYPT_MODE,key,new GCMParameterSpec(128,packet,0,12));
        int n=decrypt.doFinal(packet,12,packet.length-12,clear,0);
        if(n!=clear.length) throw new IOException("Invalid frame length");
        long seq=ByteBuffer.wrap(clear).getLong();
        if(seq==0) return false;
        if(seq<=last) throw new IOException("Unexpected audio frame");
        last=seq;
        System.arraycopy(clear,8,samples,0,1920);
        return true;
    }
}
