package app.auraaq

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import java.io.File
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

// local_auth (biometric app lock) needs a FragmentActivity on Android; audio_service (lock-screen controls for
// "Listen") needs its own variant of it so both can share the app's engine.
import com.ryanheise.audioservice.AudioServiceFragmentActivity

class MainActivity : AudioServiceFragmentActivity() {
    // "Open with Auraaq" / "Share to Auraaq": a PDF handed over by another app, copied into the cache for Dart to add.
    private var pendingPdf: String? = null
    private var openChannel: MethodChannel? = null
    private var backups: BackupFolder? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        takePdf(intent)?.let { pendingPdf = it }
        MasjidQuiet.opened(applicationContext)
        // not when opened again from the recent apps, which hands over the old answer
        if (savedInstanceState == null && intent?.action == Safar.OVER && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) Safar.over(applicationContext)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        val path = takePdf(intent)
        if (intent.action == Safar.OVER) Safar.over(applicationContext)
        super.onNewIntent(intent)
        if (path != null) {
            val ch = openChannel
            if (ch != null) ch.invokeMethod("opened", path) else pendingPdf = path
        }
    }

    /** If [intent] hands over a PDF, copies it into the cache, removes it from the intent (so Flutter does not read
     *  its address as a page of the app) and returns the copy's path. */
    private fun takePdf(intent: Intent?): String? {
        if (intent == null) return null
        val uri: Uri? = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data?.takeIf { it.scheme == "content" || it.scheme == "file" }
            Intent.ACTION_SEND -> if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else @Suppress("DEPRECATION") (intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri)
            else -> null
        }
        if (uri == null) return null
        val type = intent.type ?: contentResolver.getType(uri) ?: ""
        if (type != "application/pdf" && !(uri.lastPathSegment ?: "").endsWith(".pdf", ignoreCase = true)) return null
        return try {
            var name = "document.pdf"
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
            }
            name = name.replace(Regex("[^A-Za-z0-9 ._()-]"), "_").ifBlank { "document.pdf" }
            if (!name.endsWith(".pdf", ignoreCase = true)) name += ".pdf"
            val dir = File(cacheDir, "opened").apply { mkdirs() }
            val out = File(dir, name)
            contentResolver.openInputStream(uri)?.use { input -> out.outputStream().use { input.copyTo(it) } } ?: return null
            intent.data = null
            intent.removeExtra(Intent.EXTRA_STREAM)
            out.absolutePath
        } catch (e: Exception) {
            null
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == BackupFolder.PICK) backups?.onResult(resultCode, data)
        else @Suppress("DEPRECATION") super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        openChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/open").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "initial") {
                    result.success(pendingPdf)
                    pendingPdf = null
                } else {
                    result.notImplemented()
                }
            }
        }
        // The vault: no screenshots, and nothing to see among the recent apps.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/secure").setMethodCallHandler { call, result ->
            if (call.method == "set") {
                if (call.arguments == true) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        // The weekly backup's folder.
        backups = BackupFolder(this).also { b -> MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/backup").setMethodCallHandler(b::onCall) }
        // The Qibla's compass.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/compass").setStreamHandler(CompassStream(this))
        // New versions of the app (Home, "Update available").
        val updater = AppUpdater(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "installed" -> result.success(updater.installed())
                    "install" -> result.success(updater.install(call.arguments as String))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("update", e.message, null)
            }
        }
        // "Quiet at the masjid".
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/masjid").setMethodCallHandler { call, result ->
            fun id() = call.argument<String>("id")!!
            fun done(problem: String?) = result.success(MasjidQuiet.state(this) + ("problem" to problem))
            try {
                when (call.method) {
                    "state" -> done(null)
                    "refresh" -> { MasjidQuiet.register(this); MasjidQuiet.renew(this); done(null) }
                    "configure" -> {
                        MasjidQuiet.configure(this, call.argument<Boolean>("enabled")!!, call.argument<Boolean>("silent")!!)
                        done(null)
                    }
                    "hush" -> { MasjidQuiet.hush(this, atOnce = true); done(null) }
                    "windows" -> { MasjidQuiet.setWindows(this, call.argument<String>("windows") ?: "[]"); done(null) }
                    "home" -> { MasjidQuiet.setHome(this, call.argument<String>("place") ?: ""); done(null) }
                    "try" -> MasjidQuiet.tryIt(this) { done(it) }
                    "where" -> MasjidQuiet.where(this) { done(it) }
                    "clearVisits" -> { MasjidQuiet.clearVisits(this); done(null) }
                    "find" -> MasjidQuiet.find(this) { done(it) }
                    "addHere" -> MasjidQuiet.addHere(this, call.argument<String>("name") ?: "") { done(it) }
                    "off" -> { MasjidQuiet.setOff(this, id(), call.argument<Boolean>("off")!!); done(null) }
                    "ask" -> { MasjidQuiet.setAsk(this, call.argument<Boolean>("on")!!); done(null) }
                    "addAll" -> { MasjidQuiet.addAll(this, call.argument<String>("list") ?: "[]"); done(null) }
                    "rename" -> { MasjidQuiet.rename(this, id(), call.argument<String>("name") ?: ""); done(null) }
                    "remove" -> { MasjidQuiet.remove(this, id()); done(null) }
                    // the answers arrive when the app is in front again: the page then asks for "state"
                    "askFine" -> {
                        requestPermissions(arrayOf(android.Manifest.permission.ACCESS_FINE_LOCATION, android.Manifest.permission.ACCESS_COARSE_LOCATION), 7301)
                        done(null)
                    }
                    "askBackground" -> {
                        if (Build.VERSION.SDK_INT >= 29) requestPermissions(arrayOf(android.Manifest.permission.ACCESS_BACKGROUND_LOCATION), 7302)
                        done(null)
                    }
                    "askPolicy" -> { open(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)); done(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("masjid", e.message, null)
            }
        }
        // The last "Did you pray?" and the ayat when there is no answer.
        val voice = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/voice")
        PrayerVoice.heard = { voice.invokeMethod("answered", null) }
        voice.setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    PrayerVoice.set(this, call.arguments as? String ?: "{}")
                    result.success(PrayerVoice.ready(this))
                }
                "try" -> result.success(PrayerVoice.tryIt(this, call.argument<String>("prayer")!!, call.argument<String>("title")!!))
                "stop" -> { PrayerVoice.stop(this); result.success(null) }
                else -> result.notImplemented()
            }
        }
        // Dhikr through the day.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/dhikr").setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> { Dhikr.set(applicationContext, call.arguments as? String ?: "{}"); result.success(null) }
                "try" -> result.success(Dhikr.tryIt(applicationContext))
                else -> result.notImplemented()
            }
        }
        // The always-on screen.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/safar").setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    Safar.set(applicationContext, call.argument<Boolean>("on") ?: false, call.argument<String>("home") ?: "", call.argument<String>("placed") ?: "")
                    result.success(null)
                }
                "news" -> Safar.look(applicationContext) { result.success(Safar.state(applicationContext)) }
                "allow" -> {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/watch").setMethodCallHandler { call, result ->
            when (call.method) {
                "installed" -> result.success(WatchApps.installed(this, call.arguments<List<String>>().orEmpty()))
                "open" -> result.success(WatchApps.open(this, call.arguments<String>().orEmpty()))
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/always").setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> { AlwaysOn.start(this); result.success(AlwaysOn.state(this)) }
                "configure" -> {
                    fun on(k: String) = call.argument<Boolean>(k) ?: false
                    AlwaysOn.configure(this, on("enabled"), on("charging"), on("night"), on("weather"))
                    result.success(AlwaysOn.state(this))
                }
                "allow" -> {
                    try {
                        startActivity(android.content.Intent(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:$packageName")))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "try" -> { startActivity(AlwaysOn.page(this, "try")); result.success(null) }
                else -> result.notImplemented()
            }
        }
        // Prayer alarms: phones that "optimise" an app's battery may hold its alarms back.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "auraaq/battery").setMethodCallHandler { call, result ->
            when (call.method) {
                "isUnrestricted" -> {
                    val pm = getSystemService(POWER_SERVICE) as PowerManager
                    result.success(Build.VERSION.SDK_INT < 23 || pm.isIgnoringBatteryOptimizations(packageName))
                }
                "askUnrestricted" -> {
                    result.success(
                        open(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))) ||
                            open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)),
                    )
                }
                "declination" -> {
                    val lat = call.argument<Double>("lat")
                    val lng = call.argument<Double>("lng")
                    if (lat == null || lng == null) result.success(null) else result.success(declination(lat, lng).toDouble())
                }
                "widget" -> {
                    PrayerWidget.save(this, call.argument<String>("data") ?: "{}")
                    result.success(true)
                }
                "widgetTicks" -> result.success(PrayerWidget.take(this))
                "openAppSettings" -> {
                    result.success(open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun declination(lat: Double, lng: Double): Float =
        android.hardware.GeomagneticField(lat.toFloat(), lng.toFloat(), 0f, System.currentTimeMillis()).declination

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (e: Exception) {
        false
    }
}
