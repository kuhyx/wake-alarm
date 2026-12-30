package com.kuhy.wake_alarm_sync

import android.content.Context
import android.os.SystemClock
import android.util.Size
import android.view.View
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.TorchState
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.concurrent.Executors

/**
 * The live preview behind Dart's `CodeCamera`: shows the back camera and sends
 * the codes in view, a few times a second, on its own event channel.
 *
 * The camera runs while Dart listens and the activity is in front. Dart asks
 * for the camera permission first.
 */
class CodeCamera(private val activity: FlutterActivity, engine: FlutterEngine, id: Int) :
    PlatformView, EventChannel.StreamHandler {

    private val main = ContextCompat.getMainExecutor(activity)
    private val worker = Executors.newSingleThreadExecutor()
    private val channel = EventChannel(engine.dartExecutor.binaryMessenger, "$VIEW_TYPE/$id")
    private val darkRoom = DarkRoom(activity)
    private val reader = CodeReader()
    private val view = PreviewView(activity).apply {
        // A SurfaceView would punch through Flutter's own drawing.
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
    }
    private var events: EventChannel.EventSink? = null
    private var stop: (() -> Unit)? = null
    private var lastLook = 0L

    init {
        channel.setStreamHandler(this)
    }

    override fun getView(): View = view

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        this.events = events
        darkRoom.start()
        val provider = ProcessCameraProvider.getInstance(activity)
        provider.addListener({
            // Dart may have closed the preview while the camera service started.
            if (this.events !== events) return@addListener
            try {
                bind(provider.get())
            } catch (e: Exception) {
                // No back camera, or the camera service is gone: Dart shows the crossed-out camera.
                events.error("no_camera", e.message, null)
            }
        }, main)
    }

    private fun bind(provider: ProcessCameraProvider) {
        val preview = Preview.Builder().build().apply { surfaceProvider = view.surfaceProvider }
        val analysis = ImageAnalysis.Builder().setResolutionSelector(SHARP).build()
        stop = {
            analysis.clearAnalyzer()
            provider.unbind(preview, analysis)
        }
        val camera = provider.bindToLifecycle(
            activity, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis,
        )
        analysis.setAnalyzer(worker) { frame -> frame.use { look(camera, it) } }
    }

    private fun look(camera: Camera, frame: ImageProxy) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastLook < LOOK_EVERY_MS) return
        lastLook = now
        light(camera)
        val plane = frame.planes[0]
        // The last row may end at its last pixel, short of a whole stride.
        val luma = ByteArray(plane.rowStride * frame.height)
        plane.buffer.get(luma, 0, minOf(luma.size, plane.buffer.remaining()))
        val codes = reader.read(luma, plane.rowStride, frame.width, frame.height)
        if (codes.isNotEmpty()) main.execute { events?.success(codes) }
    }

    /** Compared with the real light each time: the camera drops it on every pause. */
    private fun light(camera: Camera) {
        if (!camera.cameraInfo.hasFlashUnit()) return
        val lit = camera.cameraInfo.torchState.value == TorchState.ON
        val wanted = darkRoom.wantsLight(lit)
        if (wanted != lit) camera.cameraControl.enableTorch(wanted)
    }

    override fun onCancel(arguments: Any?) {
        events = null
        darkRoom.stop()
        stop?.invoke()
        stop = null
    }

    override fun dispose() {
        onCancel(null)
        channel.setStreamHandler(null)
        worker.shutdown()
    }

    companion object {
        /** Mirrored in `code_camera.dart`. */
        const val VIEW_TYPE = "wake_alarm/code_camera"
        private const val LOOK_EVERY_MS = 250L

        /** The fine lines of a small bar code need more than CameraX's default 640 x 480. */
        private val SHARP = ResolutionSelector.Builder()
            .setResolutionStrategy(
                ResolutionStrategy(
                    Size(1920, 1080),
                    ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                ),
            )
            .build()

        /** Makes the preview available to [engine]'s Dart side. */
        fun register(activity: FlutterActivity, engine: FlutterEngine) {
            val factory = object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                override fun create(context: Context?, viewId: Int, args: Any?): PlatformView =
                    CodeCamera(activity, engine, viewId)
            }
            engine.platformViewsController.registry.registerViewFactory(VIEW_TYPE, factory)
        }
    }
}
