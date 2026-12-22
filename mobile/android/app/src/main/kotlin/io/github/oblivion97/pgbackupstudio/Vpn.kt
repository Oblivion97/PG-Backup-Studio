package io.github.oblivion97.pgbackupstudio

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import com.wireguard.android.backend.BackendException
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.BadConfigException
import com.wireguard.config.Config
import com.wireguard.config.Interface
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.Executors

/** The one VPN of the app. It lives as long as the app is open, and a set time in the background. */
object Vpn {
    private val main = Handler(Looper.getMainLooper())
    private val work = Executors.newSingleThreadExecutor()

    /** Told when a running VPN ends without [stop] from the app's own screen. */
    var onDown: ((String) -> Unit)? = null

    private var running: Running? = null
    private var wireguard: GoBackend? = null
    var idleMinutes = 30
        set(value) {
            field = value
            leftAt?.let { away -> app?.let { schedule(it, away) } }
        }
    private var leftAt: Long? = null
    private var app: Context? = null

    private class Running(val end: () -> Unit) {
        var up = false
        var done: ((String?, String?) -> Unit)? = null
    }

    /** Calls [done] once with a remark, or with an error. All of this runs on the main thread. */
    fun start(context: Context, args: Map<String, Any?>, done: (note: String?, error: String?) -> Unit) {
        val c = context.applicationContext
        app = c
        end("")
        if (args["kind"] == "wireguard") wireguard(c, args["config"] as String, args["wholePhone"] as Boolean, done) else fortinet(c, args, done)
        c.startService(Intent(c, VpnGuard::class.java))
    }

    fun stop() = end("")

    /** Ends the VPN and says why, if there is a reason that the user should read. */
    fun end(why: String) {
        val r = running ?: return
        running = null
        app?.let {
            cancel(it)
            it.stopService(Intent(it, VpnGuard::class.java))
        }
        r.end()
        if (r.up) { if (why.isNotEmpty()) onDown?.invoke(why) } else r.done?.invoke(null, why.ifEmpty { "Cancelled." })
        r.done = null
    }

    private fun isUp(r: Running, note: String?) {
        if (running !== r || r.up) return
        r.up = true
        r.done?.invoke(note, null)
        r.done = null
    }

    // ------------------------------------------------------------ Fortinet

    @Suppress("UNCHECKED_CAST")
    private fun fortinet(c: Context, a: Map<String, Any?>, done: (String?, String?) -> Unit) {
        val plan = FortiPlan(
            a["name"] as String, a["host"] as String, a["port"] as Int, a["pin"] as String, a["cookie"] as String, a["address"] as String,
            a["dns"] as List<String>, a["domains"] as List<String>, a["routes"] as List<String>, a["everything"] as Boolean, a["wholePhone"] as Boolean,
        )
        val r = Running { FortiService.stop(c) }
        r.done = done
        running = r
        FortiService.start(c, plan, { main.post { isUp(r, null) } }, { why -> main.post { if (running === r) end(why) } })
    }

    // ------------------------------------------------------------ WireGuard

    private class Line(val down: () -> Unit) : Tunnel {
        override fun getName() = "pgstudio"
        override fun onStateChange(state: Tunnel.State) { if (state == Tunnel.State.DOWN) down() }
    }

    private fun wireguard(c: Context, text: String, wholePhone: Boolean, done: (String?, String?) -> Unit) {
        lateinit var r: Running
        val line = Line { main.post { if (running === r) end("Android or another VPN app ended the VPN.") } }
        val backend = wireguard ?: GoBackend(c).also { wireguard = it }
        r = Running { work.execute { try { backend.setState(line, Tunnel.State.DOWN, null) } catch (_: Exception) {} } }
        r.done = done
        running = r
        work.execute {
            try {
                val config = scoped(Config.parse(text.byteInputStream()), if (wholePhone) null else c.packageName)
                backend.setState(line, Tunnel.State.UP, config)
                val note = if (answers(backend, line, config)) null else "WireGuard is on, but its server has not answered yet. Check the configuration if a database cannot be reached."
                main.post { isUp(r, note) }
            } catch (e: Exception) {
                val why = when (e) {
                    is BadConfigException -> "The WireGuard configuration has a mistake in ${e.section.getName()}, ${e.location.getName()}: ${e.reason.name.lowercase().replace('_', ' ')}."
                    is BackendException -> "WireGuard did not start: ${e.reason.name.lowercase().replace('_', ' ')}."
                    else -> "WireGuard did not start: ${e.message ?: e.javaClass.simpleName}."
                }
                main.post { if (running === r) end(why) }
            }
        }
    }

