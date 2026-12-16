package `in`.architjain.pocketdesk

import android.content.Intent
import android.os.Build
import android.view.KeyEvent
import android.view.Surface
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var bt: BtLink? = null
    private var keys: MethodChannel? = null
    private var hid: HidKeyboard? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bt = BtLink(flutterEngine.dartExecutor.binaryMessenger, this)
        Updater(flutterEngine.dartExecutor.binaryMessenger, this)
        hid = HidKeyboard(flutterEngine.dartExecutor.binaryMessenger, this)
        // A button press: a short, crisp click from the vibrator itself, so it's
        // felt even when the phone's system touch vibration is off.
        keys = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "deck/keys")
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

    /// While the app is open the volume keys turn the pages instead of the volume:
    /// the key nearer the left of the screen goes back, the other goes on. The keys
    /// sit on the phone's right edge with volume up nearer its top, so which is
    /// which depends on how the phone is turned.
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode != KeyEvent.KEYCODE_VOLUME_UP && keyCode != KeyEvent.KEYCODE_VOLUME_DOWN) return super.onKeyDown(keyCode, event)
        val channel = keys ?: return super.onKeyDown(keyCode, event)
        if (event.repeatCount == 0) {
            @Suppress("DEPRECATION")
            val rotation = if (Build.VERSION.SDK_INT >= 30) display?.rotation ?: Surface.ROTATION_0 else windowManager.defaultDisplay.rotation
            // Upright or turned left (keys along the top): volume up is on the left.
            val upGoesBack = rotation == Surface.ROTATION_0 || rotation == Surface.ROTATION_90
            val up = keyCode == KeyEvent.KEYCODE_VOLUME_UP
            channel.invokeMethod("page", if (up == upGoesBack) -1 else 1)
        }
        return true // the volume stays as it is
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean =
        if ((keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) && keys != null) true else super.onKeyUp(keyCode, event)

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        bt?.onPermissionResult(requestCode, grantResults)
        hid?.onPermissionResult(requestCode, grantResults)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        hid?.onActivityResult(requestCode, resultCode)
    }
}
