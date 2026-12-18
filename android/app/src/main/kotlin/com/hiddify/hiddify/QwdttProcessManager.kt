package com.hiddify.hiddify

import android.content.Context
import android.net.ConnectivityManager
import android.net.Uri
import android.provider.Settings
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.Collections

/**
 * Manages embedded libqwdtt.so (makriq-org/qwdtt go_client) processes on Android.
 * Each qwdtt:// or wdtt:// URI is launched in -mode socks on a freshly allocated
 * localhost port so hiddify-core (sing-box) can route traffic through it via a
 * standard SOCKS5 outbound.
 */
object QwdttProcessManager {
    private const val TAG = "QwdttProcessManager"
    private const val BINARY_NAME = "libqwdtt.so"
    private const val DEFAULT_TIMEOUT_MS = 35_000L

    private val lock = Any()
    private val activeProcesses = mutableListOf<ManagedProcess>()

    private data class ManagedProcess(
        val process: Process,
        val socksPort: Int,
        val logBuffer: MutableList<String>,
    )

    data class ParsedQwdttConfig(
        val peer: String,
        val password: String,
        val hashes: String,
        val workers: Int,
        val obfs: String,
        val noDtls: Boolean,
        val turnTransport: String,
        val turnHosts: String,
        val goDns: String,
        val useTeamsAuth: Boolean,
    )

    fun isAvailable(context: Context): Boolean {
        val bin = File(context.applicationInfo.nativeLibraryDir, BINARY_NAME)
        return bin.exists() && bin.canExecute()
    }

    fun stopAll() {
        val toStop: List<ManagedProcess>
        synchronized(lock) {
            toStop = activeProcesses.toList()
            activeProcesses.clear()
        }
        for (mp in toStop) {
            stopProcess(mp.process)
        }
    }

    private fun stopProcess(process: Process) {
        try {
            if (process.isAlive) {
                runCatching {
                    process.outputStream.write("STOP\n".toByteArray())
                    process.outputStream.flush()
                }
                val deadline = System.currentTimeMillis() + 300
                while (process.isAlive && System.currentTimeMillis() < deadline) {
                    Thread.sleep(30)
                }
            }
        } catch (_: Throwable) {
        }
        runCatching { process.destroy() }
        try {
            if (process.isAlive) {
                Thread.sleep(150)
                if (process.isAlive) {
                    process.destroyForcibly()
                }
            }
        } catch (_: Throwable) {
            runCatching { process.destroyForcibly() }
        }
    }

