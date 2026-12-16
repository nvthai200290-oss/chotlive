package vn.chotlive.app.chotlive

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.*
import android.content.pm.PackageManager
import android.os.*
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Discovery and image handoff only. No guessed print commands or GATT writes. */
@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private val handler = Handler(Looper.getMainLooper())
    private val adapter: BluetoothAdapter? get() =
        (getSystemService(BLUETOOTH_SERVICE) as BluetoothManager).adapter
    private var pendingPermission: MethodChannel.Result? = null
    private var requestedPermissions = arrayOf<String>()
    private var scanResult: MethodChannel.Result? = null
    private var scanCallback: ScanCallback? = null
    private var receiver: BroadcastReceiver? = null
    private var activeGatt: BluetoothGatt? = null
    private var inspection: MethodChannel.Result? = null
    private var scanTimeout: Runnable? = null
    private var inspectTimeout: Runnable? = null
    private val found = linkedMapOf<String, MutableMap<String, Any>>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vn.chotlive/printer")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "permissions" -> permissions(call, result)
                        "enabled" -> result.success(adapter?.isEnabled == true)
                        "scan" -> scan(result)
                        "inspect" -> inspect(call, result)
                        "sharePng" -> share(call, result)
                        "shareFile" -> shareFile(call, result)
                        "saveDownload" -> saveDownload(call, result)
                        "liveServiceStart" -> {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
                            }
                            val intent = Intent(this, LiveKeepAliveService::class.java)
                                .putExtra("text", call.argument<String>("text") ?: "Đang nhận bình luận TikTok LIVE")
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                            result.success(null)
                        }
                        "liveServiceStop" -> {
                            stopService(Intent(this, LiveKeepAliveService::class.java))
                            result.success(null)
                        }
                        "openSettings" -> {
                            startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    if (scanResult === result) finishScan(e.message ?: "Scan failed")
                    else if (inspection === result) finishInspect(mutableMapOf(), e.message ?: "Inspect failed")
                    else result.error("BLUETOOTH", e.message, null)
                }
            }
    }
    private fun required(scan: Boolean): Array<String> = when {
        Build.VERSION.SDK_INT >= 31 -> if (scan)
            arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
            else arrayOf(Manifest.permission.BLUETOOTH_CONNECT)
        Build.VERSION.SDK_INT >= 23 && scan -> arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        else -> emptyArray()
    }
    private fun granted(scan: Boolean): Boolean = required(scan).all {
        Build.VERSION.SDK_INT < 23 || checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }
    private fun permissions(call: MethodCall, result: MethodChannel.Result) {
        val needScan = call.argument<Boolean>("scan") == true
        if (granted(needScan)) { result.success(true); return }
        if (call.argument<Boolean>("prompt") == false) { result.success(false); return }
        if (pendingPermission != null) { result.error("BUSY", "Permission request pending", null); return }
        pendingPermission = result
        requestedPermissions = required(needScan)
        requestPermissions(requestedPermissions, 318)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 318) {
            pendingPermission?.success(requestedPermissions.all {
                checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
            })
            pendingPermission = null
        }
    }
    private fun register(r: BroadcastReceiver, filter: IntentFilter) {
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(r, filter, Context.RECEIVER_EXPORTED)
        else registerReceiver(r, filter)
        receiver = r
    }
    private fun unregister() {
        receiver?.let { try { unregisterReceiver(it) } catch (_: Exception) {} }
        receiver = null
    }
    private fun addDevice(device: BluetoothDevice, bleSeen: Boolean, advertisedName: String? = null) {
        val type = device.type
        val row = found.getOrPut(device.address) { mutableMapOf(
            "address" to device.address, "name" to (device.name ?: advertisedName ?: "Thiết bị không tên"),
            "classic" to false, "ble" to false, "bonded" to false)
        }
        if (device.name != null || advertisedName != null) row["name"] = device.name ?: advertisedName!!
        row["classic"] = row["classic"] == true || type == BluetoothDevice.DEVICE_TYPE_CLASSIC || type == BluetoothDevice.DEVICE_TYPE_DUAL
        row["ble"] = row["ble"] == true || bleSeen || type == BluetoothDevice.DEVICE_TYPE_LE || type == BluetoothDevice.DEVICE_TYPE_DUAL
        row["bonded"] = device.bondState == BluetoothDevice.BOND_BONDED
    }
    private fun scan(result: MethodChannel.Result) {
        if (!granted(true)) { result.error("PERMISSION", "Bluetooth permission denied", null); return }
        val bt = adapter
        if (bt == null || !bt.isEnabled) { result.error("DISABLED", "Bluetooth is off or unavailable", null); return }
        if (scanResult != null || inspection != null) { result.error("BUSY", "Discovery pending", null); return }
        scanResult = result; found.clear()
        bt.bondedDevices.forEach { addDevice(it, false) }
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val device = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                if (intent.action == BluetoothDevice.ACTION_FOUND && device != null) addDevice(device, false)
            }
        }
        register(r, IntentFilter(BluetoothDevice.ACTION_FOUND))
        // BLE phase first, Classic discovery second: avoid overlapping radio scans.
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, value: ScanResult) {
                if (scanResult != null) addDevice(value.device, true, value.scanRecord?.deviceName)
            }
            override fun onScanFailed(errorCode: Int) {
                // Classic phase can still identify paired devices; expose BLE failure.
                finishScan("BLE scan failed: $errorCode")
            }
        }
        scanCallback = callback
        bt.bluetoothLeScanner?.startScan(callback)
        scanTimeout = Runnable {
            if (scanResult == null) return@Runnable
            try {
                bt.bluetoothLeScanner?.stopScan(callback); scanCallback = null
                bt.startDiscovery()
                scanTimeout = Runnable { finishScan() }.also { handler.postDelayed(it, 12000) }
            } catch (e: Exception) { finishScan(e.message ?: "Scan error") }
        }.also { handler.postDelayed(it, 4000) }
    }
    private fun finishScan(error: String? = null) {
        scanTimeout?.let { handler.removeCallbacks(it) }; scanTimeout = null
        try {
            scanCallback?.let { adapter?.bluetoothLeScanner?.stopScan(it) }
            adapter?.cancelDiscovery()
        } catch (_: Exception) {}
        scanCallback = null; unregister()
        val result = scanResult; scanResult = null
        if (error == null) result?.success(found.values.toList())
        else result?.error("SCAN", error, null)
    }
    private fun inspect(call: MethodCall, result: MethodChannel.Result) {
        if (!granted(true)) { result.error("PERMISSION", "Bluetooth permission denied", null); return }
        val bt = adapter
        if (bt == null || !bt.isEnabled) { result.error("DISABLED", "Bluetooth is off", null); return }
        if (inspection != null || scanResult != null) { result.error("BUSY", "Discovery pending", null); return }
        val address = call.argument<String>("address") ?: throw IllegalArgumentException("Missing address")
        val device = bt.getRemoteDevice(address)
        bt.cancelDiscovery()
        inspection = result
        val info = mutableMapOf<String, Any>(
            "address" to address, "name" to (device.name ?: ""), "deviceType" to device.type,
            "bondState" to device.bondState, "androidSdk" to Build.VERSION.SDK_INT,
            "protocolVerified" to false, "printBytesSent" to 0,
            "sdpUuids" to (device.uuids?.map { it.toString() } ?: emptyList<String>()))
        if (call.argument<Boolean>("ble") == true) {
            activeGatt = device.connectGatt(this, false, object : BluetoothGattCallback() {
                override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, state: Int) {
                    handler.post {
                        if (inspection == null) { gatt.close(); return@post }
                        if (status == BluetoothGatt.GATT_SUCCESS && state == BluetoothProfile.STATE_CONNECTED) {
                            if (!gatt.discoverServices()) finishInspect(info, "discoverServices rejected")
                        } else if (state == BluetoothProfile.STATE_DISCONNECTED || status != BluetoothGatt.GATT_SUCCESS) {
                            finishInspect(info, "GATT disconnected, status=$status")
                        }
                    }
                }
                override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                    handler.post {
                        if (inspection == null) return@post
                        info["gattStatus"] = status
                        info["services"] = gatt.services.map { service -> mapOf(
                            "uuid" to service.uuid.toString(),
                            "characteristics" to service.characteristics.map { c -> mapOf(
                                "uuid" to c.uuid.toString(), "properties" to c.properties,
                                "write" to (c.properties and BluetoothGattCharacteristic.PROPERTY_WRITE != 0),
                                "writeWithoutResponse" to (c.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE != 0),
                                "notify" to (c.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY != 0),
                                "indicate" to (c.properties and BluetoothGattCharacteristic.PROPERTY_INDICATE != 0)) }) }
                        finishInspect(info, if (status == BluetoothGatt.GATT_SUCCESS) null else "GATT service discovery failed")
                    }
                }
            }, BluetoothDevice.TRANSPORT_LE)
        } else {
            val r = object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) {
                    val d = intent.getParcelableExtra<BluetoothDevice>(BluetoothDevice.EXTRA_DEVICE)
                    if (d?.address == address && intent.action == BluetoothDevice.ACTION_UUID) {
                        info["sdpUuids"] = d.uuids?.map { it.toString() } ?: emptyList<String>()
                        finishInspect(info)
                    }
                }
            }
            register(r, IntentFilter(BluetoothDevice.ACTION_UUID))
            if (!device.fetchUuidsWithSdp()) { finishInspect(info, "SDP request rejected; cached UUIDs only"); return }
        }
        inspectTimeout = Runnable { finishInspect(info, "Discovery timeout; partial/cached data only") }
            .also { handler.postDelayed(it, 15000) }
    }
    private fun finishInspect(info: MutableMap<String, Any>, error: String? = null) {
        inspectTimeout?.let { handler.removeCallbacks(it) }; inspectTimeout = null
        val result = inspection; inspection = null
        unregister()
        activeGatt?.let { try { it.disconnect(); it.close() } catch (_: Exception) {} }; activeGatt = null
        if (error != null) info["discoveryError"] = error
        result?.success(info)
    }
    private fun share(call: MethodCall, result: MethodChannel.Result) {
        val images = call.argument<List<ByteArray>>("images") ?: throw IllegalArgumentException("Missing PNG")
        require(images.isNotEmpty() && images.size <= 20) { "Invalid image count" }
        val dir = File(cacheDir, "printer_share").apply { mkdirs() }
        // Unique files: don't replace content before the receiving app finishes reading.
        val now = System.currentTimeMillis()
        dir.listFiles()?.filter { now - it.lastModified() > 86400000 }?.forEach { it.delete() }
        val uris = ArrayList<android.net.Uri>()
        images.forEachIndexed { index, bytes ->
            require(bytes.size <= 10 * 1024 * 1024) { "Image too large" }
            val file = File.createTempFile("receipt_${now}_${index}_", ".png", dir)
            file.writeBytes(bytes)
            uris.add(FileProvider.getUriForFile(this, "$packageName.printer.files", file))
        }
        val intent = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE).apply {
            type = "image/png"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (uris.size == 1) putExtra(Intent.EXTRA_STREAM, uris[0])
            else putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
            clipData = ClipData.newUri(contentResolver, "CHOTLIVE receipt", uris[0]).also { clip ->
                uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) }
            }
        }
        startActivity(Intent.createChooser(intent, "Chọn ứng dụng in — cần bấm in trong ứng dụng nhận"))
        result.success(null) // Handoff launched, NOT a print acknowledgement.
    }
    /** Ghi (đè) tệp vào Tải xuống/CHOTLIVE để người bán mở bằng Excel/Sheets. */
    private fun saveDownload(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("Missing file")
        val name = (call.argument<String>("name") ?: "chotlive.csv").replace(Regex("[^A-Za-z0-9._-]"), "_")
        val mime = call.argument<String>("mime") ?: "text/csv"
        require(bytes.size <= 20 * 1024 * 1024) { "File too large" }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
            val relPath = Environment.DIRECTORY_DOWNLOADS + "/CHOTLIVE/"
            val existing = contentResolver.query(
                collection,
                arrayOf(MediaStore.MediaColumns._ID),
                "${MediaStore.MediaColumns.DISPLAY_NAME}=? AND ${MediaStore.MediaColumns.RELATIVE_PATH}=?",
                arrayOf(name, relPath),
                null
            )?.use { c -> if (c.moveToFirst()) ContentUris.withAppendedId(collection, c.getLong(0)) else null }
            val uri = existing ?: contentResolver.insert(collection, ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relPath)
            }) ?: throw IllegalStateException("Cannot create download file")
            contentResolver.openOutputStream(uri, "wt")?.use { it.write(bytes) }
                ?: throw IllegalStateException("Cannot write download file")
            result.success("Tải xuống/CHOTLIVE/$name")
        } else {
            val dir = File(getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "CHOTLIVE").apply { mkdirs() }
            val file = File(dir, name)
            file.writeBytes(bytes)
            result.success(file.absolutePath)
        }
    }
    private fun shareFile(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("Missing file")
        val name = (call.argument<String>("name") ?: "chotlive.csv").replace(Regex("[^A-Za-z0-9._-]"), "_")
        val mime = call.argument<String>("mime") ?: "text/csv"
        require(bytes.size <= 20 * 1024 * 1024) { "File too large" }
        val dir = File(cacheDir, "printer_share").apply { mkdirs() }
        val file = File(dir, name)
        file.writeBytes(bytes)
        val uri = FileProvider.getUriForFile(this, "$packageName.printer.files", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, name)
            clipData = ClipData.newUri(contentResolver, name, uri)
        }
        startActivity(Intent.createChooser(intent, "Lưu hoặc gửi file tổng hợp"))
        result.success(null)
    }
    override fun onDestroy() {
        if (scanResult != null) finishScan("Activity destroyed")
        if (inspection != null) finishInspect(mutableMapOf(), "Activity destroyed")
        pendingPermission?.error("CANCELLED", "Activity destroyed", null); pendingPermission = null
        super.onDestroy()
    }
}

