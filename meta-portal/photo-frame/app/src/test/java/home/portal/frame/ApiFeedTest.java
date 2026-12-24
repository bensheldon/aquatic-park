package home.portal.frame;

import static org.junit.Assert.*;

import org.junit.After;
import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;

/** Runs the feed against a small local server, never the real API. */
public class ApiFeedTest {
  @Rule public TemporaryFolder tmp = new TemporaryFolder();
  private ServerSocket server;
  private volatile String status = "200 OK", body = ConditionsTest.fixture();
  private final BlockingQueue<String> requests = new LinkedBlockingQueue<>();
  private ApiFeed feed;

  @Before public void start() throws Exception {
    server = new ServerSocket(0, 5, InetAddress.getLoopbackAddress());
    Thread t = new Thread(() -> {
      while (!server.isClosed()) {
        try (Socket s = server.accept()) {
          BufferedReader in = new BufferedReader(new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8));
          StringBuilder head = new StringBuilder();
          for (String l; (l = in.readLine()) != null && !l.isEmpty(); ) head.append(l).append('\n');
          requests.add(head.toString());
          byte[] b = status.startsWith("304") ? new byte[0] : body.getBytes(StandardCharsets.UTF_8);
          OutputStream out = s.getOutputStream();
          out.write(("HTTP/1.1 " + status + "\r\nETag: \"one\"\r\nLast-Modified: Thu, 24 Dec 2026 17:57:06 GMT\r\n"
              + (status.startsWith("304") ? "" : "Content-Length: " + b.length + "\r\n") + "Connection: close\r\n\r\n").getBytes(StandardCharsets.UTF_8));
          out.write(b);
          out.flush();
        } catch (Exception ignored) { }
      }
    });
    t.setDaemon(true);
    t.start();
    feed = newFeed();
  }

  @After public void stop() throws Exception { server.close(); }

  private ApiFeed newFeed() {
    return new ApiFeed("http://127.0.0.1:" + server.getLocalPort() + "/v1/latest.json", new File(tmp.getRoot(), "api"));
  }

  private File saved() { return new File(tmp.getRoot(), "api/latest.json"); }

  @Test public void savesWhatItFetchesForTheNextStart() {
    assertNull(feed.saved());
    ApiFeed.Result r = feed.check();
    assertTrue(r.ok);
    assertNotNull(r.data);
    assertFalse(requests.remove().contains("If-None-Match"));
    assertNull(newFeed().saved().missing(ConditionsTest.NOW));
  }

  @Test public void asksOnlyForChangesAndCounts304AsUpdated() {
    feed.check();
    requests.clear();
    assertTrue(saved().setLastModified(1_000_000_000_000L));
    status = "304 Not Modified";
    ApiFeed.Result r = feed.check();
    String sent = requests.remove();
    assertTrue(sent, sent.contains("If-None-Match: \"one\""));
    assertTrue(sent, sent.contains("If-Modified-Since: Thu, 24 Dec 2026 17:57:06 GMT"));
    assertTrue(r.ok);
    assertNull(r.data);
    assertTrue(feed.updatedAt() > 1_000_000_000_000L);
    assertNotNull(feed.saved());
  }

  @Test public void aFailedCheckKeepsTheSavedCopyAndTriesAgainInAMinute() throws Exception {
    assertEquals(ApiFeed.REFRESH_MS, feed.check().nextCheckMs());
    assertTrue(saved().setLastModified(1_000_000_000_000L));
    status = "500 Oops";
    assertFalse(feed.check().ok);
    status = "200 OK";
    body = "<html>captive portal</html>";
    assertFalse(feed.check().ok);
    server.close();
    ApiFeed.Result r = feed.check();
    assertFalse(r.ok);
    assertEquals(ApiFeed.RETRY_MS, r.nextCheckMs());
    assertNotNull(feed.saved());
    assertEquals("the time stays when it was saved", 1_000_000_000_000L, feed.updatedAt());
  }

  @Test public void aSavedCopyThatCantBeReadIsFetchedAgainInFull() throws Exception {
    feed.check();
    requests.clear();
    Files.write(saved().toPath(), "{".getBytes(StandardCharsets.UTF_8));
    assertNull(feed.saved());
    assertNotNull(feed.check().data);
    assertFalse(requests.remove().contains("If-None-Match"));
  }
}
