package com.core360.core360

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Log
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * "Focus Shield": a local DNS filter built on VpnService. No traffic leaves the phone through us except DNS lookups,
 * which are answered locally (blocked) or forwarded to Cloudflare for Families (1.1.1.3), which also blocks adult sites.
 *
 * Only the virtual DNS server address is routed into the tunnel, so browsing and app traffic flow normally.
 * Android allows one VPN at a time: if another VPN app (e.g. a proxy/VPN bypass app) takes over, [onRevoke] fires
 * and we warn the user. Setting this app as "Always-on VPN" restarts the shield after reboots.
 */
class FocusShieldVpnService : VpnService() {

    private var tun: ParcelFileDescriptor? = null
    private val running = AtomicBoolean(false)
    private val workers = Executors.newFixedThreadPool(4)
    private var reader: Thread? = null
    @Volatile private var rules = BlockRules.empty()

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopShield(userStopped = true)
            return START_NOT_STICKY
        }
        // Started by the app, or by the system for Always-on VPN (SERVICE_INTERFACE action).
        rules = BlockRules.load(this)
        if (!running.get()) startShield()
        return START_STICKY
    }

    private fun startShield() {
        val builder = Builder()
            .setSession("Core360 Focus Shield")
            .addAddress(TUN_ADDRESS, 32)
            .addDnsServer(DNS_ADDRESS)
            .addRoute(DNS_ADDRESS, 32)
            .setBlocking(true)
            .setConfigureIntent(openAppIntent())
        if (Build.VERSION.SDK_INT >= 29) builder.setMetered(false)
        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: Exception) {
        }
        val fd = try {
            builder.establish()
        } catch (e: Exception) {
            Log.w(TAG, "establish failed", e)
            null
        } ?: run {
            stopSelf()
            return
        }
        tun = fd
        running.set(true)
        prefs(this).edit().putBoolean(KEY_ACTIVE, true).apply()
        reader = Thread({ readLoop(fd) }, "focus-shield").also { it.start() }
    }

    private fun readLoop(fd: ParcelFileDescriptor) {
        val input = FileInputStream(fd.fileDescriptor)
        val output = FileOutputStream(fd.fileDescriptor)
        val buffer = ByteArray(32767)
        while (running.get()) {
            val length = try {
                input.read(buffer)
            } catch (_: Exception) {
                break
            }
            if (length <= 0) continue
            val packet = buffer.copyOf(length)
            val query = DnsPacket.parseQuery(packet) ?: continue
            if (rules.isBlocked(query.domain)) {
                writeSafely(output, DnsPacket.reply(packet, query, DnsPacket.blockedAnswer(query)))
            } else {
                workers.execute { forward(packet, query, output) }
            }
        }
    }

    private fun forward(packet: ByteArray, query: DnsPacket.Query, output: FileOutputStream) {
        for (upstream in UPSTREAMS) {
            try {
                DatagramSocket().use { socket ->
                    protect(socket)
                    socket.soTimeout = 4000
                    val address = InetAddress.getByName(upstream)
                    socket.send(DatagramPacket(query.payload, query.payload.size, address, 53))
                    val response = ByteArray(4096)
                    val received = DatagramPacket(response, response.size)
                    socket.receive(received)
                    writeSafely(output, DnsPacket.reply(packet, query, response.copyOf(received.length)))
                    return
                }
            } catch (_: Exception) {
                // Try the next upstream server.
            }
        }
    }

    private fun writeSafely(output: FileOutputStream, bytes: ByteArray) {
        synchronized(output) {
            try {
                output.write(bytes)
            } catch (_: Exception) {
            }
        }
    }

    override fun onRevoke() {
        // Another VPN app took over, or the user disconnected us from system settings.
        stopShield(userStopped = false)
        notifyShieldOff()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopShield(userStopped = false)
        workers.shutdownNow()
        super.onDestroy()
    }

    private fun stopShield(userStopped: Boolean) {
        running.set(false)
        try {
            tun?.close()
        } catch (_: Exception) {
        }
        tun = null
        reader?.interrupt()
        reader = null
        prefs(this).edit().putBoolean(KEY_ACTIVE, false).apply()
        if (userStopped) stopSelf()
    }

    private fun openAppIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).setAction(es.antonborri.home_widget.HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION).setData(android.net.Uri.parse("core360://recovery"))
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
        return PendingIntent.getActivity(this, 1, intent, flags)
    }

    private fun notifyShieldOff() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Focus Shield", NotificationManager.IMPORTANCE_HIGH))
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) android.app.Notification.Builder(this, CHANNEL) else android.app.Notification.Builder(this)
        val notification = builder
            .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
            .setContentTitle("Focus Shield is off")
            .setContentText("Another VPN app replaced it or it was disconnected. Tap to turn it back on.")
            .setContentIntent(openAppIntent())
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            // Notifications not allowed (Android 13+ without permission).
        }
    }

    companion object {
        private const val TAG = "FocusShield"
        const val ACTION_STOP = "com.core360.core360.FOCUS_SHIELD_STOP"
        private const val TUN_ADDRESS = "10.215.173.1"
        const val DNS_ADDRESS = "10.215.173.53"
        private val UPSTREAMS = listOf("1.1.1.3", "1.0.0.3")
        private const val CHANNEL = "focus_shield"
        private const val NOTIFICATION_ID = 7301
        const val KEY_ACTIVE = "active"

        fun prefs(context: Context) = context.getSharedPreferences("focus_shield", Context.MODE_PRIVATE)
    }
}

