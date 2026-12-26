// SPDX-License-Identifier: GPL-3.0-or-later
package org.aircombat.sim;

import android.app.Activity;
import android.content.res.AssetManager;
import android.graphics.Color;
import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.net.Uri;
import android.os.Bundle;
import android.util.Log;
import android.view.Gravity;
import android.view.Surface;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.ConsoleMessage;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.TextView;

import java.io.BufferedInputStream;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** WebGL renderer and local files only. Simulation is a native NDK library. */
public final class MainActivity extends Activity implements SensorEventListener {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String INDEX = "https://" + HOST + "/index.html";
    private static final String TAG = "AirCombat";
    static { System.loadLibrary("aircombat_host"); }
    private static native long openCore(String dataRoot);
    private static native String exchange(long handle, String data);
    private static native void destroyCore(long handle);
    private final ExecutorService loader = Executors.newSingleThreadExecutor();
    private final LocalBridge bridge = new LocalBridge();
    private volatile String latest = "";
    private volatile boolean listen, foreground;
    private final float[] rotation = new float[9], gravity = new float[3];
    private SensorManager sensors;
    private Sensor sensor;
    private WebView screen;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        immersive();
        TextView progress = new TextView(this);
        progress.setBackgroundColor(Color.rgb(14, 29, 41));
        progress.setTextColor(Color.rgb(181, 224, 246));
        progress.setTextSize(20);
        progress.setGravity(Gravity.CENTER);
        progress.setText("AirCombat");
        setContentView(progress);
        sensors = getSystemService(SensorManager.class);
        for (int type: new int[]{Sensor.TYPE_GAME_ROTATION_VECTOR, Sensor.TYPE_ROTATION_VECTOR,
                                Sensor.TYPE_GRAVITY, Sensor.TYPE_ACCELEROMETER}) {
            sensor = sensors.getDefaultSensor(type);
            if (sensor != null) break;
        }
        loader.execute(() -> {
            try {
                File dir = unpack();
                final long handle = openCore(dir.getAbsolutePath());
                if (handle == 0) throw new IOException("Invalid local simulator data");
                runOnUiThread(() -> {
                    if (isDestroyed() || isFinishing()) { destroyCore(handle); return; }
                    bridge.attach(handle);
                    showClient();
                });
            } catch (Exception e) {
                Log.e(TAG, "Initialization", e);
                runOnUiThread(() -> progress.setText("本地数据加载失败，请重新安装。"));
            }
        });
    }

    private void immersive() {
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController ctrl = getWindow().getInsetsController();
            if (ctrl != null) {
                ctrl.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                ctrl.hide(WindowInsets.Type.systemBars());
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN |
                View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY |
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION |
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
        }
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) immersive();
    }

    private File unpack() throws IOException {
        AssetManager assets = getAssets();
        File root = new File(getNoBackupFilesDir(), "sim");
        String revision;
        try (InputStream in = assets.open("revision")) {
            byte[] buffer = new byte[64];
            int n = in.read(buffer);
            revision = new String(buffer, 0, n, StandardCharsets.US_ASCII);
        }
        if (!revision.matches("[a-f0-9]{24}")) throw new IOException("Bad manifest");
        File completion = new File(root, revision+".complete");
        if (completion.isFile()) return root;
        if (!root.exists() && !root.mkdirs()) throw new IOException("Cannot create game data");
        for (File f: root.listFiles()) {
            if (f.getName().endsWith(".complete") && !f.delete()) throw new IOException("Incomplete update");
        }
        unpackDirectory(assets, "fdm", new File(root,"fdm"));
        unpackFile(assets, "web/strait.acd", new File(root, "terrain/strait.acd"));
        if (!completion.createNewFile()) throw new IOException("Unable to record installation");
        return root;
    }

    private static void unpackDirectory(AssetManager assets,String path,File dst) throws IOException {
        for (String name: assets.list(path)) {
            String filename = path+"/"+name;
            File target = new File(dst,name);
            if (name.endsWith(".xml")) unpackFile(assets,filename,target);
            else unpackDirectory(assets, filename, target);
        }
    }
    private static void unpackFile(AssetManager assets,String path,File dst) throws IOException {
        File parent = dst.getParentFile();
        if (!parent.isDirectory() && !parent.mkdirs()) throw new IOException("Storage unavailable");
        try (InputStream in=assets.open(path); FileOutputStream out=new FileOutputStream(dst)) {
            byte[] bytes = new byte[65536];
            for(int n;(n=in.read(bytes))!=-1;)out.write(bytes,0,n);
        }
    }

    private final class LocalBridge {
        private long pointer;
        synchronized void attach(long value) {pointer=value;}
        synchronized void close() {
            if (pointer != 0) destroyCore(pointer);
            pointer=0;
        }
        @JavascriptInterface public synchronized String request(String json) {
            if (pointer==0 || json==null || json.length()>65536)
                return "{\"ok\":false,\"error\":\"Invalid request\"}";
            return exchange(pointer,json);
        }
        @JavascriptInterface public String pose() { return latest; }
        @JavascriptInterface public boolean sensors(boolean active) {
            if (sensor==null) return false;
            listen=active;
            runOnUiThread(MainActivity.this::updateSensors);
            return true;
        }
    }
    private void updateSensors(){
        sensors.unregisterListener(this);
        latest="";
        if (foreground && listen && sensor!=null)
            sensors.registerListener(this,sensor,SensorManager.SENSOR_DELAY_GAME);
    }
    @Override public void onSensorChanged(SensorEvent event) {
        final int type=event.sensor.getType();
        float x,y,z;
        if(type==Sensor.TYPE_ROTATION_VECTOR || type==Sensor.TYPE_GAME_ROTATION_VECTOR) {
            SensorManager.getRotationMatrixFromVector(rotation,event.values);
            x=rotation[6]; y=rotation[7]; z=rotation[8];
        } else {
            for(int i=0;i<3;++i) gravity[i]+=.18f*(event.values[i]-gravity[i]);
            x=gravity[0]; y=gravity[1]; z=gravity[2];
        }
        double right,top;
        switch(getWindowManager().getDefaultDisplay().getRotation()){
            case Surface.ROTATION_90: right=-y;top=x;break;
            case Surface.ROTATION_180: right=-x;top=-y;break;
            case Surface.ROTATION_270: right=y;top=-x;break;
            default:right=x;top=y;
        }
        if (Math.hypot(top,z)<.074)return;
        latest=event.timestamp/1000000L+","+Math.atan2(-right,Math.hypot(top,z))+","+Math.atan2(top,z);
    }
    @Override public void onAccuracyChanged(Sensor sensor,int accuracy){}

    private void showClient() {
        screen=new WebView(this);
        screen.setBackgroundColor(Color.rgb(12,24,35));
        WebSettings options=screen.getSettings();
        options.setJavaScriptEnabled(true);
        options.setDomStorageEnabled(true);
        options.setAllowFileAccess(false);
        options.setAllowContentAccess(false);
        options.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        options.setSupportMultipleWindows(false);
        options.setJavaScriptCanOpenWindowsAutomatically(false);
        screen.addJavascriptInterface(bridge,"AirCombatNative");
        screen.setWebChromeClient(new WebChromeClient(){
            @Override public boolean onConsoleMessage(ConsoleMessage line) {
                if(line.messageLevel()==ConsoleMessage.MessageLevel.ERROR)
                    Log.e(TAG,line.lineNumber()+" "+line.message());
                return true;
            }
        });
        screen.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request){
                return !INDEX.equals(request.getUrl().toString());
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req){
                Uri u=req.getUrl();
                String path=u.getPath();
                if(HOST.equals(u.getHost()) && "https".equals(u.getScheme()) && path!=null &&
                   path.matches("/[a-zA-Z0-9_./-]+") && !path.contains("..") && !path.contains("//")) {
                    String mime=path.endsWith(".html")?"text/html":path.endsWith(".mjs")?"text/javascript":
                         path.endsWith(".css")?"text/css":path.endsWith(".svg")?"image/svg+xml":
                         path.endsWith(".webp")?"image/webp":path.endsWith(".ogg")?"audio/ogg":
                         path.endsWith(".json")?"application/json":"application/octet-stream";
                    try {
                        InputStream stream = new BufferedInputStream(getAssets().open("web"+path));
                        Map<String,String> headers=new HashMap<>();
                        headers.put("X-Content-Type-Options","nosniff");
                        headers.put("Content-Security-Policy","default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' blob: data:; media-src 'self' blob:; connect-src 'self' wss:; frame-src 'none'; object-src 'none'; base-uri 'none'");
                        return new WebResourceResponse(mime,mime.startsWith("text/")?"UTF-8":null,200,"OK",headers,stream);
                    } catch(IOException ignored) {}
                }
                return new WebResourceResponse("text/plain","UTF-8",404,"Not found",
                    Collections.emptyMap(),new ByteArrayInputStream(new byte[0]));
            }
        });
        setContentView(screen);
        screen.loadUrl(INDEX);
        immersive();
    }

    @Override public void onBackPressed() {
        if (screen!=null)screen.evaluateJavascript("window.dispatchEvent(new Event('aircombat-back'))",null);
        else super.onBackPressed();
    }
    @Override protected void onResume() {
        super.onResume();foreground=true;
        if(screen!=null)screen.onResume();
        updateSensors();immersive();
    }
    @Override protected void onPause() {
        foreground=false;updateSensors();
        if(screen!=null) {
            screen.evaluateJavascript("window.dispatchEvent(new Event('aircombat-pause'))",null);
            screen.onPause();
        }
        super.onPause();
    }
    @Override protected void onDestroy(){
        loader.shutdown();
        if(screen!=null) {
            screen.removeJavascriptInterface("AirCombatNative");
            screen.destroy();screen=null;
        }
        bridge.close();
        super.onDestroy();
    }
}
