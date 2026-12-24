package com.fallahibagaskara.museswitcher

import android.util.Base64
import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory

/**
 * Upstream v1.9.4 Android loopback auth relay, adapted to the fork:
 * WebView ProxyConfig cannot send proxy username/password (SOCKS5
 * auth never reaches the proxy), so an authenticated account proxy
 * is bridged through a 127.0.0.1 HTTP/CONNECT relay that adds the
 * credentials upstream. Fail-closed: if the relay cannot start,
 * prepareProxyFor returns false and nothing loads direct.
 */
data class RelayUpstream(
    val scheme: String,
    val host: String,
    val port: Int,
    val username: String? = null,
    val password: String? = null,
) {
    val hasAuth: Boolean get() = !username.isNullOrEmpty() || !password.isNullOrEmpty()
}

class LocalLoopbackProxyRelay(private val upstream: RelayUpstream) {
    private val running = AtomicBoolean(false)
    private var serverSocket: ServerSocket? = null
    private val pool = Executors.newCachedThreadPool()
    private val activeSockets = ConcurrentHashMap.newKeySet<Socket>()

    val localPort: Int
        get() = serverSocket?.localPort ?: 0

    fun start() {
        val srv = ServerSocket(0, 64, InetAddress.getByName("127.0.0.1"))
        serverSocket = srv
        running.set(true)
        pool.execute {
            while (running.get()) {
                val client = try {
                    srv.accept()
                } catch (_: Exception) {
                    break
                }
                activeSockets.add(client)
                pool.execute {
                    try {
                        handleClient(client)
                    } finally {
                        activeSockets.remove(client)
                    }
                }
            }
        }
    }

    fun stop() {
        running.set(false)
        try { serverSocket?.close() } catch (_: Exception) {}
        serverSocket = null
        for (sock in activeSockets.toList()) {
            runCatching { sock.close() }
        }
        activeSockets.clear()
        pool.shutdownNow()
    }

    private fun handleClient(client: Socket) {
        client.use { c ->
            c.soTimeout = 30_000
            val cIn = BufferedInputStream(c.getInputStream())
            val cOut = c.getOutputStream()
            val headerBytes = readHttpHeaders(cIn) ?: return
            val headerText = String(headerBytes, Charsets.ISO_8859_1)
            val lines = headerText.split("\r\n")
            val requestLine = lines.firstOrNull()?.trim().orEmpty()
            val parts = requestLine.split(" ")
            if (parts.size < 3) return
            val method = parts[0].uppercase()
            val target = parts[1]

            if (method == "CONNECT") {
                val (destHost, destPort) = parseHostPort(target, 443) ?: return
                val upSock = try {
                    openUpstreamTunnel(destHost, destPort)
                } catch (_: Exception) {
                    writeSimpleError(cOut, "502 Bad Gateway")
                    return
                }
                activeSockets.add(upSock)
                try {
                    upSock.use { u ->
                        u.soTimeout = 0
                        c.soTimeout = 0
                        cOut.write("HTTP/1.1 200 Connection Established\r\n\r\n".toByteArray(Charsets.ISO_8859_1))
                        cOut.flush()
                        pipeBidirectional(cIn, cOut, u.getInputStream(), u.getOutputStream())
                    }
                } finally {
                    activeSockets.remove(upSock)
                }
            } else {
                // Plain HTTP request
                val targetUri: URI? = runCatching { URI(target) }.getOrNull()
                val hostHeaderVal = lines.firstOrNull { it.startsWith("Host:", ignoreCase = true) }
                    ?.substringAfter(":")?.trim().orEmpty()
                val parsedHostHeader = if (hostHeaderVal.isNotEmpty()) parseHostPort(hostHeaderVal, 80) else null
                val destHost = targetUri?.host?.trim('[', ']') ?: parsedHostHeader?.first ?: return
                val destPort: Int = targetUri?.port?.takeIf { it > 0 } ?: parsedHostHeader?.second ?: 80
                if (upstream.scheme == "socks5") {
                    val upSock = try {
                        openSocks5Tunnel(destHost, destPort)
                    } catch (_: Exception) {
                        writeSimpleError(cOut, "502 Bad Gateway")
                        return
                    }
                    activeSockets.add(upSock)
                    try {
                        upSock.use { u ->
                            u.soTimeout = 0
                            c.soTimeout = 0
                            val uOut = u.getOutputStream()
                            uOut.write(headerBytes)
                            uOut.flush()
                            pipeBidirectional(cIn, cOut, u.getInputStream(), uOut)
                        }
                    } finally {
                        activeSockets.remove(upSock)
                    }
                } else {
                    val upSock = try {
                        openUpstreamSocket()
                    } catch (_: Exception) {
                        writeSimpleError(cOut, "502 Bad Gateway")
                        return
                    }
                    activeSockets.add(upSock)
                    try {
                        upSock.use { u ->
                            u.soTimeout = 0
                            c.soTimeout = 0
                            val uOut = u.getOutputStream()
                            val injected = injectProxyAuthHeader(headerText)
                            uOut.write(injected.toByteArray(Charsets.ISO_8859_1))
                            uOut.flush()
                            pipeBidirectional(cIn, cOut, u.getInputStream(), uOut)
                        }
                    } finally {
                        activeSockets.remove(upSock)
                    }
                }
            }
        }
    }

