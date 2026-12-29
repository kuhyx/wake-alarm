import android.content.AttributionSource;
import android.content.Context;
import android.content.ContextWrapper;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.hardware.Sensor;
import android.hardware.display.VirtualDisplay;
import android.hardware.display.VirtualDisplayConfig;
import android.media.Image;
import android.media.ImageReader;
import android.os.Looper;
import android.os.Process;
import java.io.FileOutputStream;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.Scanner;
import java.util.concurrent.Executor;

/**
 * Walks for the app on an emulator, which has no step sensor of its own.
 *
 * <p>Runs under app_process as the shell user. It makes a virtual device with
 * a step detector and a display; an app on that display gets the detector from
 * the real SensorService, so nothing in the app is faked. The calls are
 * reflective because VirtualDeviceManager is a system API.
 *
 * <p>Usage: VirtualWalker ASSOCIATION_ID. Prints "DISPLAY n", then obeys one
 * word per line on stdin and answers "DONE word result": a number sends that
 * many steps, "button" finds the row of the walk button (-1: none), and
 * "shot" saves the display to /data/local/tmp/walk.png. It ends with its stdin.
 */
public final class VirtualWalker {
    private static final String VIRTUAL = "android.companion.virtual.";
    private static final String SHELL = "com.android.shell";
    private static final int WIDTH = 1080;
    private static final int HEIGHT = 2400;
    private static final int DPI = 420;
    /** PUBLIC, OWN_CONTENT_ONLY and TRUSTED, so other apps may show there. */
    private static final int FLAGS = 1 | 1 << 3 | 1 << 10;
    private static final long STEP_GAP_MS = 10;
    private static final int FRAME_TRIES = 50;
    /** A column that crosses the full-width buttons and no icon. */
    private static final int BUTTON_X = 140;
    private static final int BUTTON_MIN_HEIGHT = 60;

