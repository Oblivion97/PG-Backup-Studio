package io.github.oblivion97.pgbackupstudio

import android.net.VpnService
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import android.system.StructPollfd
import java.io.EOFException
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocket
import javax.net.ssl.X509TrustManager

/** What the sign-in in lib/core/vpn.dart found out. */
class FortiPlan(
    val name: String,
    val host: String,
    val port: Int,
    /** SHA-256 of the gateway's certificate, checked during the sign-in. */
    val pin: String,
    val cookie: String,
    val address: String,
    val dns: List<String>,
    val domains: List<String>,
    val routes: List<String>,
    val everything: Boolean,
    /** Otherwise only this app uses the tunnel. */
    val wholePhone: Boolean,
)

/**
 * A Fortinet SSL VPN tunnel: PPP frames in a TLS connection, each behind six bytes
 * (length with header, 0x5050, length). Calls [up] once, then [down] once; or only [down].
 */
class FortiTunnel(
    private val service: VpnService,
    private val plan: FortiPlan,
    private val up: () -> Unit,
    private val down: (String) -> Unit,
) {
    private val magic = ByteArray(4).also { SecureRandom().nextBytes(it) }
    private val timer = Executors.newScheduledThreadPool(2)
    private val lock = Any()
    @Volatile private var ended = false
    /** The bare connection: closing it also ends a stuck write. */
    @Volatile private var raw: Socket? = null
    private var out: OutputStream? = null
    private var tun: ParcelFileDescriptor? = null
    private var tunOut: FileOutputStream? = null
    @Volatile private var heard = now()
    @Volatile private var frames = 0

    /** One PPP protocol: our request until it is accepted, and theirs. */
    private inner class Talk(val protocol: Int, val wish: LinkedHashMap<Int, ByteArray>) {
        var id = 0
        var ours = false
        var theirs = false
        val open get() = ours && theirs

        fun ask() {
            id = (id + 1) and 255
            control(protocol, 1, id, options(wish))
        }
    }

    private val lcp = Talk(LCP, linkedMapOf(1 to short(MTU), 5 to magic))
    private val ipcp = Talk(IPCP, linkedMapOf(3 to ip(plan.address), 129 to ByteArray(4), 131 to ByteArray(4)))

    fun start() {
        Thread({ run() }, "vpn-in").start()
    }

    /** Ends without a call to [down]. */
    fun stop() {
        synchronized(lock) {
            if (ended) return
            ended = true
        }
        clean()
    }

    private fun fail(why: String) {
        synchronized(lock) {
            if (ended) return
            ended = true
        }
        val stage = when {
            tun != null -> ""
            raw?.isConnected != true -> " (Tunnel step 1: connect)"
            !lcp.open -> " (Tunnel step 2: link, ours ${lcp.ours}, theirs ${lcp.theirs}, frames $frames)"
            !ipcp.open -> " (Tunnel step 3: address, ours ${ipcp.ours}, theirs ${ipcp.theirs}, frames $frames)"
            else -> " (Tunnel step 4: Android)"
        }
        clean()
        down(why + stage)
    }

    private fun clean() {
        timer.shutdownNow()
        // Closing the interface first: from here on nothing leaves through the tunnel.
        try { tun?.close() } catch (_: IOException) {}
        Thread({
            try { raw?.close() } catch (_: IOException) {}
            // The gateway keeps the session, and maybe a licence, until it is told.
            try {
                connect().use {
                    it.soTimeout = 5000
                    it.outputStream.write(request("/remote/logout"))
                    it.inputStream.read()
                }
            } catch (_: Exception) {}
        }, "vpn-logout").start()
    }

    private fun run() {
        try {
            val s = connect { raw = it }
            synchronized(lock) {
                if (ended) { raw?.close(); return }
                out = s.outputStream
            }
            s.outputStream.write(request("/remote/sslvpn-tunnel"))
            // The gateway says nothing until it hears PPP.
            lcp.ask()
            val begun = now()
            timer.scheduleWithFixedDelay({ tick() }, 3, 3, TimeUnit.SECONDS)
            // On its own: a stuck connection can hold up everything that writes.
            timer.scheduleWithFixedDelay({ watch(begun) }, 3, 3, TimeUnit.SECONDS)
            read(s.inputStream)
        } catch (e: EOFException) {
            fail("The VPN server ended the connection.")
        } catch (e: IOException) {
            fail(e.message?.takeIf { e is Refused } ?: "The connection to the VPN server was lost${if (tun == null) ": ${e.message}" else ""}.")
        } catch (e: Exception) {
            fail("The VPN stopped: ${e.message ?: e.javaClass.simpleName}")
        }
    }

    private class Refused(why: String) : IOException(why)

    /** Outside the tunnel, and only to the server that was checked during the sign-in. */
    private fun connect(use: (Socket) -> Unit = {}): SSLSocket {
        val plain = Socket()
        use(plain)
        try {
            // Only a bound socket exists for the system, and only such a one can be protected.
            plain.bind(null)
            if (!service.protect(plain)) throw Refused("Android did not let the VPN connect.")
            plain.tcpNoDelay = true
            plain.connect(InetSocketAddress(plan.host, plan.port), 15000)
            plain.soTimeout = 15000
            val only = object : X509TrustManager {
                override fun checkClientTrusted(chain: Array<X509Certificate>, type: String) = throw CertificateException()
                override fun checkServerTrusted(chain: Array<X509Certificate>, type: String) {
                    val sha = MessageDigest.getInstance("SHA-256").digest(chain[0].encoded).joinToString("") { "%02x".format(it) }
                    if (sha != plan.pin) throw CertificateException("Another certificate than during the sign-in.")
                }
                override fun getAcceptedIssuers() = emptyArray<X509Certificate>()
            }
            val tls = SSLContext.getInstance("TLS").apply { init(null, arrayOf(only), null) }
            val s = tls.socketFactory.createSocket(plain, plan.host, plan.port, true) as SSLSocket
            s.startHandshake()
            s.soTimeout = 0
            return s
        } catch (e: Exception) {
            plain.close()
            throw e
        }
    }

    private fun request(path: String) =
        "GET $path HTTP/1.1\r\nHost: ${plan.host}:${plan.port}\r\nUser-Agent: Mozilla/5.0 SV1\r\nCookie: SVPNCOOKIE=${plan.cookie}\r\n\r\n".toByteArray()

    private fun watch(begun: Long) {
        if (tun == null && now() - begun > 30_000) fail("The VPN server did not set up the tunnel in time.")
        if (now() - heard > 45_000) fail("The VPN server does not answer any more.")
    }

    private fun tick() {
        try {
            when {
                !lcp.open -> if (!lcp.ours) lcp.ask()
                !ipcp.open -> if (!ipcp.ours) ipcp.ask()
                now() - heard > 15_000 -> control(LCP, 9, 0, magic)
            }
        } catch (e: IOException) {
            fail("The connection to the VPN server was lost.")
        }
    }

    // ------------------------------------------------------------ frames

    private fun read(input: InputStream) {
        val head = ByteArray(6)
        while (!ended) {
            fill(input, head, 6)
            if (String(head, 0, 5, Charsets.ISO_8859_1) == "HTTP/") {
                val more = ByteArray(200)
                val n = input.read(more).coerceAtLeast(0)
                val code = Regex("\\s(\\d{3})\\s").find(String(head, Charsets.ISO_8859_1) + String(more, 0, n, Charsets.ISO_8859_1))?.groupValues?.get(1)
                throw Refused("The VPN server refused the tunnel${if (code == null) "" else " (code $code)"}. Your account may not allow it.")
            }
            val size = u16(head, 4)
            if (u16(head, 2) != 0x5050 || u16(head, 0) != size + 6) throw Refused("The VPN server sent something that is not a tunnel.")
            val frame = ByteArray(size)
            fill(input, frame, size)
            heard = now()
            frames++
            take(frame)
        }
    }

    private fun fill(input: InputStream, to: ByteArray, size: Int) {
        var at = 0
        while (at < size) {
            val n = input.read(to, at, size - at)
            if (n < 0) throw EOFException()
            at += n
        }
    }

    private fun take(f: ByteArray) {
        var at = if (f.size >= 2 && f[0] == 0xFF.toByte() && f[1] == 3.toByte()) 2 else 0
        if (at >= f.size) return
        var protocol = f[at++].toInt() and 255
        if (protocol and 1 == 0) {
            if (at >= f.size) return
            protocol = protocol shl 8 or (f[at++].toInt() and 255)
        }
        when (protocol) {
            IPV4 -> tunOut?.let { if (at < f.size) try { it.write(f, at, f.size - at) } catch (e: IOException) { if (!ended) throw e } }
            LCP, IPCP -> {
                if (f.size - at < 4) return
                val size = u16(f, at + 2)
                if (size < 4 || size > f.size - at) return
                hear(if (protocol == LCP) lcp else ipcp, f[at].toInt(), f[at + 1].toInt() and 255, f.copyOfRange(at + 4, at + size))
            }
            // IPv6 and compression are not used.
            else -> if (lcp.open) control(LCP, 8, nextId(), short(protocol) + f.copyOfRange(at, f.size))
        }
    }

    private var ids = 0
    private fun nextId(): Int { ids = (ids + 1) and 255; return ids }

    private fun hear(t: Talk, code: Int, id: Int, data: ByteArray) {
        when (code) {
            1 -> { // They ask.
                val asked = read(data) ?: return
                val fine = if (t === lcp) setOf(1, 2, 5, 7, 8) else setOf(3)
                val not = asked.filter { it.first !in fine }
                if (not.isEmpty()) {
                    control(t.protocol, 2, id, data)
                    t.theirs = true
                } else {
                    control(t.protocol, 4, id, not.fold(ByteArray(0)) { a, o -> a + option(o.first, o.second) })
                }
            }
            2 -> if (id == t.id) t.ours = true
            3 -> if (id == t.id) { // They suggest other values.
                for ((k, v) in read(data) ?: return) {
                    if (t === ipcp && k in setOf(3, 129, 131) && v.size == 4 || t === lcp && k == 1 && v.size == 2) t.wish[k] = v
                }
                t.ask()
            }
            4 -> if (id == t.id) { // They do not know these.
                for ((k, _) in read(data) ?: return) t.wish.remove(k)
                if (t === ipcp && 3 !in t.wish) throw Refused("The VPN server gave this phone no address.")
                t.ask()
            }
            5 -> {
                control(t.protocol, 6, id, ByteArray(0))
                throw Refused("The VPN server ended the tunnel.")
            }
            8 -> if (t === lcp && data.size >= 2 && u16(data, 0) == IPCP) throw Refused("The VPN server offers no IPv4 tunnel.")
            9 -> if (t === lcp && lcp.open) control(LCP, 10, id, magic + data.drop(4).toByteArray())
        }
        if (t === lcp && lcp.open && ipcp.id == 0) ipcp.ask()
        if (lcp.open && ipcp.open && tun == null) establish()
    }

    private fun establish() {
        val address = InetAddress.getByAddress(ipcp.wish[3]!!)
        if (address.isAnyLocalAddress) throw Refused("The VPN server gave this phone no address.")
        val b = service.Builder().setSession(plan.name).setMtu(MTU).setBlocking(true).addAddress(address, 32)
        if (!plan.wholePhone) b.addAllowedApplication(service.packageName)
        for (r in plan.routes) r.split("/").let { b.addRoute(it[0], it[1].toInt()) }
        val dns = plan.dns.ifEmpty { listOfNotNull(ipcp.wish[129], ipcp.wish[131]).filter { x -> x.any { it != 0.toByte() } }.map { InetAddress.getByAddress(it).hostAddress!! } }
        for (d in dns) b.addDnsServer(d).addRoute(d, 32)
        for (d in plan.domains) b.addSearchDomain(d)
        // Without this, Android would block IPv6 although the VPN does not ask for it.
        if (!plan.everything) b.allowFamily(OsConstants.AF_INET6)
        val fd = b.establish() ?: throw Refused("Android did not start the VPN.")
        synchronized(lock) {
            if (ended) { fd.close(); return }
            tun = fd
            tunOut = FileOutputStream(fd.fileDescriptor)
        }
        Thread({ send(fd) }, "vpn-out").start()
        up()
    }

    private fun send(fd: ParcelFileDescriptor) {
        try {
            val input = FileInputStream(fd.fileDescriptor)
            val poll = arrayOf(StructPollfd().apply { this.fd = fd.fileDescriptor; events = OsConstants.POLLIN.toShort() })
            val packet = ByteArray(MTU + 100)
            while (!ended) {
                // A plain read would not notice that the interface was closed.
                if (Os.poll(poll, 2000) == 0) continue
                if (ended) return
                val n = input.read(packet)
                if (n > 0 && packet[0].toInt() shr 4 == 4) frame(IPV4, packet, n)
            }
        } catch (e: IOException) {
            fail("The connection to the VPN server was lost.")
        } catch (e: ErrnoException) {
            fail("Android closed the VPN.")
        }
    }

    private fun control(protocol: Int, code: Int, id: Int, data: ByteArray) {
        val m = byteArrayOf(code.toByte(), id.toByte()) + short(data.size + 4) + data
        frame(protocol, m, m.size)
    }

    private fun frame(protocol: Int, data: ByteArray, size: Int) {
        val b = ByteBuffer.allocate(size + 10)
        b.putShort((size + 10).toShort()).putShort(0x5050).putShort((size + 4).toShort())
        b.put(0xFF.toByte()).put(3).putShort(protocol.toShort()).put(data, 0, size)
        val o = out ?: return
        synchronized(o) { o.write(b.array()); o.flush() }
    }

    private companion object {
        const val LCP = 0xC021
        const val IPCP = 0x8021
        const val IPV4 = 0x0021
        const val MTU = 1354

        fun now() = android.os.SystemClock.elapsedRealtime()
        fun u16(b: ByteArray, at: Int) = (b[at].toInt() and 255 shl 8) or (b[at + 1].toInt() and 255)
        fun short(v: Int) = byteArrayOf((v shr 8).toByte(), v.toByte())
        fun ip(s: String): ByteArray = s.split(".").map { it.toInt().toByte() }.toByteArray()
        fun option(k: Int, v: ByteArray) = byteArrayOf(k.toByte(), (v.size + 2).toByte()) + v
        fun options(o: Map<Int, ByteArray>) = o.entries.fold(ByteArray(0)) { a, e -> a + option(e.key, e.value) }

        /** Null when the list is damaged. */
        fun read(b: ByteArray): List<Pair<Int, ByteArray>>? {
            val list = mutableListOf<Pair<Int, ByteArray>>()
            var at = 0
            while (at < b.size) {
                if (at + 2 > b.size) return null
                val size = b[at + 1].toInt() and 255
                if (size < 2 || at + size > b.size) return null
                list += (b[at].toInt() and 255) to b.copyOfRange(at + 2, at + size)
                at += size
            }
            return list
        }
    }
}
