package `in`.architjain.pocketdesk

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** The phone as an ordinary Bluetooth keyboard, so the laptop takes it anywhere, its lock screen included. */
class HidKeyboard(messenger: BinaryMessenger, private val activity: Activity) {
    private val channel = MethodChannel(messenger, "deck/hid")
    private var hid: BluetoothHidDevice? = null
    private var host: BluetoothDevice? = null
    private var discovering: MethodChannel.Result? = null
    private val adapter: BluetoothAdapter?
        get() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> start(result)
                    "hosts" -> result.success(
                        adapter?.bondedDevices.orEmpty()
                            .filter { it.bluetoothClass?.majorDeviceClass == BluetoothClass.Device.Major.COMPUTER }
                            .map { mapOf("name" to it.name, "address" to it.address) },
                    )
                    "connect" -> result.success(
                        Build.VERSION.SDK_INT >= 28 && hid?.connect(adapter!!.getRemoteDevice(call.arguments as String)) == true,
                    )
                    "discoverable" -> discoverable(result)
                    "key" -> {
                        val (modifiers, usage) = call.arguments as List<*>
                        press((modifiers as Int).toByte(), (usage as Int).toByte())
                        result.success(null)
                    }
                    "stop" -> {
                        stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: SecurityException) {
                result.error("permission", e.message, null)
            }
        }
    }

    /** Lets a laptop find the phone for five minutes; Android asks first. Answers when that box closes. */
    private fun discoverable(result: MethodChannel.Result) {
        discovering = result
        if (Build.VERSION.SDK_INT >= 31 && activity.checkSelfPermission(Manifest.permission.BLUETOOTH_ADVERTISE) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_ADVERTISE), ADVERTISE_REQUEST)
            return
        }
        ask()
    }

    private fun ask() = activity.startActivityForResult(
        Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE).putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 300),
        DISCOVERABLE_REQUEST,
    )

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != ADVERTISE_REQUEST) return
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) ask() else answerDiscoverable(false)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int) {
        if (requestCode == DISCOVERABLE_REQUEST) answerDiscoverable(resultCode != Activity.RESULT_CANCELED)
    }

    private fun answerDiscoverable(ok: Boolean) {
        discovering?.success(ok)
        discovering = null
    }

    /** Down, then everything up. A boot-keyboard report: modifiers, a spare byte, six keys. */
    private fun press(modifiers: Byte, usage: Byte) {
        if (Build.VERSION.SDK_INT < 28) return
        val to = host ?: return
        hid?.sendReport(to, 0, byteArrayOf(modifiers, 0, usage, 0, 0, 0, 0, 0))
        hid?.sendReport(to, 0, ByteArray(8))
    }

    private fun report(name: String?) = activity.runOnUiThread { channel.invokeMethod("host", name) }

    private fun start(result: MethodChannel.Result) {
        val a = adapter
        if (Build.VERSION.SDK_INT < 28 || a == null || !a.isEnabled) return result.success(false)
        stop()
        var answered = false
        fun answer(ok: Boolean) = activity.runOnUiThread {
            if (!answered) result.success(ok)
            answered = true
        }
        val asked = a.getProfileProxy(activity, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                val device = proxy as BluetoothHidDevice
                hid = device
                val sdp = BluetoothHidDeviceAppSdpSettings(
                    "PocketDesk keyboard", "PocketDesk", "PocketDesk", BluetoothHidDevice.SUBCLASS1_KEYBOARD, DESCRIPTOR,
                )
                val ok = device.registerApp(sdp, null, null, activity.mainExecutor, object : BluetoothHidDevice.Callback() {
                    override fun onAppStatusChanged(plugged: BluetoothDevice?, registered: Boolean) {
                        answer(registered)
                        if (!registered) {
                            host = null
                            report(null)
                        }
                    }

                    override fun onConnectionStateChanged(d: BluetoothDevice, state: Int) {
                        if (state == BluetoothProfile.STATE_CONNECTED) {
                            host = d
                            report(d.name ?: d.address)
                        } else if (state == BluetoothProfile.STATE_DISCONNECTED && d == host) {
                            host = null
                            report(null)
                        }
                    }
                })
                if (!ok) answer(false)
            }

            override fun onServiceDisconnected(profile: Int) {
                hid = null
                host = null
                report(null)
            }
        }, BluetoothProfile.HID_DEVICE)
        if (!asked) answer(false) // this phone has no keyboard profile
    }

    private fun stop() {
        if (Build.VERSION.SDK_INT < 28) return
        val device = hid ?: return
        host?.let { device.disconnect(it) }
        device.unregisterApp()
        adapter?.closeProfileProxy(BluetoothProfile.HID_DEVICE, device)
        hid = null
        host = null
        report(null)
    }

    private companion object {
        const val ADVERTISE_REQUEST = 4733
        const val DISCOVERABLE_REQUEST = 4734

        /** The USB HID boot keyboard: 8 modifier bits, a reserved byte, 6 key codes. */
        val DESCRIPTOR = intArrayOf(
            0x05, 0x01, 0x09, 0x06, 0xA1, 0x01,
            0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02,
            0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
            0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x25, 0x65, 0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00,
            0xC0,
        ).map { it.toByte() }.toByteArray()
    }
}
