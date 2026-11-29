package com.example.dairy

import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Own subclass so the manifest entry never clashes with a plugin's FileProvider. */
class PdfFileProvider : FileProvider()

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dairy/share")
            .setMethodCallHandler { call, result ->
                if (call.method != "sendFileToWhatsApp") return@setMethodCallHandler result.notImplemented()
                try {
                    val file = File(call.argument<String>("path")!!)
                    val uri = FileProvider.getUriForFile(this, "$packageName.pdfprovider", file)
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "application/pdf"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        call.argument<String>("text")?.let { putExtra(Intent.EXTRA_TEXT, it) }
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    val phone = call.argument<String>("phone").orEmpty()
                    for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
                        // "jid" opens the customer's chat directly; WhatsApp ignores it if the number is not on WhatsApp.
                        val direct = Intent(send).setPackage(pkg).apply {
                            if (phone.isNotEmpty()) putExtra("jid", "$phone@s.whatsapp.net")
                        }
                        if (direct.resolveActivity(packageManager) != null) {
                            startActivity(direct)
                            return@setMethodCallHandler result.success("whatsapp")
                        }
                    }
                    startActivity(Intent.createChooser(send, "Send milk card"))
                    result.success("chooser")
                } catch (e: Exception) {
                    result.error("SHARE_FAILED", e.message, null)
                }
            }
    }
}
