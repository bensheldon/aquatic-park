package home.portal.frame;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.function.Consumer;
import java.util.regex.Pattern;

/**
 * Tiny LAN HTTP server so a phone can upload/delete photos and videos after scanning the QR code.
 * Every request must carry the secret token (?t=...) that's embedded in the QR URL.
 *
 *   GET  /?t=TOKEN                 upload page (assets/upload.html)
 *   GET  /api/list?t=TOKEN         JSON array of file names
 *   GET  /photo/NAME?t=TOKEN       the photo/video (thumbnails; supports Range)
 *   POST /api/upload?t=TOKEN       raw body; Content-Type picks .jpg or a video extension
 *   POST /api/delete?t=TOKEN&name= delete a photo/video
 *   POST /api/update?t=TOKEN       raw APK body -> self-update (confirm on the Portal)
 */
final class UploadServer {
  static final int PORT = 8080;
  private static final long MAX_UPLOAD = 40L * 1024 * 1024;
  private static final long MAX_VIDEO_UPLOAD = 1024L * 1024 * 1024;
  private static final Pattern SAFE_NAME = Pattern.compile("[A-Za-z0-9._-]{1,100}");

  private final File dir;
  private final String token;
  private final String page;
  private final Consumer<File> onChange;
  private final Consumer<File> onUpdate;
  private final ExecutorService pool = Executors.newFixedThreadPool(4);
  private final SecureRandom random = new SecureRandom();
  private ServerSocket server;

  UploadServer(File dir, String token, String page, Consumer<File> onChange,
      Consumer<File> onUpdate) {
    this.onUpdate = onUpdate;
    this.dir = dir;
    this.page = page;
    this.token = token;
    this.onChange = onChange;
  }

  void start() throws IOException {
    server = new ServerSocket();
    server.setReuseAddress(true);
    server.bind(new InetSocketAddress(PORT));
    Thread t = new Thread(() -> {
      while (!server.isClosed()) {
        try {
          Socket s = server.accept();
          pool.execute(() -> handle(s));
        } catch (IOException ignored) {
          // closed
        }
      }
    }, "upload-server");
    t.setDaemon(true);
    t.start();
  }

  void stop() {
    try {
      if (server != null) server.close();
    } catch (IOException ignored) {
    }
    pool.shutdownNow();
  }

