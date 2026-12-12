package com.bitmsg.bitmsg

import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors

/**
 * Platform channel handler for `com.bitmsg/package_qr`:
 *   - `scanQrWithCamera` -> opens [QrScannerActivity] and returns raw scanned QR string.
 *   - `scanQrFromGallery` -> opens system image picker, runs ZXing offline QR decode.
 *   - `saveQrImageToGallery` -> saves generated QR PNG bytes into Pictures/BitmsgQR via MediaStore.
 */
class QrPackageChannelHandler(
    private val activity: FlutterActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL_NAME = "com.bitmsg/package_qr"
        private const val REQ_SCAN_CAMERA = 9401
        private const val REQ_PICK_IMAGE = 9402
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val executor = Executors.newSingleThreadExecutor()
    private var pendingScanResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scanQrWithCamera" -> launchCameraScanner(result)
            "scanQrFromGallery" -> launchGalleryPicker(result)
            "saveQrImageToGallery" -> handleSaveQrImage(call, result)
            else -> result.notImplemented()
        }
    }

    private fun launchCameraScanner(result: MethodChannel.Result) {
        if (pendingScanResult != null) {
            result.error("BUSY", "Another QR scan is already in progress.", null)
            return
        }
        pendingScanResult = result
        val intent = Intent(activity, QrScannerActivity::class.java)
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, REQ_SCAN_CAMERA)
    }

    private fun launchGalleryPicker(result: MethodChannel.Result) {
        if (pendingScanResult != null) {
            result.error("BUSY", "Another QR scan is already in progress.", null)
            return
        }
        pendingScanResult = result
        val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        @Suppress("DEPRECATION")
        activity.startActivityForResult(
            Intent.createChooser(intent, "Select Package QR Image"),
            REQ_PICK_IMAGE,
        )
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        val result = pendingScanResult ?: return false
        when (requestCode) {
            REQ_SCAN_CAMERA -> {
                pendingScanResult = null
                if (resultCode == Activity.RESULT_OK) {
                    result.success(data?.getStringExtra(QrScannerActivity.EXTRA_QR_RAW))
                } else {
                    result.success(null)
                }
                return true
            }
            REQ_PICK_IMAGE -> {
                pendingScanResult = null
                val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
                if (uri == null) {
                    result.success(null)
                } else {
                    decodeGalleryUri(uri, result)
                }
                return true
            }
        }
        return false
    }

    private fun decodeGalleryUri(uri: Uri, result: MethodChannel.Result) {
        executor.execute {
            try {
                val resolver = activity.applicationContext.contentResolver
                val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                resolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it, null, boundsOpts)
                }
                var sample = 1
                val maxSide = maxOf(boundsOpts.outWidth, boundsOpts.outHeight)
                while (maxSide / sample > 1600) {
                    sample *= 2
                }
                val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
                val bmp: Bitmap? = resolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it, null, decodeOpts)
                }
                if (bmp == null) {
                    activity.runOnUiThread {
                        result.error("DECODE_ERROR", "Could not read selected image.", null)
                    }
                    return@execute
                }
                val w = bmp.width
                val h = bmp.height
                val pixels = IntArray(w * h)
                bmp.getPixels(pixels, 0, w, 0, 0, w, h)
                bmp.recycle()

                val source = RGBLuminanceSource(w, h, pixels)
                val reader = MultiFormatReader().apply {
                    setHints(
                        mapOf(
                            DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE),
                            DecodeHintType.TRY_HARDER to true,
                        ),
                    )
                }
                val raw = runCatching {
                    reader.decodeWithState(BinaryBitmap(HybridBinarizer(source))).text
                }.getOrNull() ?: runCatching {
                    reader.decodeWithState(BinaryBitmap(HybridBinarizer(source.invert()))).text
                }.getOrNull()
                reader.reset()

                activity.runOnUiThread {
                    if (raw != null) {
                        result.success(raw)
                    } else {
                        result.error("NO_QR_FOUND", "No QR code detected in this image.", null)
                    }
                }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    result.error("SCAN_ERROR", e.message ?: "Failed to decode QR image.", null)
                }
            }
        }
    }

    private fun handleSaveQrImage(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("pngBytes")
        val filename = (call.argument<String>("filename") ?: "bitmsg_qr.png")
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
        if (bytes == null || bytes.isEmpty()) {
            result.error("INVALID_ARGS", "pngBytes is required.", null)
            return
        }

        executor.execute {
            try {
                val ctx = activity.applicationContext
                val savedLocation: String
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, filename)
                        put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                        put(
                            MediaStore.Images.Media.RELATIVE_PATH,
                            "${Environment.DIRECTORY_PICTURES}/BitmsgQR",
                        )
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = ctx.contentResolver.insert(
                        MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        values,
                    ) ?: throw IllegalStateException("MediaStore returned null URI.")

                    ctx.contentResolver.openOutputStream(uri)?.use { out ->
                        out.write(bytes)
                    } ?: throw IllegalStateException("Unable to open MediaStore output stream.")

                    values.clear()
                    values.put(MediaStore.Images.Media.IS_PENDING, 0)
                    ctx.contentResolver.update(uri, values, null, null)
                    savedLocation = "Pictures/BitmsgQR/$filename"
                } else {
                    val dir = File(
                        ctx.getExternalFilesDir(Environment.DIRECTORY_PICTURES),
                        "BitmsgQR",
                    )
                    if (!dir.exists()) dir.mkdirs()
                    val file = File(dir, filename)
                    FileOutputStream(file).use { it.write(bytes) }
                    savedLocation = file.absolutePath
                }

                activity.runOnUiThread { result.success(savedLocation) }
            } catch (e: Exception) {
                activity.runOnUiThread {
                    result.error("SAVE_ERROR", e.message ?: "Failed to save QR image.", null)
                }
            }
        }
    }

    fun dispose() {
        pendingScanResult?.success(null)
        pendingScanResult = null
        executor.shutdownNow()
        channel.setMethodCallHandler(null)
    }
}
