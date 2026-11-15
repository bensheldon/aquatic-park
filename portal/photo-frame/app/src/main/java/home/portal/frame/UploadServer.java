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
 * Tiny LAN HTTP server so a phone can upload/delete photos after scanning the QR code.
 * Every request must carry the secret token (?t=...) that's embedded in the QR URL.
 *
 *   GET  /?t=TOKEN                 upload page
 *   GET  /api/list?t=TOKEN         JSON array of file names
 *   GET  /photo/NAME?t=TOKEN       the image (used for thumbnails)
 *   POST /api/upload?t=TOKEN       raw image body -> saved as phone-*.jpg
 *   POST /api/delete?t=TOKEN&name= delete a photo
 */
final class UploadServer {
  static final int PORT = 8080;
  private static final long MAX_UPLOAD = 40L * 1024 * 1024;
  private static final Pattern SAFE_NAME = Pattern.compile("[A-Za-z0-9._-]{1,100}");

  private final File dir;
  private final String token;
  private final Consumer<File> onChange;
  private final ExecutorService pool = Executors.newFixedThreadPool(4);
  private final SecureRandom random = new SecureRandom();
  private ServerSocket server;

  UploadServer(File dir, String token, Consumer<File> onChange) {
    this.dir = dir;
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
      s.setSoTimeout(60_000);
      InputStream in = new BufferedInputStream(s.getInputStream());
      OutputStream out = s.getOutputStream();

      String requestLine = readLine(in);
      if (requestLine == null) return;
      String[] parts = requestLine.split(" ");
      if (parts.length < 2) return;
      String method = parts[0];
      String target = parts[1];

      long contentLength = 0;
      String line;
      while ((line = readLine(in)) != null && !line.isEmpty()) {
        int c = line.indexOf(':');
        if (c > 0 && line.substring(0, c).trim().equalsIgnoreCase("content-length")) {
          contentLength = Long.parseLong(line.substring(c + 1).trim());
        }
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
        send(out, 200, "text/html; charset=utf-8", PAGE.replace("__TOKEN__", token));
      } else if (method.equals("GET") && path.equals("/api/list")) {
        send(out, 200, "application/json", listJson());
      } else if (method.equals("GET") && path.startsWith("/photo/")) {
        servePhoto(out, path.substring("/photo/".length()));
      } else if (method.equals("POST") && path.equals("/api/upload")) {
        upload(in, out, contentLength);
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
    File[] files = dir.listFiles(f -> f.isFile() && FrameActivity.isImage(f.getName()));
    if (files == null) files = new File[0];
    Arrays.sort(files, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
    StringBuilder sb = new StringBuilder("[");
    for (int i = 0; i < files.length; i++) {
      if (i > 0) sb.append(',');
      sb.append('"').append(files[i].getName()).append('"');
    }
    return sb.append(']').toString();
  }

  private void servePhoto(OutputStream out, String name) throws IOException {
    File f = safeFile(name);
    if (f == null || !f.isFile()) {
      send(out, 404, "text/plain", "Not found\n");
      return;
    }
    String type = name.toLowerCase(Locale.US).endsWith(".png") ? "image/png" : "image/jpeg";
    writeHeaders(out, 200, type, f.length());
    try (InputStream fin = new FileInputStream(f)) {
      copy(fin, out, f.length());
    }
    out.flush();
  }

  private void upload(InputStream in, OutputStream out, long length) throws IOException {
    if (length <= 0 || length > MAX_UPLOAD) {
      send(out, 413, "text/plain", "Photo must be under 40 MB\n");
      return;
    }
    byte[] rnd = new byte[4];
    random.nextBytes(rnd);
    String name = String.format(Locale.US, "phone-%d-%02x%02x%02x%02x.jpg",
        System.currentTimeMillis(), rnd[0], rnd[1], rnd[2], rnd[3]);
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
        : code == 413 ? "Payload Too Large" : "Error";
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

  private static final String PAGE = "<!doctype html>\n"
      + "<html><head><meta charset=utf-8>\n"
      + "<meta name=viewport content='width=device-width,initial-scale=1'>\n"
      + "<title>Photo Frame</title>\n"
      + "<style>\n"
      + "body{font:17px -apple-system,system-ui,sans-serif;margin:0;padding:20px;background:#111;color:#eee}\n"
      + "h1{font-size:24px;margin:0 0 16px}\n"
      + "label.btn{display:block;text-align:center;background:#0a84ff;color:#fff;padding:16px;border-radius:12px;font-weight:600}\n"
      + "#status{margin:12px 0;min-height:1.4em;color:#aaa}\n"
      + "#grid{display:grid;grid-template-columns:repeat(3,1fr);gap:6px}\n"
      + ".t{position:relative;aspect-ratio:1;background:#222;border-radius:6px;overflow:hidden}\n"
      + ".t img{width:100%;height:100%;object-fit:cover}\n"
      + ".t button{position:absolute;top:4px;right:4px;border:0;border-radius:50%;width:30px;height:30px;"
      + "background:rgba(0,0,0,.65);color:#fff;font-size:18px;line-height:30px;padding:0}\n"
      + "</style></head><body>\n"
      + "<h1>Photo Frame</h1>\n"
      + "<label class=btn>Add photos<input id=pick type=file accept='image/*' multiple hidden></label>\n"
      + "<div id=status></div>\n"
      + "<div id=grid></div>\n"
      + "<script>\n"
      + "const T=encodeURIComponent('__TOKEN__');\n"
      + "const status=document.getElementById('status'),grid=document.getElementById('grid');\n"
      // Downscale + re-encode as JPEG in the browser: handles HEIC and EXIF rotation, shrinks upload.
      + "async function toJpeg(file){\n"
      + "  try{\n"
      + "    const bmp=await createImageBitmap(file);\n"
      + "    const s=Math.min(1,1920/Math.max(bmp.width,bmp.height));\n"
      + "    const c=document.createElement('canvas');\n"
      + "    c.width=Math.round(bmp.width*s);c.height=Math.round(bmp.height*s);\n"
      + "    c.getContext('2d').drawImage(bmp,0,0,c.width,c.height);\n"
      + "    return await new Promise(r=>c.toBlob(b=>r(b||file),'image/jpeg',0.88));\n"
      + "  }catch(e){return file}\n"
      + "}\n"
      + "document.getElementById('pick').onchange=async e=>{\n"
      + "  const files=[...e.target.files];let ok=0;\n"
      + "  for(const [i,f] of files.entries()){\n"
      + "    status.textContent=`Uploading ${i+1} of ${files.length}…`;\n"
      + "    try{\n"
      + "      const r=await fetch('/api/upload?t='+T,{method:'POST',body:await toJpeg(f)});\n"
      + "      if(r.ok)ok++;\n"
      + "    }catch(err){}\n"
      + "  }\n"
      + "  status.textContent=ok===files.length?`Added ${ok} photo${ok===1?'':'s'} ✓`:`Added ${ok} of ${files.length} — some failed`;\n"
      + "  e.target.value='';load();\n"
      + "};\n"
      + "async function del(name,el){\n"
      + "  if(!confirm('Remove this photo from the frame?'))return;\n"
      + "  const r=await fetch('/api/delete?t='+T+'&name='+encodeURIComponent(name),{method:'POST'});\n"
      + "  if(r.ok)el.remove();\n"
      + "}\n"
      + "async function load(){\n"
      + "  const names=await (await fetch('/api/list?t='+T)).json();\n"
      + "  grid.innerHTML='';\n"
      + "  if(!names.length){status.textContent||(status.textContent='No photos on the frame yet.')}\n"
      + "  for(const n of names){\n"
      + "    const d=document.createElement('div');d.className='t';\n"
      + "    const img=document.createElement('img');img.loading='lazy';\n"
      + "    img.src='/photo/'+encodeURIComponent(n)+'?t='+T;\n"
      + "    const b=document.createElement('button');b.textContent='×';b.onclick=()=>del(n,d);\n"
      + "    d.append(img,b);grid.append(d);\n"
      + "  }\n"
      + "}\n"
      + "load();\n"
      + "</script></body></html>\n";
}
