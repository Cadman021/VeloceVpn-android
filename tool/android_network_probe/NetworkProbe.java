import android.os.Process;
import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Proxy;
import java.net.Socket;
import java.net.URL;
import java.nio.ByteBuffer;
import java.security.SecureRandom;
import java.util.Arrays;

/** Independent, unbound sockets: never run under the VPN app's excluded UID. */
public final class NetworkProbe {
    private static final int TIMEOUT_MS = 6000;
    private static int failures;

    private interface Probe { JSONObject run() throws Exception; }

    private static synchronized void emit(String name, Probe probe) {
        long start = System.currentTimeMillis();
        JSONObject result = new JSONObject();
        try {
            result.put("probe", name).put("timeMs", start).put("uid", Process.myUid());
            JSONObject detail = probe.run();
            result.put("ok", true).put("detail", detail);
        } catch (Exception error) {
            failures++;
            try {
                result.put("ok", false).put("error", error.getClass().getSimpleName())
                    .put("message", String.valueOf(error.getMessage()));
            } catch (Exception ignored) { }
        }
        try { result.put("elapsedMs", System.currentTimeMillis() - start); }
        catch (Exception ignored) { }
        System.out.println(result);
        System.out.flush();
    }

    private static JSONObject https(String address) throws Exception {
        return https(address, Proxy.NO_PROXY);
    }

    private static JSONObject https(String address, Proxy proxy) throws Exception {
        HttpURLConnection connection = (HttpURLConnection)
            new URL("https://" + address + "/cdn-cgi/trace?probe=" + System.nanoTime()).openConnection(proxy);
        connection.setConnectTimeout(TIMEOUT_MS);
        connection.setReadTimeout(TIMEOUT_MS);
        connection.setUseCaches(false);
        connection.setRequestProperty("Connection", "close");
        try {
            int status = connection.getResponseCode();
            if (status != 200) throw new IllegalStateException("HTTP " + status);
            ByteArrayOutputStream bytes = new ByteArrayOutputStream();
            byte[] buffer = new byte[1024];
            try (java.io.InputStream input = connection.getInputStream()) {
                int count;
                while ((count = input.read(buffer)) != -1) {
                    bytes.write(buffer, 0, count);
                    if (bytes.size() > 16384) throw new IllegalStateException("Response too large");
                }
            }
            JSONObject detail = new JSONObject().put("status", status);
            for (String line : bytes.toString("UTF-8").split("\n")) {
                int equals = line.indexOf('=');
                if (equals > 0) {
                    String key = line.substring(0, equals);
                    if (key.equals("ip") || key.equals("loc") || key.equals("tls"))
                        detail.put(key, line.substring(equals + 1).trim());
                }
            }
            if (!detail.has("ip")) throw new IllegalStateException("Missing observed source IP");
            return detail;
        } finally { connection.disconnect(); }
    }

    private static byte[] dnsQuestion(String name, int type, int dnsClass, int id) throws Exception {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        DataOutputStream output = new DataOutputStream(bytes);
        output.writeShort(id);
        output.writeShort(0x0100);
        output.writeShort(1);
        output.writeShort(0);
        output.writeShort(0);
        output.writeShort(0);
        for (String label : name.split("\\.")) {
            byte[] encoded = label.getBytes("US-ASCII");
            output.writeByte(encoded.length);
            output.write(encoded);
        }
        output.writeByte(0);
        output.writeShort(type);
        output.writeShort(dnsClass);
        return bytes.toByteArray();
    }

    private static int u16(byte[] bytes, int offset) {
        return ((bytes[offset] & 255) << 8) | (bytes[offset + 1] & 255);
    }

    private static int skipName(byte[] data, int offset) throws Exception {
        while (offset < data.length) {
            int size = data[offset++] & 255;
            if (size == 0) return offset;
            if ((size & 192) == 192) {
                if (offset >= data.length) throw new IllegalStateException("Truncated DNS pointer");
                return offset + 1;
            }
            if (size > 63 || offset + size > data.length) break;
            offset += size;
        }
        throw new IllegalStateException("Invalid DNS name");
    }