/** Domain rules: built-in adult list and keywords, optional social-media list, and the user's own domains. */
class BlockRules(private val domains: Set<String>, private val keywords: List<String>) {

    fun isBlocked(domain: String): Boolean {
        val d = domain.lowercase().trimEnd('.')
        if (d.isEmpty()) return false
        var candidate = d
        while (true) {
            if (candidate in domains) return true
            val dot = candidate.indexOf('.')
            if (dot < 0) break
            candidate = candidate.substring(dot + 1)
        }
        return keywords.any { d.contains(it) }
    }

    companion object {
        fun empty() = BlockRules(emptySet(), emptyList())

        fun load(context: Context): BlockRules {
            val p = FocusShieldVpnService.prefs(context)
            val set = HashSet<String>(ADULT)
            set += BYPASS
            if (p.getBoolean("blockSocial", true)) set += SOCIAL
            p.getString("customDomains", "")!!.split('\n', ',', ' ').map { it.trim().lowercase().removePrefix("www.") }.filter { it.contains('.') }.forEach { set += it }
            return BlockRules(set, KEYWORDS)
        }

        /** Substrings that only appear in adult hostnames (chosen to avoid words like "essex" or "middlesex"). */
        private val KEYWORDS = listOf("porn", "xvideo", "xnxx", "xhamster", "hentai", "redtube", "youporn", "brazzers", "chaturbate", "onlyfans", "stripchat", "camsoda", "livejasmin", "bongacams", "spankbang", "eporner", "rule34", "nsfw", "fapello", "sexvid", "xxxvideo")

        private val ADULT = setOf(
            "pornhub.com", "xvideos.com", "xnxx.com", "xhamster.com", "redtube.com", "youporn.com", "tube8.com", "spankbang.com",
            "eporner.com", "txxx.com", "hqporner.com", "beeg.com", "tnaflix.com", "motherless.com", "porntrex.com", "thumbzilla.com",
            "chaturbate.com", "stripchat.com", "onlyfans.com", "fansly.com", "manyvids.com", "clips4sale.com", "livejasmin.com",
            "bongacams.com", "camsoda.com", "cam4.com", "myfreecams.com", "erome.com", "fapello.com", "thothub.to", "coomer.su",
            "kemono.su", "nhentai.net", "hanime.tv", "rule34.xxx", "e-hentai.org", "literotica.com", "brazzers.com", "bangbros.com",
            "realitykings.com", "naughtyamerica.com", "mydesi.net", "desixnxx.net", "antarvasna.com", "freesexkahani.com", "aagmaal.com",
        )

        /** Social sites the user chose to block entirely (adult content is easy to reach there). */
        private val SOCIAL = setOf("x.com", "twitter.com", "twimg.com", "t.co", "reddit.com", "redd.it", "redditmedia.com", "tumblr.com")

        /**
         * Encrypted-DNS and proxy endpoints that would bypass the filter. "use-application-dns.net" is Firefox's canary:
         * answering it with NXDOMAIN tells Firefox to keep using system DNS.
         */
        private val BYPASS = setOf(
            "use-application-dns.net", "dns.google", "dns.google.com", "mozilla.cloudflare-dns.com", "chrome.cloudflare-dns.com",
            "doh.opendns.com", "dns.quad9.net", "dns.adguard.com", "dns.adguard-dns.com", "doh.cleanbrowsing.org", "dns.nextdns.io",
            "ultrasurf.us", "ultrareach.com", "psiphon.ca", "psiphon3.com",
        )
    }
}

