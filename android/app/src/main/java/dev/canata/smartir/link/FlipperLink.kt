package dev.canata.smartir.link

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.location.LocationManager
import android.os.Build
import android.util.Base64
import android.util.Log
import dev.canata.smartir.core.Codec
import dev.canata.smartir.core.DbFileInfo
import dev.canata.smartir.core.Frame
import dev.canata.smartir.core.HelloInfo
import dev.canata.smartir.core.IrEvent
import dev.canata.smartir.core.IrSignal
import dev.canata.smartir.core.Msg
import dev.canata.smartir.core.Reader
import dev.canata.smartir.core.crc32
import java.util.UUID
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Flipper "Telefon baglantisi" istemcisi (docs/PROTOCOL.md, v3). Izinler cagirandan
 * once alinmis olmalidir (ui/ConnectAction.kt).
 */
@SuppressLint("MissingPermission")
class FlipperLink(private val context: Context) : IrLink {
    private val adapter = context.getSystemService(BluetoothManager::class.java)?.adapter
    private val tokens = context.getSharedPreferences("flipper_tokens", Context.MODE_PRIVATE)

    override var onEvent: (IrEvent) -> Unit = {}
    override var onDisconnect: () -> Unit = {}
    override var onApprovalPending: (Boolean) -> Unit = {}
    override var deviceName: String? = null
        private set

    private enum class Op { CONNECT, MTU, DISCOVER, WRITE, SUBSCRIBE }
    private class Waiter(val op: Op, val done: CompletableDeferred<Int> = CompletableDeferred())
    private class Pending(val id: Int, val done: CompletableDeferred<Frame> = CompletableDeferred())

    @Volatile private var gatt: BluetoothGatt? = null
    @Volatile private var rx: BluetoothGattCharacteristic? = null
    @Volatile private var ready = false
    @Volatile private var mtu = 23
    @Volatile private var waiter: Waiter? = null
    @Volatile private var pending: Pending? = null
    private val decoder = Codec.Decoder()
    private val gate = Mutex() // dur-bekle: ayni anda tek istek
    private var nextId = 1

    // ---- Baglanti

    override suspend fun connect() {
        val a = adapter ?: throw LinkException(LinkError.NO_BLUETOOTH)
        if (!a.isEnabled) throw LinkException(LinkError.BLUETOOTH_OFF)
        if (Build.VERSION.SDK_INT < 31 &&
            context.getSystemService(LocationManager::class.java)?.isLocationEnabledCompat() == false
        ) throw LinkException(LinkError.LOCATION_OFF)
        try {
            val dev = scan()
            // Android'de ilk GATT baglantisi ara sira 133 ile duser; bir kez daha dene
            if (!open(dev)) { delay(400); if (!open(dev)) throw LinkException(LinkError.NOT_CONNECTED) }
            bond(dev)
            val g = gatt ?: throw LinkException(LinkError.NOT_CONNECTED)
            call(Op.MTU, 5000) { g.requestMtu(247) }
            call(Op.DISCOVER, 10_000) { g.discoverServices() }
            Log.d(TAG, "servis sayisi ${g.services.size}, mtu=$mtu")
            val s = g.getService(SERVICE) ?: throw LinkException(LinkError.BAD_RESPONSE)
            val tx = s.getCharacteristic(TX) ?: throw LinkException(LinkError.BAD_RESPONSE)
            val r = s.getCharacteristic(RX) ?: throw LinkException(LinkError.BAD_RESPONSE)
            rx = r
            secure(g, r)
            // Abonelik korumali yazmadan SONRA: once yapilirsa Flipper eslesmede sifirliyor
            g.setCharacteristicNotification(tx, true)
            val cccd = tx.getDescriptor(CCCD) ?: throw LinkException(LinkError.BAD_RESPONSE)
            check(call(Op.SUBSCRIBE, 6000) { writeCccd(g, cccd) })
            ready = true
            Log.d(TAG, "hazir, mtu=$mtu")
        } catch (e: SecurityException) {
            disconnect()
            throw LinkException(LinkError.NO_PERMISSION)
        } catch (e: Throwable) {
            disconnect()
            throw e
        }
    }