/** Giữ tiến trình sống khi chuyển app để tiếp tục nhận bình luận LIVE. */
class LiveKeepAliveService : android.app.Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: android.net.wifi.WifiManager.WifiLock? = null
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val channelId = "chotlive_live"
        val manager = getSystemService(NOTIFICATION_SERVICE) as android.app.NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(
                android.app.NotificationChannel(channelId, "CHOTLIVE nhận bình luận", android.app.NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = android.app.PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT
        )
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this, channelId)
        else android.app.Notification.Builder(this)
        val notification = builder
            .setContentTitle("CHOTLIVE")
            .setContentText(intent?.getStringExtra("text") ?: "Đang nhận bình luận TikTok LIVE")
            .setSmallIcon(applicationInfo.icon)
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(7, notification, android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(7, notification)
        }
        if (wakeLock == null) {
            wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "chotlive:live").apply { setReferenceCounted(false); acquire() }
        }
        if (wifiLock == null) {
            @Suppress("DEPRECATION")
            wifiLock = (applicationContext.getSystemService(WIFI_SERVICE) as android.net.wifi.WifiManager)
                .createWifiLock(android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF, "chotlive:live")
                .apply { setReferenceCounted(false); acquire() }
        }
        return START_NOT_STICKY
    }
    override fun onDestroy() {
        try { wakeLock?.release() } catch (_: Exception) {}
        try { wifiLock?.release() } catch (_: Exception) {}
        wakeLock = null; wifiLock = null
        super.onDestroy()
    }
}