/** Minimal IPv4/UDP/DNS handling for queries sent to the virtual DNS server. */
object DnsPacket {
    class Query(val domain: String, val qType: Int, val payload: ByteArray, val questionEnd: Int, val ipHeaderLength: Int)

    fun parseQuery(p: ByteArray): Query? {
        if (p.size < 28 || (p[0].toInt() shr 4) != 4 || p[9].toInt() != 17) return null
        val ihl = (p[0].toInt() and 0x0F) * 4
        if (p.size < ihl + 8 + 12) return null
        val dstPort = u16(p, ihl + 2)
        if (dstPort != 53) return null
        val udpLength = u16(p, ihl + 4)
        val payloadEnd = minOf(p.size, ihl + udpLength)
        val payload = p.copyOfRange(ihl + 8, payloadEnd)
        if (payload.size < 12 || u16(payload, 4) < 1) return null
        // Read the first question name.
        val name = StringBuilder()
        var i = 12
        while (i < payload.size) {
            val len = payload[i].toInt() and 0xFF
            if (len == 0) {
                i++
                break
            }
            if (len and 0xC0 != 0 || i + 1 + len > payload.size) return null
            if (name.isNotEmpty()) name.append('.')
            for (k in 1..len) name.append((payload[i + k].toInt() and 0xFF).toChar())
            i += len + 1
        }
        if (i + 4 > payload.size) return null
        return Query(name.toString(), u16(payload, i), payload, i + 4, ihl)
    }

    /** NXDOMAIN answer to a blocked query: header + original question only. */
    fun blockedAnswer(q: Query): ByteArray {
        val out = q.payload.copyOfRange(0, q.questionEnd)
        val rd = out[2].toInt() and 0x01
        out[2] = (0x80 or rd).toByte() // QR=1, opcode 0, RD copied
        out[3] = 0x83.toByte() // RA=1, RCODE=3 (NXDOMAIN)
        out[6] = 0; out[7] = 0 // ANCOUNT
        out[8] = 0; out[9] = 0 // NSCOUNT
        out[10] = 0; out[11] = 0 // ARCOUNT
        return out
    }

    /** Wraps a DNS payload into an IPv4/UDP packet addressed back to the original sender. */
    fun reply(request: ByteArray, q: Query, dns: ByteArray): ByteArray {
        val ihl = 20
        val total = ihl + 8 + dns.size
        val out = ByteArray(total)
        out[0] = 0x45
        put16(out, 2, total)
        put16(out, 4, 0)
        out[6] = 0x40 // don't fragment
        out[8] = 64 // TTL
        out[9] = 17 // UDP
        System.arraycopy(request, 16, out, 12, 4) // src = original dst
        System.arraycopy(request, 12, out, 16, 4) // dst = original src
        put16(out, 10, checksum(out, 0, ihl))
        val reqIhl = q.ipHeaderLength
        put16(out, ihl, u16(request, reqIhl + 2)) // src port = 53
        put16(out, ihl + 2, u16(request, reqIhl)) // dst port = client port
        put16(out, ihl + 4, 8 + dns.size)
        put16(out, ihl + 6, 0) // UDP checksum optional for IPv4
        System.arraycopy(dns, 0, out, ihl + 8, dns.size)
        return out
    }

    private fun u16(b: ByteArray, o: Int) = ((b[o].toInt() and 0xFF) shl 8) or (b[o + 1].toInt() and 0xFF)

    private fun put16(b: ByteArray, o: Int, v: Int) {
        b[o] = (v shr 8).toByte()
        b[o + 1] = v.toByte()
    }

    private fun checksum(b: ByteArray, offset: Int, length: Int): Int {
        var sum = 0L
        var i = offset
        while (i < offset + length) {
            sum += u16(b, i)
            i += 2
        }
        while (sum shr 16 != 0L) sum = (sum and 0xFFFF) + (sum shr 16)
        return (sum.inv() and 0xFFFF).toInt()
    }
}