    public static void main(String[] args) throws Exception {
        Looper.prepareMainLooper();
        Class<?> threadClass = Class.forName("android.app.ActivityThread");
        Object thread = threadClass.getMethod("systemMain").invoke(null);
        Context system =
                (Context) threadClass.getMethod("getSystemContext").invoke(thread);
        Context shell = shellContext(system);

        Class<?> sensorBuilder =
                Class.forName(VIRTUAL + "sensor.VirtualSensorConfig$Builder");
        Object detector = sensorBuilder.getConstructor(int.class, String.class)
                .newInstance(Sensor.TYPE_STEP_DETECTOR, "Virtual walker");
        Object config = sensorBuilder.getMethod("build").invoke(detector);
        Class<?> paramsBuilder = Class.forName(VIRTUAL + "VirtualDeviceParams$Builder");
        Object params = paramsBuilder.getConstructor().newInstance();
        // POLICY_TYPE_SENSORS = 0, DEVICE_POLICY_CUSTOM = 1.
        paramsBuilder.getMethod("setDevicePolicy", int.class, int.class)
                .invoke(params, 0, 1);
        paramsBuilder.getMethod("addVirtualSensorConfig", config.getClass())
                .invoke(params, config);
        Class<?> callback = Class.forName(VIRTUAL + "sensor.VirtualSensorCallback");
        paramsBuilder.getMethod("setVirtualSensorCallback", Executor.class, callback)
                .invoke(params, (Executor) Runnable::run, listenerLog(callback));
        Object built = paramsBuilder.getMethod("build").invoke(params);

        Object manager = shell.getSystemService("virtualdevice");
        Object device = manager.getClass()
                .getMethod("createVirtualDevice", int.class, built.getClass())
                .invoke(manager, Integer.parseInt(args[0]), built);
        ImageReader reader =
                ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 3);
        VirtualDisplayConfig screen =
                new VirtualDisplayConfig.Builder("walker", WIDTH, HEIGHT, DPI)
                        .setFlags(FLAGS)
                        .setSurface(reader.getSurface())
                        .build();
        VirtualDisplay display = (VirtualDisplay) device.getClass()
                .getMethod("createVirtualDisplay", VirtualDisplayConfig.class,
                        Executor.class, VirtualDisplay.Callback.class)
                .invoke(device, screen, null, null);
        Object sensor = ((List<?>) device.getClass()
                .getMethod("getVirtualSensorList").invoke(device)).get(0);
        System.out.println("DISPLAY " + display.getDisplay().getDisplayId());
        new Thread(() -> obey(sensor, reader)).start();
        Looper.loop();
    }

    /**
     * The shell's context. A bare process has no Application, so this is its
     * own, and it would call itself "android", which uid 2000 may not.
     */
    private static Context shellContext(Context system) throws Exception {
        Context base = system.createPackageContext(SHELL, 0);
        Context own = new ContextWrapper(base) {
            @Override
            public Context getApplicationContext() {
                return this;
            }

            @Override
            public String getOpPackageName() {
                return SHELL;
            }

            @Override
            public AttributionSource getAttributionSource() {
                return new AttributionSource.Builder(Process.myUid())
                        .setPackageName(SHELL).build();
            }
        };
        Method outer =
                base.getClass().getDeclaredMethod("setOuterContext", Context.class);
        outer.setAccessible(true);
        outer.invoke(base, own);
        return own;
    }

    /** Prints when an app starts or stops listening to the step detector. */
    private static Object listenerLog(Class<?> callback) {
        return Proxy.newProxyInstance(
                callback.getClassLoader(), new Class<?>[] {callback},
                (self, method, args) -> {
                    switch (method.getName()) {
                        case "onConfigurationChanged":
                            System.out.println("LISTENING " + args[1]);
                            return null;
                        case "hashCode":
                            return System.identityHashCode(self);
                        case "equals":
                            return self == args[0];
                        default:
                            return method.getName();
                    }
                });
    }

    private static void obey(Object sensor, ImageReader reader) {
        try (Scanner words = new Scanner(System.in)) {
            while (words.hasNext()) {
                String word = words.next();
                int result = 0;
                if (word.equals("shot")) {
                    shoot(reader);
                } else if (word.equals("button")) {
                    result = walkButton(frame(reader));
                } else {
                    walk(sensor, Integer.parseInt(word));
                }
                System.out.println("DONE " + word + " " + result);
            }
            System.exit(0);
        } catch (Exception e) {
            e.printStackTrace();
            System.exit(1);
        }
    }

    private static void walk(Object sensor, int steps) throws Exception {
        Class<?> builder =
                Class.forName(VIRTUAL + "sensor.VirtualSensorEvent$Builder");
        for (int i = 0; i < steps; i++) {
            Object step = builder.getConstructor(float[].class)
                    .newInstance((Object) new float[] {1f});
            Object event = builder.getMethod("build").invoke(step);
            sensor.getClass().getMethod("sendEvent", event.getClass())
                    .invoke(sensor, event);
            Thread.sleep(STEP_GAP_MS);
        }
    }

    private static void shoot(ImageReader reader) throws Exception {
        try (FileOutputStream out = new FileOutputStream("/data/local/tmp/walk.png")) {
            frame(reader).compress(Bitmap.CompressFormat.PNG, 90, out);
        }
    }

    /** The newest frame; the session's clock draws one every second. */
    private static Bitmap frame(ImageReader reader) throws Exception {
        for (int i = 0; i < FRAME_TRIES; i++) {
            try (Image image = reader.acquireLatestImage()) {
                if (image != null) {
                    Image.Plane plane = image.getPlanes()[0];
                    Bitmap bitmap = Bitmap.createBitmap(
                            plane.getRowStride() / 4, HEIGHT, Bitmap.Config.ARGB_8888);
                    bitmap.copyPixelsFromBuffer(plane.getBuffer());
                    return bitmap;
                }
            }
            Thread.sleep(100);
        }
        throw new IllegalStateException("the display drew nothing for 5 s");
    }

    /**
     * The middle row of the second gold button from the top, or -1. Every leg
     * shows the code button, then the walk button; the desk adds a third.
     */
    private static int walkButton(Bitmap bitmap) {
        int found = 0;
        int top = -1;
        for (int y = 0; y < HEIGHT; y++) {
            boolean gold = isGold(bitmap.getPixel(BUTTON_X, y));
            if (gold && top < 0) top = y;
            if (!gold && top >= 0) {
                if (y - top >= BUTTON_MIN_HEIGHT && ++found == 2) return (top + y) / 2;
                top = -1;
            }
        }
        return -1;
    }

    private static boolean isGold(int color) {
        int green = Color.green(color);
        return Color.red(color) > 170 && green > 120 && green < 170
                && Color.blue(color) < 90;
    }
}
