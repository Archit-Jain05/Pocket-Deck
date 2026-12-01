package `in`.architjain.pocketdeck

import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var bt: BtLink? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bt = BtLink(flutterEngine.dartExecutor.binaryMessenger, this)
        // A button press: a short, crisp click from the vibrator itself, so it's
        // felt even when the phone's system touch vibration is off.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "deck/buzz").setMethodCallHandler { call, result ->
            if (call.method != "click") return@setMethodCallHandler result.notImplemented()
            click()
            result.success(null)
        }
    }

    private fun click() {
        val vibrator = if (Build.VERSION.SDK_INT >= 31) {
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Vibrator::class.java)
        } ?: return
        if (!vibrator.hasVibrator()) return
        // The click primitive is the shortest, sharpest one (20 ms): it's felt with the touch.
        vibrator.vibrate(
            when {
                Build.VERSION.SDK_INT >= 31 && vibrator.areAllPrimitivesSupported(VibrationEffect.Composition.PRIMITIVE_CLICK) ->
                    VibrationEffect.startComposition().addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 1f).compose()
                Build.VERSION.SDK_INT >= 29 -> VibrationEffect.createPredefined(VibrationEffect.EFFECT_CLICK)
                else -> VibrationEffect.createOneShot(20, VibrationEffect.DEFAULT_AMPLITUDE)
            },
        )
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        bt?.onPermissionResult(requestCode, grantResults)
    }
}
