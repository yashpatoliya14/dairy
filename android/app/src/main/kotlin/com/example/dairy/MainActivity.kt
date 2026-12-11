package com.example.dairy

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Own subclass so the manifest entry never clashes with a plugin's FileProvider. */
class PdfFileProvider : FileProvider()

/** WhatsApp, then WhatsApp Business (both are listed under <queries> in the manifest). */
private val WHATSAPPS = listOf("com.whatsapp", "com.whatsapp.w4b")

class MainActivity : FlutterActivity() {
    private fun installed(pkg: String) = try {
        packageManager.getPackageInfo(pkg, 0)
        true
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** The app the user chose first, then the other one. */
    private fun whatsAppsFirst(preferred: String?) =
        if (preferred != null && preferred in WHATSAPPS) listOf(preferred) + (WHATSAPPS - preferred) else WHATSAPPS

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dairy/share")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "whatsappApps" -> result.success(WHATSAPPS.filter { installed(it) })
                    "openWhatsAppText" -> try {
                        val phone = call.argument<String>("phone").orEmpty()
                        val text = Uri.encode(call.argument<String>("text").orEmpty())
                        // Both WhatsApp and WhatsApp Business open this link to the customer's chat.
                        val view = Intent(Intent.ACTION_VIEW, Uri.parse("https://api.whatsapp.com/send?phone=$phone&text=$text"))
                            .setPackage(call.argument<String>("package"))
                        startActivity(view)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("OPEN_FAILED", e.message, null)
                    }
                    "sendFileToWhatsApp" -> try {
                        val file = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(this, "$packageName.pdfprovider", file)
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "application/pdf"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            call.argument<String>("text")?.let { putExtra(Intent.EXTRA_TEXT, it) }
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        val phone = call.argument<String>("phone").orEmpty()
                        var sent = false
                        for (pkg in whatsAppsFirst(call.argument<String>("package"))) {
                            // "jid" opens the customer's chat directly; WhatsApp ignores it if the number is not on WhatsApp.
                            val direct = Intent(send).setPackage(pkg).apply {
                                if (phone.isNotEmpty()) putExtra("jid", "$phone@s.whatsapp.net")
                            }
                            if (direct.resolveActivity(packageManager) != null) {
                                startActivity(direct)
                                sent = true
                                break
                            }
                        }
                        if (sent) {
                            result.success("whatsapp")
                        } else {
                            startActivity(Intent.createChooser(send, "Send milk card"))
                            result.success("chooser")
                        }
                    } catch (e: Exception) {
                        result.error("SHARE_FAILED", e.message, null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
