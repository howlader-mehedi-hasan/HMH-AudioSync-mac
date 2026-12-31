package site.howlader.receive;

import java.io.*;
import java.net.Socket;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.security.interfaces.ECPublicKey;
import java.security.spec.*;
import java.math.BigInteger;
import java.util.*;
import java.util.function.Consumer;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

public final class Wire {
    private final DataInputStream input;
    private final SecretKeySpec key;
    private final Cipher decrypt=Cipher.getInstance("AES/GCM/NoPadding");
    private final byte[] packet=new byte[1956];
    private final byte[] clear=new byte[1928];
    private long last;
    public final String serverID;
    public static KeyPair generate() throws Exception {
        KeyPairGenerator gen=KeyPairGenerator.getInstance("EC");
        gen.initialize(new ECGenParameterSpec("secp256r1"));
        return gen.generateKeyPair();
    }
    private static void coordinate(BigInteger v,byte[] raw,int start) {
        byte[] b=v.toByteArray();
        int n=Math.min(32,b.length);
        System.arraycopy(b,b.length-n,raw,start+32-n,n);
    }
    private static byte[] expand(byte[] prk,byte[] hello,byte[] pub,String label) throws Exception {
        Mac mac=Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(prk,"HmacSHA256"));
        mac.update(hello);mac.update(pub);mac.update(label.getBytes(StandardCharsets.US_ASCII));mac.update((byte)1);
        return mac.doFinal();
    }
    public Wire(Socket socket,KeyPair identity,UUID id,String name,String expected,Consumer<String> check) throws Exception {
        input=new DataInputStream(socket.getInputStream());
        byte[] hello=new byte[101];
        input.readFully(hello);
        if(ByteBuffer.wrap(hello).getInt()!=0x484d4832 || hello[4]!=4) throw new IOException("Update server");
        byte[] server=Arrays.copyOfRange(hello,4,69);
        StringBuilder hex=new StringBuilder();
        for(byte b:MessageDigest.getInstance("SHA-256").digest(server))hex.append(String.format(Locale.ROOT,"%02x",b&255));
        serverID=hex.toString();
        if(expected==null || (expected.length()!=12 && expected.length()!=64) || !serverID.startsWith(expected))
            throw new GeneralSecurityException("Different Mac");
        ECPublicKey own=(ECPublicKey)identity.getPublic();
        ECPoint point=new ECPoint(new BigInteger(1,Arrays.copyOfRange(server,1,33)),new BigInteger(1,Arrays.copyOfRange(server,33,65)));
        PublicKey remote=KeyFactory.getInstance("EC").generatePublic(new ECPublicKeySpec(point,own.getParams()));
        byte[] pub=new byte[65];pub[0]=4;
        coordinate(own.getW().getAffineX(),pub,1); coordinate(own.getW().getAffineY(),pub,33);
        KeyAgreement agreement=KeyAgreement.getInstance("ECDH");
        agreement.init(identity.getPrivate());agreement.doPhase(remote,true);
        Mac mac=Mac.getInstance("HmacSHA256");
        mac.init(new SecretKeySpec(Arrays.copyOfRange(hello,69,101),"HmacSHA256"));
        byte[] prk=mac.doFinal(agreement.generateSecret());
        key=new SecretKeySpec(expand(prk,hello,pub,"audio"),"AES");
        long number=ByteBuffer.wrap(expand(prk,hello,pub,"verify")).getInt()&0xffffffffL;
        check.accept(String.format(Locale.ROOT,"%06d",number%1000000));
        ByteBuffer header=ByteBuffer.allocate(64);
        header.putInt(0x484d4832).putLong(id.getMostSignificantBits()).putLong(id.getLeastSignificantBits());
        byte[] label=name.getBytes(StandardCharsets.UTF_8);
        int len=Math.min(44,label.length);
        while(len>0 && len<label.length && (label[len]&0xc0)==0x80)len--;
        header.put(label,0,len);
        Cipher encrypt=Cipher.getInstance("AES/GCM/NoPadding");
        encrypt.init(Cipher.ENCRYPT_MODE,new SecretKeySpec(expand(prk,hello,pub,"join"),"AES"));
        OutputStream out=socket.getOutputStream();
        out.write(pub);out.write(encrypt.getIV());out.write(encrypt.doFinal(header.array()));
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