    fun startTunnels(context: Context, uris: List<String>, timeoutMs: Long = DEFAULT_TIMEOUT_MS): List<Int> {
        stopAll()
        if (uris.isEmpty()) return emptyList()

        val binary = File(context.applicationInfo.nativeLibraryDir, BINARY_NAME)
        if (!binary.exists()) {
            throw IllegalStateException("Embedded qwdtt binary not found at ${binary.absolutePath}")
        }
        if (!binary.canExecute()) {
            binary.setExecutable(true, false)
        }

        val workRoot = File(context.cacheDir, "qwdtt").apply { mkdirs() }
        val androidId = runCatching {
            Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: "nova-android"

        val dnsFallback = collectNetworkDns(context)
        val allocatedPorts = mutableListOf<Int>()
        val started = mutableListOf<ManagedProcess>()

        try {
            for ((index, rawUri) in uris.withIndex()) {
                val cfg = parseUri(rawUri)
                val socksPort = allocateFreeTcpPort()
                val listenPort = allocateFreeUdpPort(excludePort = socksPort)

                val instDir = File(workRoot, "inst_$index").apply { mkdirs() }
                val cmd = buildCommand(
                    binaryPath = binary.absolutePath,
                    cfg = cfg,
                    socksPort = socksPort,
                    listenPort = listenPort,
                    androidId = androidId,
                    dnsFallback = dnsFallback,
                    teamsCachePath = File(workRoot, "teams_cache.json").absolutePath,
                )

                Log.i(TAG, "Starting qwdtt #$index peer=${cfg.peer} socks=127.0.0.1:$socksPort listen=127.0.0.1:$listenPort auth=${if (cfg.useTeamsAuth) "teams" else "anonymous"}")

                val process = ProcessBuilder(cmd)
                    .directory(instDir)
                    .redirectErrorStream(true)
                    .start()

                val logBuffer = Collections.synchronizedList(mutableListOf<String>())
                Thread({
                    try {
                        BufferedReader(InputStreamReader(process.inputStream)).use { reader ->
                            var line: String?
                            while (reader.readLine().also { line = it } != null) {
                                val text = line ?: continue
                                Log.d(TAG, "[qwdtt#$index] $text")
                                synchronized(logBuffer) {
                                    if (logBuffer.size >= 60) {
                                        logBuffer.removeAt(0)
                                    }
                                    logBuffer.add(text)
                                }
                            }
                        }
                    } catch (_: Throwable) {
                    }
                }, "qwdtt-log-$index").apply {
                    isDaemon = true
                    start()
                }

                val managed = ManagedProcess(process, socksPort, logBuffer)
                started.add(managed)
                synchronized(lock) {
                    activeProcesses.add(managed)
                }

                waitForSocksReady(managed, timeoutMs)
                allocatedPorts.add(socksPort)
            }
            return allocatedPorts
        } catch (t: Throwable) {
            stopAll()
            throw t
        }
    }

    private fun waitForSocksReady(managed: ManagedProcess, timeoutMs: Long) {
        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            if (!managed.process.isAlive) {
                val exit = runCatching { managed.process.exitValue() }.getOrDefault(-1)
                val tail = synchronized(managed.logBuffer) { managed.logBuffer.takeLast(8).joinToString(" | ") }
                throw IllegalStateException("qwdtt exited early (code $exit): $tail")
            }
            try {
                Socket().use { socket ->
                    socket.connect(InetSocketAddress("127.0.0.1", managed.socksPort), 250)
                }
                Log.i(TAG, "qwdtt SOCKS5 ready on 127.0.0.1:${managed.socksPort}")
                return
            } catch (_: Throwable) {
                // Not listening yet
            }
            Thread.sleep(150)
        }
        val tail = synchronized(managed.logBuffer) { managed.logBuffer.takeLast(8).joinToString(" | ") }
        throw IllegalStateException("Timed out waiting for qwdtt SOCKS5 on 127.0.0.1:${managed.socksPort} (${timeoutMs}ms). Logs: $tail")
    }

    private fun buildCommand(
        binaryPath: String,
        cfg: ParsedQwdttConfig,
        socksPort: Int,
        listenPort: Int,
        androidId: String,
        dnsFallback: String,
        teamsCachePath: String,
    ): List<String> {
        val cmd = mutableListOf(
            binaryPath,
            "-mode", "socks",
            "-socks", "127.0.0.1:$socksPort",
            "-listen", "127.0.0.1:$listenPort",
            "-peer", cfg.peer,
            "-password", cfg.password,
            "-n", cfg.workers.toString(),
            "-device-id", androidId,
            "-captcha-mode", "auto",
            "-go-dns", cfg.goDns,
            "-obfs", cfg.obfs,
            "-turn-transport", cfg.turnTransport,
            "-diag-auto=false",
        )
        if (dnsFallback.isNotEmpty()) {
            cmd.add("-dns-fallback")
            cmd.add(dnsFallback)
        }
        if (cfg.useTeamsAuth) {
            cmd.add("-vk-auth")
            cmd.add("teams")
            cmd.add("-teams-cache")
            cmd.add(teamsCachePath)
        } else {
            cmd.add("-vk-auth")
            cmd.add("anonymous")
            cmd.add("-vk-anon-path")
            cmd.add("vkcalls")
            cmd.add("-vk")
            cmd.add(cfg.hashes)
        }
        if (cfg.noDtls) {
            cmd.add("-notls")
        }
        if (cfg.turnHosts.isNotEmpty()) {
            cmd.add("-turn")
            cmd.add(cfg.turnHosts)
        }
        return cmd
    }

