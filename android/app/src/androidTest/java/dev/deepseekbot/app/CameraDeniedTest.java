package dev.deepseekbot.app;

import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.Rect;
import android.os.ParcelFileDescriptor;
import androidx.test.core.app.ActivityScenario;
import androidx.test.core.app.ApplicationProvider;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import androidx.test.uiautomator.By;
import androidx.test.uiautomator.UiDevice;
import androidx.test.uiautomator.UiObject2;
import androidx.test.uiautomator.Until;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;
import org.junit.After;
import org.junit.Test;
import org.junit.runner.RunWith;

/**
 * Pairing with the camera not allowed, the whole way a person goes: Scan the code, Don't allow, the scanner's
 * page says why in text that reads in light and in dark (TailPocket 0.4.1; 0.4.0 drew it near-black on dark grey) and
 * offers Allow and Open Settings and nothing else (Boop has no Pair nearby yet), stays up when the phone turns, and Back
 * leads to the connect screen, where "Connect to a server address" pairs with a computer and opens the chat.
 * Its captures go to /data/local/tmp/boop-pair-shots (not ScreenshotsTest's folder, whose files Nightly checks by name).
 */
@RunWith(AndroidJUnit4.class)
public class CameraDeniedTest {
    private static final String SHOTS = "/data/local/tmp/boop-pair-shots";
    private static final String TAG = "CameraDeniedTest";
    private static final String DENIED = "Camera access is needed to scan the code.";
    private static final int PORT = 38519;
    private final UiDevice device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation());
    private ActivityScenario<MainActivity> scenario;
    private StandInBot bot;

    @After
    public void close() throws Exception {
        try { device.setOrientationNatural(); } catch (Exception ignored) {}
        shell("cmd uimode night no");
        UiObject2 welcome = null;
        if (bot != null) {  // unpair, as NetworkRecoveryTest: /me answers 401 and the app goes back to the welcome screen
            bot.unauthorized = true;
            relaunch();
            welcome = device.wait(Until.findObject(By.res("own-computer")), 60_000);
            bot.stop();
        }
        Thread.sleep(3_000); // NSH 0.4.0's scrollEnded after its view is gone (ChatKeyboardTest)
        if (scenario != null) scenario.close();
        if (bot != null) assertNotNull("the welcome screen after the bot said 401: the pairing is forgotten for the tests after this one", welcome);
    }

    @Test
    public void cameraDeniedReadsInBothThemesOffersAllowAndSettingsAndBackLeadsToAnotherWayIn() throws Exception {
        shell("rm -rf " + SHOTS); shell("mkdir -p " + SHOTS);
        shell("pm revoke io.jingtao.boop android.permission.CAMERA");
        shell("pm clear-permission-flags io.jingtao.boop android.permission.CAMERA user-set user-fixed");
        shell("cmd uimode night no");
        relaunch();
        need("I have my own computer", By.res("own-computer")).click();
        need("Scan the code", By.res("scan")).click();
        need("Android's camera question", By.res(Pattern.compile(".*:id/permission_deny_button"))).click();

        List<String> bad = new ArrayList<>();
        for (String theme : new String[] {"light", "dark"}) {
            shell("cmd uimode night " + (theme.equals("dark") ? "yes" : "no"));
            Thread.sleep(2_500);
            UiObject2 text = need("the camera-denied text (" + theme + ")", By.text(DENIED));
            need("Allow (" + theme + ")", By.text("Allow"));
            need("Open Settings (" + theme + ")", By.text("Open Settings"));
            if (device.hasObject(By.text(Pattern.compile("Pair nearby|就近配对")))) bad.add(theme + ": Pair nearby is offered, and Boop has nowhere for it to go");
            double ratio = contrast(text.getVisibleBounds());
            if (ratio < 4.5) bad.add(String.format("%s: the camera-denied text is %.2f:1 against its background, under 4.5:1", theme, ratio));
            shell("screencap -p " + SHOTS + "/android-pair-denied-" + theme + ".png");
        }

        device.setOrientationLeft();
        Thread.sleep(2_500);
        if (!device.hasObject(By.text(DENIED))) bad.add("turned: the scanner's camera-denied page is gone");
        shell("screencap -p " + SHOTS + "/android-pair-denied-dark-rotated.png");
        device.setOrientationNatural();
        Thread.sleep(2_000);
        shell("cmd uimode night no");
        assertTrue(String.join("\n", bad), bad.isEmpty());

        // Back: the connect screen, and the other way in
        device.pressBack();
        need("Connect to a server address", By.res("connect-server")).click();
        String address = wifiAddress();
        assertNotNull("the device's Wi-Fi address", address);
        bot = new StandInBot(InetAddress.getByName("0.0.0.0"), PORT);
        bot.lists.put("/threads", "[{\"sessionId\":\"" + StandInBot.MAIN + "\",\"title\":\"\",\"updatedAt\":" + System.currentTimeMillis() + ",\"running\":false,\"blank\":false}]");
        // typed as a keyboard types (UiObject2.setText does not reach NSH's inputs)
        need("the address field", By.res("address")).click();
        shell("input text http://" + address + ":" + PORT);
        need("the code field", By.res("code")).click();
        shell("input text 482913");
        Thread.sleep(1_000);
        need("Connect", By.res("connect")).click();
        if (!StandInBot.awaitChat(device, 40_000, TAG)) throw new AssertionError("the chat after connecting by address, the way left with the camera not allowed");
        shell("screencap -p " + SHOTS + "/android-pair-denied-then-connected.png");
    }

    /** The text's contrast with its background inside `r`: the commonest pixel is the background, the text the pixel
     *  furthest from it (WCAG relative luminance). */
    private double contrast(Rect r) {
        Bitmap shot = InstrumentationRegistry.getInstrumentation().getUiAutomation().takeScreenshot();
        Map<Integer, Integer> counts = new HashMap<>();
        for (int y = r.top; y < r.bottom; y++) for (int x = r.left; x < r.right; x++) counts.merge(shot.getPixel(x, y), 1, Integer::sum);
        int bg = Collections.max(counts.entrySet(), Map.Entry.comparingByValue()).getKey();
        double best = 1;
        for (int c : counts.keySet()) best = Math.max(best, ratio(c, bg));
        return best;
    }

    private static double ratio(int a, int b) {
        double la = luminance(a), lb = luminance(b);
        return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
    }

    private static double luminance(int c) {
        double[] v = {Color.red(c) / 255.0, Color.green(c) / 255.0, Color.blue(c) / 255.0};
        for (int i = 0; i < 3; i++) v[i] = v[i] <= 0.03928 ? v[i] / 12.92 : Math.pow((v[i] + 0.055) / 1.055, 2.4);
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
    }

    private UiObject2 need(String what, androidx.test.uiautomator.BySelector selector) {
        UiObject2 o = device.wait(Until.findObject(selector), 30_000);
        assertNotNull(what, o);
        return o;
    }

    private static String wifiAddress() throws Exception {
        List<String> found = new ArrayList<>();
        for (NetworkInterface i : Collections.list(NetworkInterface.getNetworkInterfaces())) {
            if (!i.getName().startsWith("wlan") || !i.isUp()) continue;
            for (InetAddress a : Collections.list(i.getInetAddresses())) if (a instanceof Inet4Address) found.add(a.getHostAddress());
        }
        if (found.size() > 1) throw new AssertionError("one Wi-Fi address to pair at, the device has " + found);
        return found.isEmpty() ? null : found.get(0);
    }

    private void relaunch() throws InterruptedException {
        if (scenario != null) { Thread.sleep(3_000); scenario.close(); }
        scenario = ActivityScenario.launch(new Intent(ApplicationProvider.getApplicationContext(), MainActivity.class));
    }

    private String shell(String command) {
        try (ParcelFileDescriptor out = InstrumentationRegistry.getInstrumentation().getUiAutomation().executeShellCommand(command);
             InputStream in = new FileInputStream(out.getFileDescriptor())) {
            return new String(in.readAllBytes());
        } catch (IOException e) {
            throw new RuntimeException(e);
        }
    }
}