    private static JSONObject dns(String server, boolean tcp, String name, int type, int dnsClass) throws Exception {
        int id = new SecureRandom().nextInt(65536);
        byte[] request = dnsQuestion(name, type, dnsClass, id);
        byte[] response;
        if (tcp) {
            try (Socket socket = new Socket()) {
                socket.connect(new InetSocketAddress(InetAddress.getByName(server), 53), TIMEOUT_MS);
                socket.setSoTimeout(TIMEOUT_MS);
                DataOutputStream output = new DataOutputStream(socket.getOutputStream());
                output.writeShort(request.length);
                output.write(request);
                output.flush();
                DataInputStream input = new DataInputStream(socket.getInputStream());
                int length = input.readUnsignedShort();
                response = new byte[length];
                input.readFully(response);
            }
        } else {
            try (DatagramSocket socket = new DatagramSocket()) {
                socket.connect(InetAddress.getByName(server), 53);
                socket.setSoTimeout(TIMEOUT_MS);
                socket.send(new DatagramPacket(request, request.length));
                DatagramPacket packet = new DatagramPacket(new byte[4096], 4096);
                socket.receive(packet);
                response = Arrays.copyOf(packet.getData(), packet.getLength());
            }
        }
        if (response.length < 12 || u16(response, 0) != id || (u16(response, 2) & 0x8000) == 0)
            throw new IllegalStateException("Invalid DNS response");
        int rcode = response[3] & 15;
        int count = u16(response, 6);
        if (rcode != 0 || count == 0)
            throw new IllegalStateException("DNS rcode=" + rcode + " answers=" + count);
        int offset = 12;
        for (int question = 0; question < u16(response, 4); question++) offset = skipName(response, offset) + 4;
        JSONArray answers = new JSONArray();
        for (int answer = 0; answer < count; answer++) {
            offset = skipName(response, offset);
            if (offset + 10 > response.length) throw new IllegalStateException("Truncated DNS answer");
            int recordType = u16(response, offset);
            int length = u16(response, offset + 8);
            offset += 10;
            if (offset + length > response.length) throw new IllegalStateException("Truncated DNS data");
            if ((recordType == 1 && length == 4) || (recordType == 28 && length == 16)) {
                answers.put(InetAddress.getByAddress(Arrays.copyOfRange(response, offset, offset + length)).getHostAddress());
            } else if (recordType == 16) {
                int end = offset + length;
                int cursor = offset;
                StringBuilder text = new StringBuilder();
                while (cursor < end) {
                    int size = response[cursor++] & 255;
                    if (cursor + size > end) throw new IllegalStateException("Truncated TXT data");
                    text.append(new String(response, cursor, size, "UTF-8"));
                    cursor += size;
                }
                answers.put(text.toString());
            }
            offset += length;
        }
        if (answers.length() == 0) throw new IllegalStateException("No address/TXT answers");
        return new JSONObject().put("server", server).put("transport", tcp ? "tcp" : "udp")
            .put("name", name).put("answers", answers);
    }

    private static JSONObject stun(String host, int port) throws Exception {
        byte[] transaction = new byte[12];
        new SecureRandom().nextBytes(transaction);
        byte[] request = ByteBuffer.allocate(20).putShort((short) 1).putShort((short) 0)
            .putInt(0x2112a442).put(transaction).array();
        try (DatagramSocket socket = new DatagramSocket()) {
            socket.connect(InetAddress.getByName(host), port);
            socket.setSoTimeout(TIMEOUT_MS);
            socket.send(new DatagramPacket(request, request.length));
            DatagramPacket packet = new DatagramPacket(new byte[2048], 2048);
            socket.receive(packet);
            byte[] response = Arrays.copyOf(packet.getData(), packet.getLength());
            if (response.length < 20 || u16(response, 0) != 0x101 ||
                !Arrays.equals(transaction, Arrays.copyOfRange(response, 8, 20)))
                throw new IllegalStateException("Invalid STUN transaction");
            int end = 20 + u16(response, 2);
            if (end > response.length) throw new IllegalStateException("Truncated STUN response");
            for (int offset = 20; offset + 4 <= end; ) {
                int type = u16(response, offset);
                int length = u16(response, offset + 2);
                int data = offset + 4;
                if (data + length > end) throw new IllegalStateException("Truncated STUN attribute");
                if (type == 0x20 || type == 1) {
                    int family = response[data + 1] & 255;
                    int size = family == 1 ? 4 : family == 2 ? 16 : 0;
                    if (size == 0 || length < size + 4) throw new IllegalStateException("Invalid STUN address");
                    byte[] address = Arrays.copyOfRange(response, data + 4, data + 4 + size);
                    if (type == 0x20)
                        for (int index = 0; index < size; index++) address[index] ^= request[4 + index];
                    return new JSONObject().put("server", host).put("port", port)
                        .put("ip", InetAddress.getByAddress(address).getHostAddress());
                }
                offset = data + ((length + 3) & ~3);
            }
            throw new IllegalStateException("STUN response has no mapped address");
        }
    }