  /** First site-local IPv4 address (the Wi-Fi address), or null. */
  static String lanAddress() {
    try {
      for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
        if (!ni.isUp() || ni.isLoopback()) continue;
        for (InetAddress a : Collections.list(ni.getInetAddresses())) {
          if (a.isSiteLocalAddress() && a.getAddress().length == 4) return a.getHostAddress();
        }
      }
    } catch (Exception ignored) {
    }
    return null;
  }

  private void handle(Socket s) {
    try (s) {
      s.setSoTimeout(120_000);
      InputStream in = new BufferedInputStream(s.getInputStream());
      OutputStream out = s.getOutputStream();

      String requestLine = readLine(in);
      if (requestLine == null) return;
      String[] parts = requestLine.split(" ");
      if (parts.length < 2) return;
      String method = parts[0];
      String target = parts[1];

      long contentLength = 0;
      String contentType = "";
      String range = null;
      String line;
      while ((line = readLine(in)) != null && !line.isEmpty()) {
        int c = line.indexOf(':');
        if (c <= 0) continue;
        String key = line.substring(0, c).trim().toLowerCase(Locale.US);
        String value = line.substring(c + 1).trim();
        if (key.equals("content-length")) contentLength = Long.parseLong(value);
        else if (key.equals("content-type")) contentType = value.toLowerCase(Locale.US);
        else if (key.equals("range")) range = value;
      }

      String path = target;
      Map<String, String> query = new HashMap<>();
      int q = target.indexOf('?');
      if (q >= 0) {
        path = target.substring(0, q);
        for (String kv : target.substring(q + 1).split("&")) {
          int e = kv.indexOf('=');
          if (e > 0) {
            query.put(URLDecoder.decode(kv.substring(0, e), "UTF-8"),
                URLDecoder.decode(kv.substring(e + 1), "UTF-8"));
          }
        }
      }

      if (!constantTimeEquals(token, query.get("t"))) {
        send(out, 403, "text/plain", "Scan the QR code on the photo frame to get access.\n");
        return;
      }

      if (method.equals("GET") && path.equals("/")) {
        send(out, 200, "text/html; charset=utf-8", page.replace("__TOKEN__", token));
      } else if (method.equals("GET") && path.equals("/api/list")) {
        send(out, 200, "application/json", listJson());
      } else if (method.equals("GET") && path.startsWith("/photo/")) {
        servePhoto(out, path.substring("/photo/".length()), range);
      } else if (method.equals("POST") && path.equals("/api/upload")) {
        upload(in, out, contentLength, contentType);
      } else if (method.equals("POST") && path.equals("/api/update")) {
        selfUpdate(in, out, contentLength);
      } else if (method.equals("POST") && path.equals("/api/delete")) {
        delete(out, query.get("name"));
      } else {
        send(out, 404, "text/plain", "Not found\n");
      }
    } catch (Exception ignored) {
      // client went away, bad request, etc.
    }
  }

  private String listJson() {
    File[] files = dir.listFiles(f -> f.isFile() && FrameActivity.isMedia(f.getName()));
    if (files == null) files = new File[0];
    Arrays.sort(files, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
    StringBuilder sb = new StringBuilder("[");
    for (int i = 0; i < files.length; i++) {
      if (i > 0) sb.append(',');
      sb.append('"').append(files[i].getName()).append('"');
    }
    return sb.append(']').toString();
  }

  /** Serves a photo or video. Supports single byte ranges, which Safari needs for video. */
  private void servePhoto(OutputStream out, String name, String range) throws IOException {
    File f = safeFile(name);
    if (f == null || !f.isFile()) {
      send(out, 404, "text/plain", "Not found\n");
      return;
    }
    String n = name.toLowerCase(Locale.US);
    String type = n.endsWith(".png") ? "image/png"
        : n.endsWith(".mov") ? "video/quicktime"
        : n.endsWith(".mp4") || n.endsWith(".m4v") ? "video/mp4"
        : n.endsWith(".webm") ? "video/webm"
        : n.endsWith(".3gp") ? "video/3gpp"
        : "image/jpeg";
    long size = f.length();
    long start = 0, end = size - 1;
    boolean partial = false;
    if (range != null && range.startsWith("bytes=") && !range.contains(",")) {
      String[] se = range.substring(6).split("-", 2);
      try {
        if (se[0].isEmpty()) {
          start = Math.max(0, size - Long.parseLong(se[1]));
        } else {
          start = Long.parseLong(se[0]);
          if (se.length > 1 && !se[1].isEmpty()) end = Math.min(end, Long.parseLong(se[1]));
        }
        partial = true;
      } catch (NumberFormatException ignored) {
      }
      if (start > end || start >= size) {
        out.write(("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" + size
            + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
            .getBytes(StandardCharsets.US_ASCII));
        out.flush();
        return;
      }
    }
    long length = end - start + 1;
    String h = "HTTP/1.1 " + (partial ? "206 Partial Content" : "200 OK") + "\r\n"
        + "Content-Type: " + type + "\r\n"
        + "Content-Length: " + length + "\r\n"
        + "Accept-Ranges: bytes\r\n"
        + (partial ? "Content-Range: bytes " + start + "-" + end + "/" + size + "\r\n" : "")
        + "Cache-Control: no-store\r\n"
        + "Connection: close\r\n\r\n";
    out.write(h.getBytes(StandardCharsets.US_ASCII));
    try (InputStream fin = new FileInputStream(f)) {
      long skipped = 0;
      while (skipped < start) {
        long k = fin.skip(start - skipped);
        if (k <= 0) throw new IOException("skip failed");
        skipped += k;
      }
      copy(fin, out, length);
    }
    out.flush();
  }

  private void upload(InputStream in, OutputStream out, long length, String contentType)
      throws IOException {
    String ext = contentType.startsWith("video/quicktime") ? "mov"
        : contentType.startsWith("video/mp4") ? "mp4"
        : contentType.startsWith("video/webm") ? "webm"
        : contentType.startsWith("video/3gpp") ? "3gp"
        : contentType.startsWith("video/") ? "mp4"
        : "jpg";
    boolean video = !ext.equals("jpg");
    long max = video ? MAX_VIDEO_UPLOAD : MAX_UPLOAD;
    if (length <= 0 || length > max) {
      send(out, 413, "text/plain",
          video ? "Video must be under 1 GB\n" : "Photo must be under 40 MB\n");
      return;
    }
    if (dir.getUsableSpace() < length + 200L * 1024 * 1024) {
      send(out, 507, "text/plain", "Not enough storage on the frame\n");
      return;
    }
    byte[] rnd = new byte[4];
    random.nextBytes(rnd);
    String name = String.format(Locale.US, "phone-%d-%02x%02x%02x%02x.%s",
        System.currentTimeMillis(), rnd[0], rnd[1], rnd[2], rnd[3], ext);
    File part = new File(dir, name + ".part");
    try (OutputStream fout = new FileOutputStream(part)) {
      copy(in, fout, length);
    } catch (IOException e) {
      part.delete();
      throw e;
    }
    if (!part.renameTo(new File(dir, name))) {
      part.delete();
      send(out, 500, "text/plain", "Could not save\n");
      return;
    }
    onChange.accept(new File(dir, name));
    send(out, 200, "application/json", "{\"name\":\"" + name + "\"}");
  }

  /** Saves an uploaded APK outside the photos dir and hands it to the activity to install. */
  private void selfUpdate(InputStream in, OutputStream out, long length) throws IOException {
    if (length <= 0 || length > 200L * 1024 * 1024) {
      send(out, 413, "text/plain", "APK missing or too large\n");
      return;
    }
    File apk = new File(dir.getParentFile(), "update.apk");
    try (OutputStream fout = new FileOutputStream(apk)) {
      copy(in, fout, length);
    }
    onUpdate.accept(apk);
    send(out, 200, "text/plain", "Received. Confirm the install on the Portal's screen.\n");
  }

  private void delete(OutputStream out, String name) throws IOException {
    File f = safeFile(name);
    if (f == null || !f.isFile() || !f.delete()) {
      send(out, 404, "text/plain", "Not found\n");
      return;
    }
    onChange.accept(null);
    send(out, 200, "application/json", "{}");
  }

  private File safeFile(String name) {
    if (name == null || !SAFE_NAME.matcher(name).matches() || name.startsWith(".")) return null;
    return new File(dir, name);
  }

  private static void copy(InputStream in, OutputStream out, long length) throws IOException {
    byte[] buf = new byte[64 * 1024];
    long left = length;
    while (left > 0) {
      int n = in.read(buf, 0, (int) Math.min(buf.length, left));
      if (n < 0) throw new IOException("short body");
      out.write(buf, 0, n);
      left -= n;
    }
  }

  private static String readLine(InputStream in) throws IOException {
    ByteArrayOutputStream b = new ByteArrayOutputStream();
    int c;
    while ((c = in.read()) != -1) {
      if (c == '\n') break;
      if (c != '\r') b.write(c);
      if (b.size() > 8192) throw new IOException("header too long");
    }
    if (c == -1 && b.size() == 0) return null;
    return b.toString("UTF-8");
  }

  private static void send(OutputStream out, int code, String type, String body) throws IOException {
    byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
    writeHeaders(out, code, type, bytes.length);
    out.write(bytes);
    out.flush();
  }

  private static void writeHeaders(OutputStream out, int code, String type, long length)
      throws IOException {
    String reason = code == 200 ? "OK" : code == 403 ? "Forbidden" : code == 404 ? "Not Found"
        : code == 413 ? "Payload Too Large" : code == 507 ? "Insufficient Storage" : "Error";
    String h = "HTTP/1.1 " + code + " " + reason + "\r\n"
        + "Content-Type: " + type + "\r\n"
        + "Content-Length: " + length + "\r\n"
        + "Cache-Control: no-store\r\n"
        + "Connection: close\r\n\r\n";
    out.write(h.getBytes(StandardCharsets.US_ASCII));
  }

  private static boolean constantTimeEquals(String expected, String actual) {
    if (actual == null) return false;
    return MessageDigest.isEqual(expected.getBytes(StandardCharsets.UTF_8),
        actual.getBytes(StandardCharsets.UTF_8));
  }
}
