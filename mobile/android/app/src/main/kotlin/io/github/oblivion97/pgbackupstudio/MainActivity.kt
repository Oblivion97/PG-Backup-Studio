package io.github.oblivion97.pgbackupstudio

import android.app.KeyguardManager
import android.content.Intent
import android.net.VpnService
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/** The few things the Dart side cannot do itself; see `Native` in lib/core/store.dart. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val secrets = Secrets(applicationContext)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "pgbs/tilt").setStreamHandler(tilt)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pgbs/native")
        Vpn.onDown = { why -> channel.invokeMethod("vpnDown", why) }
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "filesDir" -> result.success(filesDir.path)
                    "readSecret" -> result.success(secrets.read(call.argument<String>("key")!!))
                    "writeSecret" -> {
                        secrets.write(call.argument<String>("key")!!, call.argument<String>("value"))
                        result.success(null)
                    }
                    "share" -> {
                        share(call.argument<String>("name")!!, call.argument<String>("mime")!!, call.argument<String>("content")!!)
                        result.success(null)
                    }
                    "hasScreenLock" -> result.success(keyguard.isDeviceSecure)
                    "confirmOwner" -> confirmOwner(call.argument<String>("title")!!, result)
                    "hideScreen" -> {
                        if (call.argument<Boolean>("on")!!) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    "vpnPrepare" -> prepareVpn(result)
                    "vpnStart" -> Vpn.start(this, call.arguments<Map<String, Any?>>()!!) { note, error ->
                        if (error == null) result.success(note) else result.error("vpn", error, null)
                    }
                    "vpnStop" -> {
                        Vpn.stop()
                        result.success(null)
                    }
                    "vpnIdle" -> {
                        Vpn.idleMinutes = call.argument<Int>("minutes")!!
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native", e.message ?: e.javaClass.simpleName, null)
            }
        }
    }

    private val keyguard get() = getSystemService(KEYGUARD_SERVICE) as KeyguardManager
    private var asked: MethodChannel.Result? = null

    /** The phone's own question: fingerprint, face, PIN, pattern or password. */
    @Suppress("DEPRECATION") // Its successor needs Android 11; this works on every version the app supports.
    private fun confirmOwner(title: String, result: MethodChannel.Result) {
        val ask = keyguard.createConfirmDeviceCredentialIntent(title, null)
        check(ask != null) { "This phone has no screen lock." }
        check(asked == null) { "The phone is already asking." }
        startActivityForResult(ask, CONFIRM)
        asked = result
    }

    /** Android asks the user once whether this app may run a VPN. */
    private fun prepareVpn(result: MethodChannel.Result) {
        val ask = VpnService.prepare(this) ?: return result.success(true)
        check(asked == null) { "The phone is already asking." }
        startActivityForResult(ask, ALLOW_VPN)
        asked = result
    }

    private val tilt by lazy { Tilt(this) }

    override fun onResume() {
        super.onResume()
        tilt.watch(true)
    }

    override fun onPause() {
        tilt.watch(false)
        super.onPause()
    }

    override fun onStart() {
        super.onStart()
        Vpn.back(this)
    }

    override fun onStop() {
        Vpn.left(this)
        super.onStop()
    }

    /** Closed, not only turned or hidden: the VPN ends with the app. */
    override fun onDestroy() {
        if (isFinishing) Vpn.end("")
        Vpn.onDown = null
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != CONFIRM && requestCode != ALLOW_VPN) return super.onActivityResult(requestCode, resultCode, data)
        asked?.success(resultCode == RESULT_OK)
        asked = null
    }

    private companion object {
        const val CONFIRM = 71
        const val ALLOW_VPN = 72
    }

    private fun share(name: String, mime: String, content: String) {
        val uri = SharedFiles.put(this, name, content)
        val send = Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri).putExtra(Intent.EXTRA_TITLE, name)
        send.clipData = android.content.ClipData.newRawUri(name, uri)
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        startActivity(Intent.createChooser(send, name).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }
}
