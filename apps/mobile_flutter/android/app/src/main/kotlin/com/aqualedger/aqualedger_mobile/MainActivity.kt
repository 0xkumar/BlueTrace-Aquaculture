package com.aqualedger.aqualedger_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bluetrace/cultivation_blogs")
            .setMethodCallHandler { call, result ->
                if (call.method != "shareArticle") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val title = call.argument<String>("title")
                val text = call.argument<String>("text")
                if (title.isNullOrBlank() || text.isNullOrBlank()) {
                    result.error("invalid_article", "Article title and text are required.", null)
                    return@setMethodCallHandler
                }
                val share = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_SUBJECT, title)
                    putExtra(Intent.EXTRA_TEXT, text)
                }
                try {
                    startActivity(Intent.createChooser(share, "Share article"))
                    result.success(null)
                } catch (error: ActivityNotFoundException) {
                    result.error("sharing_unavailable", "No sharing app is available.", null)
                } catch (error: SecurityException) {
                    result.error("sharing_unavailable", "Could not open sharing.", null)
                }
            }
    }
}
