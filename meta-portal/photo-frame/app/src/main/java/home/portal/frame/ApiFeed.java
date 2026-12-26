package home.portal.frame;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.Properties;

/**
 * The Aquatic Park API's v1/latest.json, with the last good response saved on disk. It works
 * like the iPhone app's (ios/Shared/API/ResponseCache.swift): ask only for what changed (ETag and
 * Last-Modified, answered with 304 Not Modified), and show the last good data when the API can't
 * be reached or sends something that can't be read.
 */
final class ApiFeed {
  static final String URL = "https://bensheldon.github.io/aquatic-park/v1/latest.json";
  /** A check that worked waits an hour; the API publishes hourly. */
  static final long REFRESH_MS = 60 * 60_000L;
  /** A check that failed is tried again a minute later. */
  static final long RETRY_MS = 60_000L;

  static final class Result {
    /** The new data, or null when it hasn't changed or the check failed. */
    final Conditions data;
    final boolean ok;
    Result(Conditions data, boolean ok) { this.data = data; this.ok = ok; }
    long nextCheckMs() { return ok ? REFRESH_MS : RETRY_MS; }
  }

  private final String url;
  private final File body, validators;

  ApiFeed(String url, File dir) {
    this.url = url;
    dir.mkdirs();
    body = new File(dir, "latest.json");
    validators = new File(dir, "latest.validators");
  }

  /** The saved copy, however old, or null if there's none that can be read. */
  Conditions saved() {
    try {
      return Conditions.parse(new String(Files.readAllBytes(body.toPath()), StandardCharsets.UTF_8));
    } catch (Exception e) {
      return null;
    }
  }

  /** Updated at: when the saved copy was last saved or confirmed unchanged, or 0 without one. */
  long updatedAt() { return body.lastModified(); }

  /** Asks the API for new data and saves it. Call it off the main thread. */
  Result check() {
    HttpURLConnection c = null;
    try {
      c = (HttpURLConnection) new URL(url).openConnection();
      c.setConnectTimeout(15_000);
      c.setReadTimeout(20_000);
      c.setUseCaches(false);
      c.setRequestProperty("User-Agent", "portal-photo-frame");
      // Without a copy that can be read, a 304 would leave nothing to show.
      if (saved() != null) {
        Properties old = readValidators();
        if (old.containsKey("etag")) c.setRequestProperty("If-None-Match", old.getProperty("etag"));
        if (old.containsKey("lastModified")) c.setRequestProperty("If-Modified-Since", old.getProperty("lastModified"));
      }
      int code = c.getResponseCode();
      if (code == HttpURLConnection.HTTP_NOT_MODIFIED) {
        body.setLastModified(System.currentTimeMillis());
        return new Result(null, true);
      }
      if (code != HttpURLConnection.HTTP_OK) throw new IOException("HTTP " + code);
      byte[] bytes = readAll(c.getInputStream());
      Conditions data = Conditions.parse(new String(bytes, StandardCharsets.UTF_8));
      save(bytes, c.getHeaderField("ETag"), c.getHeaderField("Last-Modified"));
      return new Result(data, true);
    } catch (Exception e) {
      return new Result(null, false);
    } finally {
      if (c != null) c.disconnect();
    }
  }

  private Properties readValidators() {
    Properties p = new Properties();
    try (InputStream in = Files.newInputStream(validators.toPath())) { p.load(in); } catch (Exception ignored) { }
    return p;
  }

  /** Saves the body before its validators, so a crash between them only costs a download. */
  private void save(byte[] bytes, String etag, String lastModified) {
    try {
      write(body, bytes);
      Properties p = new Properties();
      if (etag != null) p.setProperty("etag", etag);
      if (lastModified != null) p.setProperty("lastModified", lastModified);
      ByteArrayOutputStream out = new ByteArrayOutputStream();
      p.store(out, null);
      write(validators, out.toByteArray());
    } catch (IOException ignored) {
      // A full disk: the new data still shows, it just isn't kept.
    }
  }

  private static void write(File f, byte[] bytes) throws IOException {
    File tmp = new File(f.getPath() + ".tmp");
    try (FileOutputStream out = new FileOutputStream(tmp)) { out.write(bytes); }
    Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
  }

  private static byte[] readAll(InputStream in) throws IOException {
    ByteArrayOutputStream b = new ByteArrayOutputStream();
    byte[] buf = new byte[16 * 1024];
    for (int n; (n = in.read(buf)) > 0; ) b.write(buf, 0, n);
    return b.toByteArray();
  }
}