    /** With [only] a single app uses the tunnel; the app settings of the configuration itself do not count. */
    private fun scoped(c: Config, only: String?): Config {
        val i = c.`interface`
        val b = Interface.Builder().addAddresses(i.addresses).addDnsServers(i.dnsServers).addDnsSearchDomains(i.dnsSearchDomains).setKeyPair(i.keyPair)
        if (only != null) b.includeApplication(only)
        i.listenPort.ifPresent { b.setListenPort(it) }
        i.mtu.ifPresent { b.setMtu(it) }
        return Config.Builder().setInterface(b.build()).addPeers(c.peers).build()
    }

    /**
     * WireGuard says nothing by itself, so small packets make it greet the server. More than one:
     * Android may need a moment before the app's traffic goes through the new tunnel.
     */
    private fun answers(backend: GoBackend, line: Tunnel, c: Config): Boolean {
        repeat(12) {
            for (p in c.peers) {
                val to = p.allowedIps.firstOrNull()?.address?.address ?: continue
                // The first address of a network can stand for the network itself; the next one is a host.
                if (to.last().toInt() and 1 == 0) to[to.size - 1] = (to.last() + 1).toByte()
                try { DatagramSocket().use { it.send(DatagramPacket(ByteArray(1), 1, InetAddress.getByAddress(to), 9)) } } catch (_: Exception) {}
            }
            Thread.sleep(500)
            val s = backend.getStatistics(line)
            if (c.peers.any { p -> (s.peer(p.publicKey)?.latestHandshakeEpochMillis() ?: 0) > 0 }) return true
        }
        return false
    }

    // ------------------------------------------------------------ in the background

    fun left(context: Context) {
        val now = SystemClock.elapsedRealtime()
        leftAt = now
        schedule(context.applicationContext, now)
    }

    fun back(context: Context) {
        check()
        leftAt = null
        cancel(context.applicationContext)
    }

    /** Ends the VPN when the time is over. */
    fun check() {
        val away = leftAt ?: return
        if (running == null || idleMinutes == 0) return
        if (SystemClock.elapsedRealtime() - away >= idleMinutes * 60_000L) {
            end("The VPN was disconnected after $idleMinutes ${if (idleMinutes == 1) "minute" else "minutes"} in the background.")
        }
    }

    // The handler is exact but stands still while the phone sleeps; the alarm wakes it, perhaps a little late.
    private val tick = object : Runnable {
        override fun run() {
            check()
            if (running != null && leftAt != null) main.postDelayed(this, 20_000)
        }
    }

    private fun schedule(c: Context, away: Long) {
        cancel(c)
        if (running == null || idleMinutes == 0) return
        main.postDelayed(tick, 1000)
        c.getSystemService(AlarmManager::class.java).setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, away + idleMinutes * 60_000L, alarm(c))
    }

    private fun cancel(c: Context) {
        main.removeCallbacks(tick)
        c.getSystemService(AlarmManager::class.java).cancel(alarm(c))
    }

    private fun alarm(c: Context) =
        PendingIntent.getBroadcast(c, 0, Intent(c, VpnAlarm::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
}

class VpnAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Vpn.check()
}

/** Only here to hear that the app was swiped away. */
class VpnGuard : Service() {
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int) = START_NOT_STICKY
    override fun onTaskRemoved(rootIntent: Intent?) {
        Vpn.end("")
        stopSelf()
    }
}

class FortiService : VpnService() {
    private var tunnel: FortiTunnel? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = next
        next = null
        if (n == null) stopSelf() else {
            tunnel?.stop()
            tunnel = FortiTunnel(this, n.plan, n.up, n.down).also { it.start() }
            current = this
        }
        return START_NOT_STICKY
    }

    /** The user turned the VPN off in Android's settings, or started another one. */
    override fun onRevoke() {
        Vpn.end("Android or another VPN app ended the VPN.")
        super.onRevoke()
    }

    override fun onDestroy() {
        tunnel?.stop()
        tunnel = null
        if (current === this) current = null
        super.onDestroy()
    }

    private class Next(val plan: FortiPlan, val up: () -> Unit, val down: (String) -> Unit)

    companion object {
        // Kept in memory: an Intent would pass the session cookie through the system.
        private var next: Next? = null
        private var current: FortiService? = null

        fun start(c: Context, plan: FortiPlan, up: () -> Unit, down: (String) -> Unit) {
            next = Next(plan, up, down)
            c.startService(Intent(c, FortiService::class.java))
        }

        fun stop(c: Context) {
            next = null
            current?.let { it.tunnel?.stop(); it.tunnel = null }
            c.stopService(Intent(c, FortiService::class.java))
        }
    }
}