    private suspend fun scan(): BluetoothDevice {
        val scanner = adapter?.bluetoothLeScanner ?: throw LinkException(LinkError.BLUETOOTH_OFF)
        val found = CompletableDeferred<BluetoothDevice>()
        val cb = object : ScanCallback() {
            override fun onScanResult(type: Int, r: ScanResult) {
                val name = r.scanRecord?.deviceName ?: return
                if (name.startsWith(NAME_PREFIX) && !found.isCompleted) {
                    Log.d(TAG, "bulundu, rssi=${r.rssi}")
                    deviceName = name
                    found.complete(r.device)
                }
            }
            override fun onScanFailed(code: Int) {
                Log.w(TAG, "tarama hatasi $code")
                found.completeExceptionally(LinkException(LinkError.NOT_FOUND, code))
            }
        }
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        scanner.startScan(null, settings, cb)
        try {
            return withTimeoutOrNull(12_000) { found.await() } ?: throw LinkException(LinkError.NOT_FOUND)
        } finally {
            runCatching { scanner.stopScan(cb) }
        }
    }

    private suspend fun open(dev: BluetoothDevice): Boolean {
        decoder.reset()
        mtu = 23
        val status = try {
            call(Op.CONNECT, 12_000) {
                gatt = dev.connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE)
                gatt != null
            }
        } catch (e: LinkException) { -1 }
        if (status == BluetoothGatt.GATT_SUCCESS) return true
        Log.w(TAG, "baglanti durumu $status")
        gatt?.close()
        gatt = null
        return false
    }

    /** PIN'siz eslesme; sistem kullaniciya kendi eslesme penceresini gosterebilir. */
    private suspend fun bond(dev: BluetoothDevice) {
        Log.d(TAG, "eslesme durumu ${dev.bondState}")
        if (dev.bondState == BluetoothDevice.BOND_BONDED) return
        if (dev.bondState == BluetoothDevice.BOND_NONE && !dev.createBond()) throw LinkException(LinkError.PAIRING)
        withTimeoutOrNull(30_000) {
            var started = false
            var idle = 0
            while (dev.bondState != BluetoothDevice.BOND_BONDED) {
                if (gatt == null) throw LinkException(LinkError.PAIRING)
                if (dev.bondState == BluetoothDevice.BOND_BONDING) started = true
                else if (started || ++idle > 20) throw LinkException(LinkError.PAIRING)
                delay(150)
            }
        } ?: throw LinkException(LinkError.PAIRING)
        Log.d(TAG, "eslesti")
    }

    /** Korumali RX'e bir PING yazar: baglantinin sifreli oldugunu dogrular. */
    private suspend fun secure(g: BluetoothGatt, r: BluetoothGattCharacteristic) {
        val status = try {
            call(Op.WRITE, 10_000) { write(g, r, Codec.encode(Msg.PING, 0)) }
        } catch (e: LinkException) {
            if (e.error == LinkError.NOT_CONNECTED) throw LinkException(LinkError.PAIRING) else throw e
        }
        if (status != BluetoothGatt.GATT_SUCCESS) throw LinkException(LinkError.PAIRING, status)
    }

    override fun disconnect() {
        ready = false
        rx = null
        val g = gatt
        gatt = null
        fail()
        runCatching { g?.disconnect() }
        runCatching { g?.close() }
    }

    // ---- Komutlar

    /** Tanimayan Flipper ekraninda izin sorar; karar gelene kadar HELLO yinelenir. */
    override suspend fun hello(): HelloInfo {
        val key = deviceName ?: NAME_PREFIX
        val until = System.nanoTime() + 60_000_000_000L
        var asked = false
        try {
            while (true) {
                val token = tokens.getString(key, null)?.let { Base64.decode(it, Base64.NO_WRAP) }
                val f = request(Msg.HELLO, Codec.hello(CLIENT_NAME, token))
                val info = HelloInfo.parse(f.payload).takeIf { f.type == Msg.HELLO_RESP }
                    ?: throw LinkException(LinkError.BAD_RESPONSE)
                Log.d(TAG, "HELLO onay=${info.approval} surum=${info.appVersion}")
                when (info.approval) {
                    HelloInfo.Approval.APPROVED -> {
                        info.newToken?.let {
                            tokens.edit().putString(key, Base64.encodeToString(it, Base64.NO_WRAP)).apply()
                        }
                        return info
                    }
                    HelloInfo.Approval.DENIED -> throw LinkException(LinkError.NOT_APPROVED)
                    HelloInfo.Approval.PENDING -> {
                        if (!asked) { asked = true; onApprovalPending(true) }
                        if (System.nanoTime() > until) throw LinkException(LinkError.NOT_APPROVED)
                        delay(700)
                    }
                }
            }
        } finally {
            if (asked) onApprovalPending(false)
        }
    }

    override suspend fun send(s: IrSignal) = when (s) {
        is IrSignal.Parsed -> { request(Msg.SEND, Codec.send(s)); Unit }
        is IrSignal.Raw -> rawGate.withLock { Codec.sendRaw(s).forEach { request(Msg.SEND_RAW, it) } }
    }
    private val rawGate = Mutex() // iki ham sinyalin parcalari karismasin

    override suspend fun listen(on: Boolean) { request(Msg.LISTEN, byteArrayOf(if (on) 1 else 0)) }

    override suspend fun writeFile(name: String, contents: ByteArray, favorite: Boolean): String {
        request(Msg.FILE_BEGIN, Codec.fileBegin(name, favorite))
        for (i in contents.indices step Codec.MAX_PAYLOAD) {
            request(Msg.FILE_DATA, contents.copyOfRange(i, minOf(i + Codec.MAX_PAYLOAD, contents.size)))
        }
        val p = request(Msg.FILE_END).payload
        if (p.size <= 3) return name
        val n = p[2].toInt() and 0xFF
        return String(p, 3, minOf(n, p.size - 3)).removeSuffix(".ir")
    }

    override suspend fun dbInfo(): List<DbFileInfo> {
        val f = request(Msg.DB_INFO)
        return DbFileInfo.parse(f.payload).takeIf { f.type == Msg.DB_INFO_RESP } ?: throw LinkException(LinkError.BAD_RESPONSE)
    }

    override suspend fun downloadDatabase(info: DbFileInfo, progress: (Float) -> Unit): ByteArray {
        val out = ByteArray(info.size.toInt())
        var ofs = 0
        while (ofs < out.size) {
            val f = request(Msg.DB_READ, Codec.dbRead(info.category, ofs))
            val n = minOf(f.payload.size - 4, out.size - ofs)
            if (f.type != Msg.DB_DATA || n <= 0 || Reader(f.payload).u32() != ofs.toLong()) {
                throw LinkException(LinkError.BAD_RESPONSE)
            }
            f.payload.copyInto(out, ofs, 4, 4 + n)
            ofs += n
            progress(ofs.toFloat() / out.size)
        }
        if (crc32(out) != info.crc32) throw LinkException(LinkError.BAD_RESPONSE)
        return out
    }

    // ---- Istek / yanit

    private suspend fun request(type: Int, payload: ByteArray = ByteArray(0)): Frame = gate.withLock {
        val g = gatt
        val r = rx
        if (!ready || g == null || r == null) throw LinkException(LinkError.NOT_CONNECTED)
        val p = Pending(nextId)
        nextId = nextId % 255 + 1
        pending = p
        try {
            val bytes = Codec.encode(type, p.id, payload)
            // RX karakteristigi parca basina en fazla 243 bayt alir
            val chunk = minOf(243, mtu - 3)
            for (i in bytes.indices step chunk) {
                val part = bytes.copyOfRange(i, minOf(i + chunk, bytes.size))
                val st = call(Op.WRITE, 6000) { write(g, r, part) }
                if (st != BluetoothGatt.GATT_SUCCESS) throw LinkException(LinkError.NOT_CONNECTED, st)
            }
            val f = withTimeoutOrNull(6000) { p.done.await() } ?: throw LinkException(LinkError.TIMEOUT)
            if (f.type == Msg.RESULT) {
                if (f.payload.size < 2) throw LinkException(LinkError.BAD_RESPONSE)
                val st = f.payload[1].toInt()
                if (st == 6) throw LinkException(LinkError.NOT_APPROVED)
                if (st != 0) throw LinkException(LinkError.REJECTED, st)
            }
            f
        } finally {
            pending = null
        }
    }

    /** Bir GATT islemi baslatir ve geri cagirmasini bekler; durum kodu doner. */
    private suspend fun call(op: Op, timeout: Long, start: () -> Boolean): Int {
        val w = Waiter(op)
        waiter = w
        try {
            if (op != Op.CONNECT && gatt == null) throw LinkException(LinkError.NOT_CONNECTED)
            if (!start()) throw LinkException(LinkError.NOT_CONNECTED)
            return withTimeout(timeout) { w.done.await() }.also { if (!ready) Log.d(TAG, "$op durum=$it") }
        } catch (e: TimeoutCancellationException) {
            Log.w(TAG, "$op zaman asimi")
            throw LinkException(LinkError.TIMEOUT)
        } finally {
            if (waiter === w) waiter = null
        }
    }

    private fun check(status: Int) {
        if (status != BluetoothGatt.GATT_SUCCESS) throw LinkException(LinkError.BAD_RESPONSE, status)
    }

    private fun finish(op: Op, status: Int) { waiter?.takeIf { it.op == op }?.done?.complete(status) }

    private fun fail() {
        val e = LinkException(LinkError.NOT_CONNECTED)
        waiter?.done?.completeExceptionally(e)
        pending?.done?.completeExceptionally(e)
    }

    @Suppress("DEPRECATION")
    private fun write(g: BluetoothGatt, c: BluetoothGattCharacteristic, v: ByteArray): Boolean {
        val type = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT // yanitli yazma
        if (Build.VERSION.SDK_INT >= 33) return g.writeCharacteristic(c, v, type) == BluetoothStatusCodes.SUCCESS
        c.writeType = type
        c.value = v
        return g.writeCharacteristic(c)
    }

    @Suppress("DEPRECATION")
    private fun writeCccd(g: BluetoothGatt, d: BluetoothGattDescriptor): Boolean {
        val v = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
        if (Build.VERSION.SDK_INT >= 33) return g.writeDescriptor(d, v) == BluetoothStatusCodes.SUCCESS
        d.value = v
        return g.writeDescriptor(d)
    }

    private val callback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, state: Int) {
            if (state == BluetoothProfile.STATE_CONNECTED) return finish(Op.CONNECT, status)
            if (g !== gatt && gatt != null) return // eski baglantinin gec gelen olayi
            Log.d(TAG, "koptu, durum $status")
            if (waiter?.op == Op.CONNECT) return finish(Op.CONNECT, if (status == 0) -1 else status)
            val was = ready
            ready = false
            rx = null
            gatt = null
            fail()
            runCatching { g.close() }
            if (was) onDisconnect()
        }

        override fun onMtuChanged(g: BluetoothGatt, value: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) mtu = value
            finish(Op.MTU, status)
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) = finish(Op.DISCOVER, status)
        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) =
            finish(Op.WRITE, status)
        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) =
            finish(Op.SUBSCRIBE, status)

        @Deprecated("Android 12 ve oncesi")
        @Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT < 33) receive(c.uuid, c.value ?: return)
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, v: ByteArray) =
            receive(c.uuid, v)
    }

    private fun receive(uuid: UUID, v: ByteArray) {
        if (uuid != TX) return
        for (f in decoder.feed(v)) {
            if (f.type == Msg.IR_EVENT) IrEvent.parse(f.payload)?.let { onEvent(it) }
            else pending?.takeIf { it.id == f.id }?.done?.complete(f)
        }
    }

    private companion object {
        const val TAG = "FlipperLink"
        const val NAME_PREFIX = "SmartIR"
        const val CLIENT_NAME = "Android"
        val SERVICE: UUID = UUID.fromString("8fe5b3d5-2e7f-4a98-2a48-7acc60fe0000")
        val RX: UUID = UUID.fromString("19ed82ae-ed21-4c9d-4145-228e62fe0000") // telefon -> Flipper
        val TX: UUID = UUID.fromString("19ed82ae-ed21-4c9d-4145-228e61fe0000") // Flipper -> telefon
        val CCCD: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }
}

@Suppress("DEPRECATION")
private fun LocationManager.isLocationEnabledCompat(): Boolean =
    if (Build.VERSION.SDK_INT >= 28) isLocationEnabled
    else isProviderEnabled(LocationManager.GPS_PROVIDER) || isProviderEnabled(LocationManager.NETWORK_PROVIDER)
