package `in`.architjain.pocketdesk

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.Executors

/** RFCOMM to Desk's "PocketDesk" service on a device paired in Android settings. One link at a time. */
class BtLink(messenger: BinaryMessenger, private val activity: Activity) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        val SERVICE: UUID = UUID.fromString("6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a13")
        const val PERMISSION_REQUEST = 4732
        // A socket that hasn't connected by now never will; closing it is the only way to make connect() give up.
        const val CONNECT_TIMEOUT_MS = 8000L
    }

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor() // writes, in order, off the main thread
    private val connects = Executors.newSingleThreadExecutor() // apart, so a stuck write can't hold up a new connect
    @Volatile private var connecting: BluetoothSocket? = null
    private val adapter: BluetoothAdapter?
        get() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager).adapter

    @Volatile private var socket: BluetoothSocket? = null
    private var sink: EventChannel.EventSink? = null
    private var pendingPermission: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "deck/bt").setMethodCallHandler(this)
        EventChannel(messenger, "deck/bt/in").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permission" -> permission(result)
            "bonded" -> try {
                result.success(adapter?.bondedDevices?.map { mapOf("name" to it.name, "address" to it.address) } ?: emptyList<Any>())
            } catch (e: SecurityException) {
                result.error("permission", e.message, null)
            }
            "connect" -> connect(call.arguments as String, result)
            "write" -> {
                val bytes = call.arguments as ByteArray
                io.execute {
                    try {
                        socket?.outputStream?.apply { write(bytes); flush() }
                    } catch (_: Exception) {
                        close() // the reader sees it and ends the stream
                    }
                }
                result.success(null)
            }
            "close" -> {
                close()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun connect(address: String, result: MethodChannel.Result) {
        close()
        val out = sink // Dart listens before connecting; stale sinks are ignored by Flutter
        connects.execute {
            var s: BluetoothSocket? = null
            var timeout: Runnable? = null
            try {
                val a = adapter ?: throw IllegalStateException("This device has no Bluetooth")
                try {
                    a.cancelDiscovery() // slows a connect; needs BLUETOOTH_SCAN on 12+, and we never discover anyway
                } catch (_: SecurityException) {
                }
                val opened = a.getRemoteDevice(address).createRfcommSocketToServiceRecord(SERVICE)
                s = opened
                connecting = opened
                timeout = Runnable { shut(opened) }.also { main.postDelayed(it, CONNECT_TIMEOUT_MS) }
                opened.connect()
                socket = opened
                Thread { read(opened, out) }.start()
                main.post { result.success(null) }
            } catch (e: Exception) {
                shut(s) // an unclosed socket holds an RFCOMM channel, and later connects then fail
                main.post { result.error("connect", e.message, null) }
            } finally {
                connecting = null
                timeout?.let { main.removeCallbacks(it) }
            }
        }
    }

    private fun shut(s: BluetoothSocket?) {
        try {
            s?.close()
        } catch (_: Exception) {
        }
    }

    private fun read(s: BluetoothSocket, out: EventChannel.EventSink?) {
        val buf = ByteArray(16 * 1024)
        try {
            val input = s.inputStream
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                val chunk = buf.copyOf(n)
                main.post { out?.success(chunk) }
            }
        } catch (_: Exception) {
            // dropped: out of range, laptop asleep, or closed
        } finally {
            if (socket === s) socket = null
            try {
                s.close()
            } catch (_: Exception) {
            }
            main.post { out?.endOfStream() }
        }
    }

    private fun close() {
        shut(connecting) // a connect in progress gives up at once
        shut(socket)
        socket = null
    }

    private fun permission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 31 ||
            activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        pendingPermission = result
        activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), PERMISSION_REQUEST)
    }

    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != PERMISSION_REQUEST) return
        pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        pendingPermission = null
    }
}
