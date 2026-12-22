package io.github.oblivion97.pgbackupstudio

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** The few things the Dart side cannot do itself; see `Native` in lib/core/store.dart. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val secrets = Secrets(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pgbs/native").setMethodCallHandler { call, result ->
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
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native", e.message ?: e.javaClass.simpleName, null)
            }
        }
    }

    private fun share(name: String, mime: String, content: String) {
        val uri = SharedFiles.put(this, name, content)
        val send = Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri).putExtra(Intent.EXTRA_TITLE, name)
        send.clipData = android.content.ClipData.newRawUri(name, uri)
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        startActivity(Intent.createChooser(send, name).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    }
}
