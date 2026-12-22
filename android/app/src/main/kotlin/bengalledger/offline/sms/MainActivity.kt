package bengalledger.offline.sms

import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.net.Uri
import android.os.Build
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.OutputStream
import java.security.MessageDigest

class MainActivity : FlutterFragmentActivity() {
    private val pdfChannelName = "bengalledger/pdf"
    private val securityChannelName = "bengalledger/security"
    private val proofChannelName = "bengalledger/proof"
    private val shareChannelName = "bengalledger/share"
    private val messagesChannelName = "bengalledger/messages"
    private val addEntryAction = "bengalledger.offline.sms.ACTION_ADD_ENTRY"

    private var pendingSharedText: String? = null
    private var pendingShortcut: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        handleIncomingIntent(intent)

        // M7: A4 PDF statement rendering with StaticLayout & bundled Anek Bangla font
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, pdfChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "renderPdfBytes") {
                    val lines = call.argument<List<String>>("lines") ?: emptyList()
                    val strong = (call.argument<List<Int>>("strong") ?: emptyList()).toSet()
                    val pageLabel = call.argument<String>("pageLabel") ?: "Page {page}"
                    val banglaDigits = call.argument<Boolean>("banglaDigits") ?: false
                    try {
                        // The file as bytes. Nothing is written to storage here:
                        // the app hands the bytes to the save dialog or the share sheet.
                        val out = ByteArrayOutputStream()
                        renderA4Pdf(out, lines, strong, pageLabel, banglaDigits)
                        result.success(out.toByteArray())
                    } catch (e: Exception) {
                        result.error("PDF_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // M8: FLAG_SECURE while locked or amounts hidden
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "setSecure") {
                    val secure = call.argument<Boolean>("secure") ?: false
                    runOnUiThread {
                        if (secure) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }

        // M18: Proof channel (own package permissions, versionName, signing cert SHA-256)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, proofChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "getProof") {
                    try {
                        result.success(collectPackageProof())
                    } catch (e: Exception) {
                        result.error("PROOF_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        // M14: Incoming text/plain share & shortcut action
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, shareChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeSharedText" -> {
                        val txt = pendingSharedText
                        pendingSharedText = null
                        result.success(txt)
                    }
                    "consumeShortcut" -> {
                        val sc = pendingShortcut
                        pendingShortcut = null
                        result.success(sc)
                    }
                    else -> result.notImplemented()
                }
            }

        // Screen 12: the phone's own messages app, with a text ready. The
        // user picks the contact and sends it. This needs no permission.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, messagesChannelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "compose") {
                    val body = call.argument<String>("body") ?: ""
                    val number = call.argument<String>("number") ?: ""
                    result.success(openMessagesApp(body, number))
                } else {
                    result.notImplemented()
                }
            }
    }

    /** False when the phone has no app that writes a message. */
    private fun openMessagesApp(body: String, number: String): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + Uri.encode(number)))
            intent.putExtra("sms_body", body)
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        if (Intent.ACTION_SEND == intent.action && "text/plain" == intent.type) {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)
            if (!shared.isNullOrBlank()) {
                pendingSharedText = shared
            }
        }
        // The static shortcut in res/xml/shortcuts.xml opens the app with
        // this action and no extras.
        if (addEntryAction == intent.action) {
            pendingShortcut = "add_entry"
        }
        val shortcut = intent.getStringExtra("shortcut_action")
        if (!shortcut.isNullOrBlank()) {
            pendingShortcut = shortcut
        }
    }

    /**
     * Draws the statement on A4 pages. A tab in a line splits it into a left
     * part and a part set against the right edge, so a name and its amount sit
     * in two columns. The lines numbered in [strong] use the heavier weight.
     */
    private fun renderA4Pdf(
        out: OutputStream,
        lines: List<String>,
        strong: Set<Int>,
        pageLabel: String,
        banglaDigits: Boolean,
    ) {
        val pageWidth = 595
        val pageHeight = 842
        val margin = 40
        val contentWidth = pageWidth - margin * 2
        val footerSpace = 36

        val typeface = try {
            val assetPath = "flutter_assets/assets/fonts/AnekBangla-Regular.ttf"
            Typeface.createFromAsset(assets, assetPath)
        } catch (_: Exception) {
            Typeface.SANS_SERIF
        }

        val mediumTypeface = try {
            Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/AnekBangla-Medium.ttf")
        } catch (_: Exception) {
            typeface
        }

        val textPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#0A0A0A")
            textSize = 11f
            this.typeface = typeface
        }
        val columnGap = 12

        fun pageText(number: Int): String {
            var digits = number.toString()
            if (banglaDigits) {
                digits = digits.map { c -> if (c in '0'..'9') (c - '0' + 0x09E6).toChar() else c }.joinToString("")
            }
            return pageLabel.replace("{page}", digits)
        }
        val footerPaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#69716E")
            textSize = 9f
            this.typeface = typeface
        }

        val pdf = PdfDocument()
        var pageNumber = 1
        var page = pdf.startPage(PdfDocument.PageInfo.Builder(pageWidth, pageHeight, pageNumber).create())
        var canvas = page.canvas
        var y = margin.toFloat()

        for ((idx, line) in lines.withIndex()) {
            textPaint.textSize = if (idx == 0) 16f else 10.5f
            textPaint.typeface = if (idx == 0 || idx in strong) mediumTypeface else typeface

            val tab = line.indexOf('\t')
            val left = if (tab >= 0) line.substring(0, tab) else line
            val right = if (tab >= 0) line.substring(tab + 1) else ""

            // The right part keeps its own width. The left part wraps in the rest.
            val rightWidth = if (right.isEmpty()) 0 else
                minOf(Math.ceil(textPaint.measureText(right).toDouble()).toInt(), contentWidth / 2)
            val leftWidth = if (right.isEmpty()) contentWidth else contentWidth - rightWidth - columnGap

            val layout = StaticLayout.Builder
                .obtain(left, 0, left.length, textPaint, leftWidth)
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setLineSpacing(2f, 1f)
                .build()
            val rightLayout = if (right.isEmpty()) null else StaticLayout.Builder
                .obtain(right, 0, right.length, textPaint, contentWidth)
                .setAlignment(Layout.Alignment.ALIGN_OPPOSITE)
                .setLineSpacing(2f, 1f)
                .build()
            val lineHeight = maxOf(layout.height, rightLayout?.height ?: 0)

            if (y + lineHeight > pageHeight - margin - footerSpace) {
                canvas.drawText(pageText(pageNumber), margin.toFloat(), (pageHeight - 20).toFloat(), footerPaint)
                pdf.finishPage(page)
                pageNumber++
                page = pdf.startPage(PdfDocument.PageInfo.Builder(pageWidth, pageHeight, pageNumber).create())
                canvas = page.canvas
                y = margin.toFloat()
            }

            canvas.save()
            canvas.translate(margin.toFloat(), y)
            layout.draw(canvas)
            rightLayout?.draw(canvas)
            canvas.restore()
            y += lineHeight + 5f
        }

        canvas.drawText(pageText(pageNumber), margin.toFloat(), (pageHeight - 20).toFloat(), footerPaint)
        pdf.finishPage(page)

        pdf.writeTo(out)
        pdf.close()
    }

    @Suppress("DEPRECATION")
    private fun collectPackageProof(): Map<String, Any> {
        val pm = packageManager
        val pkgName = packageName
        val permInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageInfo(pkgName, PackageManager.PackageInfoFlags.of(PackageManager.GET_PERMISSIONS.toLong()))
        } else {
            pm.getPackageInfo(pkgName, PackageManager.GET_PERMISSIONS)
        }
        val perms = permInfo.requestedPermissions?.toList() ?: emptyList()
        val versionName = permInfo.versionName ?: "unknown"

        var certSha256 = ""
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val sigInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(pkgName, PackageManager.PackageInfoFlags.of(PackageManager.GET_SIGNING_CERTIFICATES.toLong()))
            } else {
                pm.getPackageInfo(pkgName, PackageManager.GET_SIGNING_CERTIFICATES)
            }
            val signers = sigInfo.signingInfo?.apkContentsSigners
            if (signers != null && signers.isNotEmpty()) {
                val digest = MessageDigest.getInstance("SHA-256").digest(signers[0].toByteArray())
                certSha256 = digest.joinToString(":") { "%02X".format(it) }
            }
        }

        return mapOf(
            "requestedPermissions" to perms,
            "versionName" to versionName,
            "signingSha256" to certSha256,
        )
    }
}