    public static void main(String[] args) throws Exception {
        run(args);
        if (failures > 0) System.exit(1);
    }

    private static void run(String[] args) throws Exception {
        if (args.length > 0 && args[0].equals("dns")) {
            String name = args.length > 1 ? args[1] : "www.iana.org";
            emit("dns.system", () -> {
                JSONArray addresses = new JSONArray();
                for (InetAddress address : InetAddress.getAllByName(name)) addresses.put(address.getHostAddress());
                return new JSONObject().put("name", name).put("answers", addresses);
            });
            emit("dns.udp4", () -> dns("1.1.1.1", false, name, 1, 1));
            emit("dns.tcp4", () -> dns("8.8.8.8", true, name, 1, 1));
            emit("dns.udp6", () -> dns("2606:4700:4700::1111", false, name, 28, 1));
            return;
        }
        if (args.length > 0 && args[0].equals("socks")) {
            Proxy proxy = new Proxy(Proxy.Type.SOCKS, new InetSocketAddress("127.0.0.1", Integer.parseInt(args[1])));
            emit("socks.https4", () -> https("1.1.1.1", proxy));
            emit("socks.https6", () -> https("[2606:4700:4700::1111]", proxy));
            return;
        }
        if (args.length > 0 && args[0].equals("resolve")) {
            for (int index = 1; index < args.length; index++) {
                String host = args[index];
                emit("resolve." + host, () -> {
                    JSONArray addresses = new JSONArray();
                    for (InetAddress address : InetAddress.getAllByName(host)) addresses.put(address.getHostAddress());
                    return new JSONObject().put("answers", addresses);
                });
            }
            return;
        }
        if (args.length > 0 && (args[0].equals("watch") || args[0].equals("watch4"))) {
            int count = args.length > 1 ? Integer.parseInt(args[1]) : 30;
            for (int index = 0; index < count; index++) {
                emit("watch.https4", () -> https("1.1.1.1"));
                if (args[0].equals("watch"))
                    emit("watch.https6", () -> https("[2606:4700:4700::1111]"));
                Thread.sleep(250);
            }
            return;
        }
        emit("dns.system", () -> {
            JSONArray addresses = new JSONArray();
            for (InetAddress address : InetAddress.getAllByName("example.com")) addresses.put(address.getHostAddress());
            return new JSONObject().put("answers", addresses);
        });
        emit("https.ipv4", () -> https("1.1.1.1"));
        emit("https.ipv6", () -> https("[2606:4700:4700::1111]"));
        emit("dns.udp4", () -> dns("1.1.1.1", false, "example.com", 1, 1));
        emit("dns.tcp4", () -> dns("8.8.8.8", true, "example.com", 1, 1));
        emit("dns.udp6", () -> dns("2606:4700:4700::1111", false, "example.com", 28, 1));
        emit("dns.source", () -> dns("1.1.1.1", false, "whoami.cloudflare", 16, 3));
        emit("dns.resolver", () -> dns("8.8.8.8", false, "o-o.myaddr.l.google.com", 16, 1));
        emit("udp.stun.cloudflare4", () -> stun("162.159.207.0", 3478));
        emit("udp.stun.cloudflare6", () -> stun("2606:4700:49::a29f:cf00", 3478));
    }
}