    fun parseUri(rawUri: String): ParsedQwdttConfig {
        val trimmed = rawUri.trim()

        // Legacy wdtt://<server_ip>:<dtls_port>:<wg_port>:<local_port>:<password>:<vk_hash>
        if (trimmed.startsWith("wdtt://", ignoreCase = true) && !trimmed.contains("?")) {
            val body = trimmed.substring(7).substringBefore('#')
            val parts = body.split(":")
            if (parts.size >= 6) {
                val ip = parts[0].trim()
                val dtlsPort = parts[1].trim().ifEmpty { "56000" }
                val password = parts[4].trim()
                val hashes = parts.drop(5).joinToString(":").trim()
                if (ip.isEmpty() || password.isEmpty()) {
                    throw IllegalArgumentException("Invalid legacy wdtt:// link: missing peer or password")
                }
                val useTeams = hashes.isEmpty() || hashes == "-"
                return ParsedQwdttConfig(
                    peer = "$ip:$dtlsPort",
                    password = password,
                    hashes = if (useTeams) "" else hashes,
                    workers = 9,
                    obfs = "audio",
                    noDtls = false,
                    turnTransport = "udp",
                    turnHosts = "",
                    goDns = "yandex",
                    useTeamsAuth = useTeams,
                )
            }
        }

        val normalized = if (trimmed.startsWith("qwdtt:config", ignoreCase = true)) {
            "qwdtt://config" + trimmed.substring("qwdtt:config".length)
        } else {
            trimmed
        }
        val uri = Uri.parse(normalized)

        val peerRaw = (uri.getQueryParameter("peer") ?: uri.getQueryParameter("server") ?: "").trim()
        val hostParam = (uri.getQueryParameter("host") ?: "").trim()
        val dtlsPortParam = (uri.getQueryParameter("dtls_port") ?: uri.getQueryParameter("server_port") ?: "").trim()
        val peer = when {
            hostParam.isNotEmpty() && peerRaw.isNotEmpty() && !peerRaw.contains(":") -> "$hostParam:$peerRaw"
            peerRaw.isNotEmpty() -> ensurePort(peerRaw, dtlsPortParam.toIntOrNull() ?: 56000)
            hostParam.isNotEmpty() -> ensurePort(hostParam, dtlsPortParam.toIntOrNull() ?: 56000)
            !uri.host.isNullOrBlank() && uri.host != "config" -> {
                val port = if (uri.port > 0) uri.port else (dtlsPortParam.toIntOrNull() ?: 56000)
                "${uri.host}:$port"
            }
            else -> ""
        }
        if (peer.isEmpty()) {
            throw IllegalArgumentException("Invalid qwdtt:// link: missing peer")
        }

        val password = (
            uri.getQueryParameter("pass")
                ?: uri.getQueryParameter("password")
                ?: uri.getQueryParameter("pwd")
                ?: ""
            ).trim()
        if (password.isEmpty()) {
            throw IllegalArgumentException("Invalid qwdtt:// link: missing password")
        }

        val hashes = (
            uri.getQueryParameter("hashes")
                ?: uri.getQueryParameter("vk")
                ?: uri.getQueryParameter("vk_hashes")
                ?: uri.getQueryParameter("vkhashes")
                ?: ""
            ).trim()

        val hashCount = hashes.split(",").map { it.trim() }.count { it.isNotEmpty() && it != "-" }
        val useTeams = hashCount == 0
        val workersPerHash = (
            uri.getQueryParameter("workers")
                ?: uri.getQueryParameter("n")
                ?: "9"
            ).toIntOrNull()?.coerceIn(9, 27) ?: 9
        val totalWorkers = (workersPerHash * if (hashCount > 0) hashCount else 1).coerceIn(9, 54)

        val obfs = (uri.getQueryParameter("obfs") ?: "audio").trim().ifEmpty { "audio" }
        val noDtlsRaw = (uri.getQueryParameter("notls") ?: uri.getQueryParameter("no_dtls") ?: "").trim()
        val noDtls = noDtlsRaw == "1" || noDtlsRaw.equals("true", ignoreCase = true)
        val turnTransport = (
            uri.getQueryParameter("turn_transport")
                ?: uri.getQueryParameter("turnTransport")
                ?: "udp"
            ).trim().ifEmpty { "udp" }
        val turnHosts = (uri.getQueryParameter("turn") ?: uri.getQueryParameter("turn_hosts") ?: "").trim()
        val goDns = (uri.getQueryParameter("go_dns") ?: uri.getQueryParameter("dns") ?: "yandex").trim().ifEmpty { "yandex" }

        return ParsedQwdttConfig(
            peer = peer,
            password = password,
            hashes = if (useTeams) "" else hashes,
            workers = totalWorkers,
            obfs = obfs,
            noDtls = noDtls,
            turnTransport = turnTransport,
            turnHosts = turnHosts,
            goDns = goDns,
            useTeamsAuth = useTeams,
        )
    }

