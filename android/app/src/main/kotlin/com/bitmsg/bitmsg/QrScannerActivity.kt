package com.bitmsg.bitmsg

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.Gravity
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Full-screen offline CameraX + ZXing QR code scanner for relief package QR codes.
 * Requires zero internet or external Play Services model downloads.
 */
class QrScannerActivity : ComponentActivity() {

    companion object {
        const val EXTRA_QR_RAW = "qrRaw"
    }

    private lateinit var previewView: PreviewView
    private lateinit var torchBtn: TextView
    private val cameraExecutor = Executors.newSingleThreadExecutor()
    private val decodedOnce = AtomicBoolean(false)
    private var boundCamera: Camera? = null
    private var torchEnabled = false

    private val cameraPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) { granted ->
        if (granted) {
            startCamera()
        } else {
            Toast.makeText(
                this,
                "Camera permission denied. You can still pick a QR image from Gallery.",
                Toast.LENGTH_LONG,
            ).show()
        }
    }

    private val galleryPickerLauncher = registerForActivityResult(
        ActivityResultContracts.GetContent(),
    ) { uri: Uri? ->
        if (uri != null) {
            decodeQrFromUri(uri)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(buildContentView())

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            startCamera()
        } else {
            cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
        }
    }

    private fun buildContentView(): FrameLayout {
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
        }

        previewView = PreviewView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        }
        root.addView(previewView)

        // Centered target reticle box
        val reticleSize = dp(240)
        val reticle = FrameLayout(this).apply {
            layoutParams = FrameLayout.LayoutParams(reticleSize, reticleSize, Gravity.CENTER)
            background = GradientDrawable().apply {
                setColor(Color.TRANSPARENT)
                setStroke(dp(3), Color.parseColor("#38BDF8"))
                cornerRadius = dp(20).toFloat()
            }
        }
        root.addView(reticle)

        // Top overlay header
        val topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(42), dp(16), dp(12))
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            )
        }

        val backBtn = makePillButton("Close", Color.parseColor("#CC1E293B")) {
            setResult(Activity.RESULT_CANCELED)
            finish()
        }
        topBar.addView(backBtn)

        val title = TextView(this).apply {
            text = "Scan Package QR"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        }
        topBar.addView(title)

        torchBtn = makePillButton("Flash", Color.parseColor("#CC1E293B")) {
            toggleTorch()
        }
        topBar.addView(torchBtn)
        root.addView(topBar)

        // Bottom guidance & Gallery QR import button
        val bottomPanel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), dp(16), dp(20), dp(36))
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }

        val hint = TextView(this).apply {
            text = "Point at any bitmsg QR image to verify or auto-add package offline"
            setTextColor(Color.parseColor("#E2E8F0"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            gravity = Gravity.CENTER
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#AA0F172A"))
                cornerRadius = dp(24).toFloat()
            }
        }
        bottomPanel.addView(hint)

        val gallerySpacer = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply {
            topMargin = dp(12)
        }
        val galleryBtn = makePillButton(
            "Pick QR Image from Gallery",
            Color.parseColor("#047857"),
        ) {
            galleryPickerLauncher.launch("image/*")
        }
        galleryBtn.layoutParams = gallerySpacer
        bottomPanel.addView(galleryBtn)

        root.addView(bottomPanel)
        return root
    }

    private fun makePillButton(
        label: String,
        bgColor: Int,
        onClick: () -> Unit,
    ): TextView {
        return TextView(this).apply {
            text = label
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setPadding(dp(16), dp(10), dp(16), dp(10))
            background = GradientDrawable().apply {
                setColor(bgColor)
                setStroke(dp(1), Color.parseColor("#55FFFFFF"))
                cornerRadius = dp(40).toFloat()
            }
            setOnClickListener { onClick() }
        }
    }

    private fun dp(value: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics,
        ).toInt()
    }

    private fun toggleTorch() {
        val cam = boundCamera ?: return
        if (!cam.cameraInfo.hasFlashUnit()) {
            Toast.makeText(this, "No camera flash available.", Toast.LENGTH_SHORT).show()
            return
        }
        torchEnabled = !torchEnabled
        cam.cameraControl.enableTorch(torchEnabled)
        torchBtn.text = if (torchEnabled) "Flash On" else "Flash"
    }

    private fun startCamera() {
        val cameraProviderFuture = ProcessCameraProvider.getInstance(this)
        cameraProviderFuture.addListener({
            val cameraProvider = cameraProviderFuture.get()
            val preview = Preview.Builder().build().also {
                it.surfaceProvider = previewView.surfaceProvider
            }

            val reader = createQrReader()
            val analysis = ImageAnalysis.Builder()
                .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                .build()
                .also { imageAnalysis ->
                    imageAnalysis.setAnalyzer(cameraExecutor) { imageProxy ->
                        processImageProxy(imageProxy, reader)
                    }
                }

            try {
                cameraProvider.unbindAll()
                boundCamera = cameraProvider.bindToLifecycle(
                    this,
                    CameraSelector.DEFAULT_BACK_CAMERA,
                    preview,
                    analysis,
                )
            } catch (e: Exception) {
                Toast.makeText(
                    this,
                    "Unable to start camera: ${e.message}",
                    Toast.LENGTH_LONG,
                ).show()
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun createQrReader(): MultiFormatReader {
        return MultiFormatReader().apply {
            setHints(
                mapOf(
                    DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE),
                    DecodeHintType.TRY_HARDER to true,
                ),
            )
        }
    }

    private fun processImageProxy(imageProxy: ImageProxy, reader: MultiFormatReader) {
        try {
            if (decodedOnce.get()) return
            val yPlane = imageProxy.planes.firstOrNull() ?: return
            val buffer = yPlane.buffer
            val rowStride = yPlane.rowStride
            val width = imageProxy.width
            val height = imageProxy.height
            val requiredSize = maxOf(buffer.remaining(), rowStride * height)
            val data = ByteArray(requiredSize)
            buffer.get(data, 0, buffer.remaining())

            val source = PlanarYUVLuminanceSource(
                data,
                rowStride,
                height,
                0,
                0,
                width,
                height,
                false,
            )

            val raw = tryDecodeSource(reader, source)
            if (raw != null && decodedOnce.compareAndSet(false, true)) {
                runOnUiThread { deliverResult(raw) }
            }
        } catch (_: Exception) {
            // Ignore single-frame decode errors and continue scanning
        } finally {
            imageProxy.close()
        }
    }

    private fun decodeQrFromUri(uri: Uri) {
        cameraExecutor.execute {
            try {
                val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                contentResolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it, null, boundsOpts)
                }
                var sample = 1
                val maxSide = maxOf(boundsOpts.outWidth, boundsOpts.outHeight)
                while (maxSide / sample > 1600) {
                    sample *= 2
                }
                val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sample }
                val bmp: Bitmap? = contentResolver.openInputStream(uri)?.use {
                    BitmapFactory.decodeStream(it, null, decodeOpts)
                }
                if (bmp == null) {
                    runOnUiThread {
                        Toast.makeText(this, "Could not open image.", Toast.LENGTH_SHORT).show()
                    }
                    return@execute
                }
                val w = bmp.width
                val h = bmp.height
                val pixels = IntArray(w * h)
                bmp.getPixels(pixels, 0, w, 0, 0, w, h)
                bmp.recycle()

                val source = RGBLuminanceSource(w, h, pixels)
                val reader = createQrReader()
                val raw = tryDecodeSource(reader, source)
                if (raw != null && decodedOnce.compareAndSet(false, true)) {
                    runOnUiThread { deliverResult(raw) }
                } else {
                    runOnUiThread {
                        Toast.makeText(
                            this,
                            "No QR code found in selected image.",
                            Toast.LENGTH_SHORT,
                        ).show()
                    }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    Toast.makeText(this, "Image scan failed: ${e.message}", Toast.LENGTH_SHORT).show()
                }
            }
        }
    }

    private fun tryDecodeSource(
        reader: MultiFormatReader,
        source: com.google.zxing.LuminanceSource,
    ): String? {
        return runCatching {
            reader.decodeWithState(BinaryBitmap(HybridBinarizer(source))).text
        }.getOrNull() ?: runCatching {
            reader.decodeWithState(BinaryBitmap(HybridBinarizer(source.invert()))).text
        }.getOrNull().also {
            reader.reset()
        }
    }

    private fun deliverResult(raw: String) {
        val intent = Intent().putExtra(EXTRA_QR_RAW, raw)
        setResult(Activity.RESULT_OK, intent)
        finish()
    }

    override fun onDestroy() {
        cameraExecutor.shutdownNow()
        super.onDestroy()
    }
}