    private fun openUpstreamSocket(): Socket {
        val raw = Socket()
        try {
            raw.connect(InetSocketAddress(upstream.host, upstream.port), 12_000)
            if (upstream.scheme == "https") {
                val sslFactory = SSLSocketFactory.getDefault() as SSLSocketFactory
                val ssl = sslFactory.createSocket(raw, upstream.host, upstream.port, true) as SSLSocket
                ssl.soTimeout = 15_000
                ssl.startHandshake()
                return ssl
            }
            return raw
        } catch (e: Exception) {
            runCatching { raw.close() }
            throw e
        }
    }

    private fun openUpstreamTunnel(destHost: String, destPort: Int): Socket {
        return if (upstream.scheme == "socks5") {
            openSocks5Tunnel(destHost, destPort)
        } else {
            openHttpConnectTunnel(destHost, destPort)
        }
    }

    private fun openHttpConnectTunnel(destHost: String, destPort: Int): Socket {
        val sock = openUpstreamSocket()
        try {
            sock.soTimeout = 15_000
            val out = sock.getOutputStream()
            val formattedHost = if (destHost.contains(':') && !destHost.startsWith("[")) "[$destHost]" else destHost
            val sb = StringBuilder()
            sb.append("CONNECT ").append(formattedHost).append(':').append(destPort).append(" HTTP/1.1\r\n")
            sb.append("Host: ").append(formattedHost).append(':').append(destPort).append("\r\n")
            buildBasicProxyAuth()?.let { sb.append("Proxy-Authorization: ").append(it).append("\r\n") }
            sb.append("Proxy-Connection: Keep-Alive\r\n\r\n")
            out.write(sb.toString().toByteArray(Charsets.ISO_8859_1))
            out.flush()
            val respHeaders = readHttpHeaders(sock.getInputStream())
                ?: throw IOException("Upstream proxy closed connection")
            val statusLine = String(respHeaders, Charsets.ISO_8859_1).substringBefore("\r\n")
            if (!statusLine.contains(" 200 ")) {
                throw IOException("Upstream CONNECT failed: $statusLine")
            }
            return sock
        } catch (e: Exception) {
            runCatching { sock.close() }
            throw e
        }
    }