    private fun ensurePort(rawPeer: String, defaultPort: Int): String {
        val trimmed = rawPeer.trim()
        if (trimmed.startsWith("[")) {
            return if (trimmed.contains("]:")) trimmed else "$trimmed:$defaultPort"
        }
        return if (trimmed.contains(":")) trimmed else "$trimmed:$defaultPort"
    }

    private fun allocateFreeTcpPort(): Int {
        ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).use { socket ->
            socket.reuseAddress = true
            return socket.localPort
        }
    }

    private fun allocateFreeUdpPort(excludePort: Int): Int {
        repeat(8) {
            DatagramSocket(0, InetAddress.getByName("127.0.0.1")).use { socket ->
                val port = socket.localPort
                if (port != excludePort) return port
            }
        }
        return allocateFreeTcpPort()
    }

    private fun collectNetworkDns(context: Context): String {
        val servers = LinkedHashSet<String>()
        runCatching {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val active = cm?.activeNetwork
            val props = if (active != null) cm.getLinkProperties(active) else null
            props?.dnsServers?.forEach { addr ->
                if (addr is Inet4Address) {
                    val host = addr.hostAddress
                    if (!host.isNullOrBlank() && !host.startsWith("127.")) {
                        servers.add(host)
                    }
                }
            }
        }
        servers.add("1.1.1.1")
        servers.add("8.8.8.8")
        return servers.joinToString(",")
    }
}

class QwdttRunnerHandler(private val context: Context) : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "app.hiddify.com/qwdtt_runner"
    }

    private var channel: MethodChannel? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        scope.cancel()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> {
                result.success(QwdttProcessManager.isAvailable(context))
            }
            "stopAll" -> {
                scope.launch {
                    QwdttProcessManager.stopAll()
                    withContext(Dispatchers.Main) {
                        result.success(null)
                    }
                }
            }
            "startTunnels" -> {
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as? Map<String, Any?>
                val uris = (args?.get("uris") as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
                val timeoutMs = (args?.get("timeoutMs") as? Number)?.toLong() ?: 35_000L
                scope.launch {
                    try {
                        val ports = QwdttProcessManager.startTunnels(context.applicationContext, uris, timeoutMs)
                        withContext(Dispatchers.Main) {
                            result.success(ports)
                        }
                    } catch (t: Throwable) {
                        withContext(Dispatchers.Main) {
                            result.error("QWDTT_START_FAILED", t.message ?: t.toString(), null)
                        }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }
}