    private fun openSocks5Tunnel(destHost: String, destPort: Int): Socket {
        val sock = Socket()
        try {
            sock.connect(InetSocketAddress(upstream.host, upstream.port), 12_000)
            sock.soTimeout = 15_000
            val inp = sock.getInputStream()
            val out = sock.getOutputStream()

            if (upstream.hasAuth) {
                out.write(byteArrayOf(0x05, 0x02, 0x00, 0x02))
            } else {
                out.write(byteArrayOf(0x05, 0x01, 0x00))
            }
            out.flush()
            val greetResp = readExact(inp, 2)
            if (greetResp[0] != 0x05.toByte()) {
                throw IOException("Invalid SOCKS5 version")
            }
            when (greetResp[1].toInt() and 0xFF) {
                0x00 -> Unit
                0x02 -> {
                    val uBytes = upstream.username.orEmpty().toByteArray(Charsets.UTF_8)
                    val pBytes = upstream.password.orEmpty().toByteArray(Charsets.UTF_8)
                    if (uBytes.size > 255 || pBytes.size > 255) {
                        throw IOException("SOCKS5 credentials too long")
                    }
                    val authReq = ByteArray(3 + uBytes.size + pBytes.size)
                    authReq[0] = 0x01
                    authReq[1] = uBytes.size.toByte()
                    System.arraycopy(uBytes, 0, authReq, 2, uBytes.size)
                    authReq[2 + uBytes.size] = pBytes.size.toByte()
                    System.arraycopy(pBytes, 0, authReq, 3 + uBytes.size, pBytes.size)
                    out.write(authReq)
                    out.flush()
                    val authResp = readExact(inp, 2)
                    if (authResp[1] != 0x00.toByte()) {
                        throw IOException("SOCKS5 authentication failed")
                    }
                }
                else -> throw IOException("SOCKS5 auth method unsupported")
            }

            val hostBytes = destHost.toByteArray(Charsets.UTF_8)
            if (hostBytes.size > 255) {
                throw IOException("Destination host too long")
            }
            val req = ByteArray(7 + hostBytes.size)
            req[0] = 0x05
            req[1] = 0x01 // CONNECT
            req[2] = 0x00
            req[3] = 0x03 // DOMAINNAME
            req[4] = hostBytes.size.toByte()
            System.arraycopy(hostBytes, 0, req, 5, hostBytes.size)
            req[5 + hostBytes.size] = ((destPort shr 8) and 0xFF).toByte()
            req[6 + hostBytes.size] = (destPort and 0xFF).toByte()
            out.write(req)
            out.flush()

            val head = readExact(inp, 4)
            if (head[1] != 0x00.toByte()) {
                throw IOException("SOCKS5 connect rejected: ${head[1]}")
            }
            when (head[3].toInt() and 0xFF) {
                0x01 -> readExact(inp, 4 + 2)
                0x03 -> {
                    val len = readExact(inp, 1)[0].toInt() and 0xFF
                    readExact(inp, len + 2)
                }
                0x04 -> readExact(inp, 16 + 2)
                else -> throw IOException("Unknown SOCKS5 ATYP")
            }
            return sock
        } catch (e: Exception) {
            runCatching { sock.close() }
            throw e
        }
    }

    private fun buildBasicProxyAuth(): String? {
        if (!upstream.hasAuth) return null
        val creds = "${upstream.username.orEmpty()}:${upstream.password.orEmpty()}"
        val encoded = Base64.encodeToString(creds.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)
        return "Basic $encoded"
    }

    private fun injectProxyAuthHeader(rawHeaders: String): String {
        val auth = buildBasicProxyAuth() ?: return rawHeaders
        val endIdx = rawHeaders.indexOf("\r\n\r\n")
        if (endIdx < 0) return rawHeaders
        return rawHeaders.substring(0, endIdx) + "\r\nProxy-Authorization: $auth\r\n\r\n"
    }

    private fun pipeBidirectional(cIn: InputStream, cOut: OutputStream, uIn: InputStream, uOut: OutputStream) {
        val f = pool.submit {
            try {
                cIn.copyTo(uOut)
                uOut.flush()
            } catch (_: Exception) {}
        }
        try {
            uIn.copyTo(cOut)
            cOut.flush()
        } catch (_: Exception) {} finally {
            f.cancel(true)
        }
    }

    private fun readHttpHeaders(inp: InputStream): ByteArray? {
        val buf = ByteArrayOutputStream(512)
        var state = 0
        while (buf.size() < 16_384) {
            val b = inp.read()
            if (b < 0) return null
            buf.write(b)
            state = when {
                state == 0 && b == '\r'.code -> 1
                state == 1 && b == '\n'.code -> 2
                state == 2 && b == '\r'.code -> 3
                state == 3 && b == '\n'.code -> 4
                b == '\r'.code -> 1
                else -> 0
            }
            if (state == 4) return buf.toByteArray()
        }
        return null
    }

    private fun readExact(inp: InputStream, n: Int): ByteArray {
        val buf = ByteArray(n)
        var off = 0
        while (off < n) {
            val r = inp.read(buf, off, n - off)
            if (r < 0) throw IOException("Unexpected EOF")
            off += r
        }
        return buf
    }

    private fun parseHostPort(target: String, defaultPort: Int): Pair<String, Int>? {
        val idx = target.lastIndexOf(':')
        return if (idx > 0 && idx < target.length - 1) {
            val h = target.substring(0, idx).trim('[', ']')
            val p = target.substring(idx + 1).toIntOrNull() ?: return null
            if (h.isEmpty() || p !in 1..65535) null else h to p
        } else {
            val h = target.trim('[', ']')
            if (h.isEmpty()) null else h to defaultPort
        }
    }

    private fun writeSimpleError(out: OutputStream, status: String) {
        try {
            out.write("HTTP/1.1 $status\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray(Charsets.ISO_8859_1))
            out.flush()
        } catch (_: Exception) {}
    }
}
