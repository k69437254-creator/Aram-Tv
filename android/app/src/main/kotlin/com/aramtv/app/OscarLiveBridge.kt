package com.aramtv.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.net.URLDecoder
import java.nio.charset.StandardCharsets
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.util.UUID
import java.util.concurrent.Executors
import java.util.zip.GZIPInputStream
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Native Android bridge for the live-channel part of the open OscarTv provider.
 * Network and cryptographic work is kept off Flutter's platform thread.
 */
class OscarLiveBridge(context: Context) {
    private val appContext = context.applicationContext
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile private var mainUrl = DEFAULT_MAIN_URL
    private var mainUrlCheckedAt = 0L
    private val deviceId = UUID.randomUUID().toString()
    private var authToken = DEFAULT_AUTH_TOKEN
    private var anonymousCheckedAt = 0L
    private var keyPair: KeyPair? = null
    private var v3KeyId: String? = null
    private var v3DeviceSecret: String? = null
    private var useV3AsPrimary = false

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        executor.execute {
            try {
                val value: Any? = when (call.method) {
                    "fetchChannels" -> {
                        refreshMainUrlIfNeeded(false)
                        ensureAnonymousToken()
                        fetchChannels(
                            (call.argument<Int>("page") ?: 1).coerceAtLeast(1),
                            (call.argument<Int>("limit") ?: 30).coerceIn(1, 50),
                        )
                    }
                    "resolveChannel" -> {
                        refreshMainUrlIfNeeded(false)
                        ensureAnonymousToken()
                        val channelId = call.argument<String>("channelId")?.trim().orEmpty()
                        require(channelId.isNotEmpty()) { "معرّف القناة غير صالح." }
                        resolveChannel(channelId)
                    }
                    "refreshSource" -> {
                        refreshMainUrlIfNeeded(true)
                        ensureAnonymousToken(force = true)
                        mapOf("ready" to true)
                    }
                    else -> throw IllegalArgumentException("Unsupported Oscar TV method")
                }
                mainHandler.post { result.success(value) }
            } catch (error: Exception) {
                val message = when (error) {
                    is ApiHttpException -> "تعذّر الاتصال بمصدر أوسكار (HTTP ${error.statusCode})."
                    else -> error.message?.takeIf { it.isNotBlank() }
                        ?: "تعذّر تحميل قنوات أوسكار حالياً."
                }
                Log.w(TAG, "Oscar live request failed: ${error.javaClass.simpleName}")
                mainHandler.post { result.error("OSCAR_LIVE_ERROR", message, null) }
            }
        }
    }

    private fun fetchChannels(page: Int, limit: Int): Map<String, Any> {
        val response = appGetSmart("/api/channels/", mapOf("page" to page.toString(), "limit" to limit.toString()))
        val root = parseJsonObject(response)
        val array = root.optJSONArray("data") ?: JSONArray()
        val channels = ArrayList<Map<String, Any?>>(array.length())
        for (index in 0 until array.length()) {
            val item = array.optJSONObject(index) ?: continue
            val id = item.optString("id").trim()
            val name = item.optString("name").trim().ifEmpty {
                item.optString("title_ar").trim().ifEmpty { "قناة أوسكار" }
            }
            if (id.isEmpty()) continue
            val logo = imageUrl(item.optString("logo").ifEmpty { item.optString("cover") })
            channels.add(
                mapOf(
                    "id" to id,
                    "name" to name,
                    "logoUrl" to logo,
                    "frequency" to item.optString("frequency"),
                ),
            )
        }
        val pagination = root.optJSONObject("pagination")
        val totalPages = pagination?.optInt("total_pages", 0) ?: 0
        val hasMore = if (totalPages > 0) page < totalPages else array.length() >= limit
        return mapOf("channels" to channels, "hasMore" to hasMore, "page" to page)
    }

    private fun resolveChannel(channelId: String): Map<String, Any?> {
        var response = appGetSmart("/api/channels/show.php", mapOf("id" to channelId))
        var channel = try { parseJsonObject(response).optJSONObject("data") } catch (_: Exception) { null }
        val initialStreams = channel?.optJSONArray("streams") ?: JSONArray()
        val hasCssTrap = (0 until initialStreams.length()).any { index ->
            initialStreams.optJSONObject(index)?.optString("stream_url")?.contains(".css", ignoreCase = true) == true
        }
        if ((channel == null || hasCssTrap) && !useV3AsPrimary) {
            // Mirror the source plugin's single protocol switch when a detail
            // response contains its non-playable CSS placeholder.
            useV3AsPrimary = true
            response = appGetSmart("/api/channels/show.php", mapOf("id" to channelId))
            channel = try { parseJsonObject(response).optJSONObject("data") } catch (_: Exception) { null }
        }
        channel = channel ?: throw IllegalStateException("لم يُرجع مصدر أوسكار تفاصيل القناة.")
        val numericChannelId = channel.optString("id", channelId).toIntOrNull() ?: channelId.toIntOrNull()
        val channelName = channel.optString("name").ifBlank { "قناة أوسكار" }
        val rawStreams = channel.optJSONArray("streams") ?: JSONArray()
        val streams = ArrayList<Map<String, Any?>>()
        val seen = HashSet<String>()

        for (index in 0 until rawStreams.length()) {
            val item = rawStreams.optJSONObject(index) ?: continue
            val direct = item.optString("stream_url").trim()
            val quality = item.optString("quality").trim()
            val streamId = item.optString("id").trim().toIntOrNull()
            var finalUrl: String? = null
            var deepLink: String? = null
            var serverName = channelName
            var resolvedQuality = quality

            if (direct.isNotEmpty() && !direct.contains(".css", ignoreCase = true)) {
                finalUrl = direct
            } else if (numericChannelId != null && streamId != null) {
                val body = JSONObject()
                    .put("cid", numericChannelId)
                    .put("k", "watch")
                    .put("lid", streamId)
                    .put("t", "channel")
                    .toString()
                val resolvedText = appPostV3("/api/v3/resolve.php", body)
                val resolved = try { parseJsonObject(resolvedText).optJSONObject("data") } catch (_: Exception) { null }
                if (resolved != null) {
                    finalUrl = resolved.optString("url").trim().takeIf { it.isNotEmpty() }
                    deepLink = resolved.optString("deep_link").takeIf { it.isNotBlank() }
                    serverName = resolved.optString("server").ifBlank { channelName }
                    resolvedQuality = resolved.optString("quality").ifBlank { quality }
                }
            }

            val playable = normalizePlayableUrl(finalUrl) ?: continue
            if (!seen.add(playable)) continue
            val cookie = deepLinkParameter(deepLink, "cookies")?.takeIf { it.isNotBlank() } ?: DEFAULT_COOKIE
            val userAgent = deepLinkParameter(deepLink, "ua")?.takeIf { it.isNotBlank() } ?: LIVE_USER_AGENT
            streams.add(
                mapOf(
                    "url" to playable,
                    "name" to listOf(serverName, resolvedQuality.takeIf { it.isNotBlank() && it != "متعدد" })
                        .filterNotNull().joinToString(" ").ifBlank { "السيرفر ${streams.size + 1}" },
                    "headers" to mapOf(
                        "User-Agent" to userAgent,
                        "Cookie" to cookie,
                        "Connection" to "Keep-Alive",
                        "Accept-Encoding" to "gzip",
                    ),
                ),
            )
        }
        return mapOf("channelName" to channelName, "logoUrl" to imageUrl(channel.optString("logo").ifEmpty { channel.optString("cover") }), "streams" to streams)
    }

    private fun refreshMainUrlIfNeeded(force: Boolean) {
        val now = System.currentTimeMillis()
        if (!force && mainUrlCheckedAt != 0L && now - mainUrlCheckedAt < DOMAIN_REFRESH_MS) return
        mainUrlCheckedAt = now
        try {
            val source = readUrlText(PROVIDER_SOURCE_URL, timeoutMs = 7000)
            val found = Regex("override\\s+var\\s+mainUrl\\s*=\\s*[\\\"'](https?://[^\\\"']+)[\\\"']")
                .find(source)?.groupValues?.getOrNull(1)?.trimEnd('/')
            val uri = found?.let { android.net.Uri.parse(it) }
            if (uri != null && !uri.host.isNullOrBlank() && (uri.scheme == "https" || uri.scheme == "http")) {
                mainUrl = "${uri.scheme}://${uri.authority}"
            }
        } catch (_: Exception) {
            // The last known host remains the fallback when GitHub is unavailable.
            if (mainUrl.isBlank()) mainUrl = DEFAULT_MAIN_URL
        }
    }

    private fun ensureAnonymousToken(force: Boolean = false) {
        val now = System.currentTimeMillis()
        if (!force && anonymousCheckedAt != 0L && now - anonymousCheckedAt < TOKEN_REFRESH_MS) return
        anonymousCheckedAt = now
        try {
            val path = "/api/auth/anonymous.php"
            val ts = (now / 1000L).toString()
            val nonce = randomNonce()
            val body = JSONObject()
                .put("device_id", deviceId)
                .put("platform", "phone")
                .put("app_version", "1.1.7")
                .toString()
            val headers = mapOf(
                "x-device-id" to deviceId,
                "x-iron-sig" to generateSignature(path, ts, nonce),
                "x-iron-ts" to ts,
                "x-iron-nonce" to nonce,
                "Content-Type" to "application/json; charset=UTF-8",
                "User-Agent" to HTTP_USER_AGENT,
            )
            val response = requestText("$mainUrl$path", "POST", headers, body)
            val token = parseJsonObject(response).optJSONObject("data")?.optString("token")
            if (!token.isNullOrBlank()) authToken = token
        } catch (_: Exception) {
            // The bundled fallback token is retained; the catalog request reports any failure.
        }
    }

    private fun appGetSmart(path: String, queryParams: Map<String, String> = emptyMap(), allowSwitch: Boolean = true): String {
        val v1Path = path.replace("/api/v3/", "/api/")
        val normalized = if (v1Path.startsWith("/")) v1Path else "/$v1Path"
        val hasV3Version = normalized.contains("channels/show.php") ||
            normalized.contains("matches/show.php") || normalized.contains("resolve.php")
        if (!hasV3Version) return appGetV1(normalized, queryParams)
        val v3Path = if (path.contains("/api/v3/")) path else normalized.replace("/api/", "/api/v3/")
        if (useV3AsPrimary) {
            return try {
                val response = appGetV3(v3Path, queryParams)
                if (isApiError(response) && allowSwitch) appGetV1(normalized, queryParams) else response
            } catch (error: Exception) {
                if (allowSwitch) appGetV1(normalized, queryParams) else throw error
            }
        }
        return try {
            val response = appGetV1(normalized, queryParams)
            if (isApiError(response) && allowSwitch) {
                useV3AsPrimary = true
                appGetV3(v3Path, queryParams)
            } else response
        } catch (error: Exception) {
            if (allowSwitch) {
                useV3AsPrimary = true
                appGetV3(v3Path, queryParams)
            } else throw error
        }
    }

    private fun appGetV1(path: String, queryParams: Map<String, String>): String {
        ensureAnonymousToken()
        val route = path.substringBefore('?').let { if (it.startsWith('/')) it else "/$it" }
        val parts = queryParts(path, queryParams)
        val ts = (System.currentTimeMillis() / 1000L).toString()
        val nonce = randomNonce()
        val headers = mapOf(
            "Authorization" to "Bearer $authToken",
            "x-device-id" to deviceId,
            "x-iron-sig" to generateSignature(route, ts, nonce),
            "x-iron-ts" to ts,
            "x-iron-nonce" to nonce,
            "User-Agent" to HTTP_USER_AGENT,
            "Accept-Encoding" to "gzip",
        )
        val url = "$mainUrl$route" + if (parts.wire.isNotEmpty()) "?${parts.wire}" else ""
        return requestText(url, "GET", headers, null)
    }

    private fun appGetV3(path: String, queryParams: Map<String, String>): String {
        ensureV3Initialized()
        val route = path.substringBefore('?').let { if (it.startsWith('/')) it else "/$it" }
        val parts = queryParts(path, queryParams)
        val ts = (System.currentTimeMillis() / 1000L).toString()
        val nonce = randomV3Nonce()
        val queryHash = sha256Hex(parts.raw.toByteArray(StandardCharsets.UTF_8))
        val bodyHash = sha256Hex(ByteArray(0))
        val message = "GET\n$route\n$queryHash\n$ts\n$nonce\n$bodyHash"
        val signature = signV3(message)
        val nonceIron = randomNonce()
        val headers = mapOf(
            "Authorization" to "Bearer $authToken",
            "x-device-id" to deviceId,
            "x-key-id" to (v3KeyId ?: ""),
            "x-sig-v3" to "ecdsa=$signature",
            "x-v3-ts" to ts,
            "x-v3-nonce" to nonce,
            "x-encrypt-response" to "1",
            "x-iron-sig" to generateSignature(route, ts, nonceIron),
            "x-iron-ts" to ts,
            "x-iron-nonce" to nonceIron,
            "User-Agent" to HTTP_USER_AGENT,
            "Accept-Encoding" to "gzip",
        )
        val url = "$mainUrl$route" + if (parts.wire.isNotEmpty()) "?${parts.wire}" else ""
        val response = requestText(url, "GET", headers, null)
        return decryptIfRequired(response, ts, nonce)
    }

    private fun appPostV3(path: String, body: String): String {
        ensureV3Initialized()
        val route = path.substringBefore('?').let { if (it.startsWith('/')) it else "/$it" }
        val ts = (System.currentTimeMillis() / 1000L).toString()
        val nonce = randomV3Nonce()
        val queryHash = sha256Hex(ByteArray(0))
        val bodyHash = sha256Hex(body.toByteArray(StandardCharsets.UTF_8))
        val message = "POST\n$route\n$queryHash\n$ts\n$nonce\n$bodyHash"
        val signature = signV3(message)
        val nonceIron = randomNonce()
        val headers = mapOf(
            "Authorization" to "Bearer $authToken",
            "x-device-id" to deviceId,
            "x-key-id" to (v3KeyId ?: ""),
            "x-sig-v3" to "ecdsa=$signature",
            "x-v3-ts" to ts,
            "x-v3-nonce" to nonce,
            "x-encrypt-response" to "1",
            "x-iron-sig" to generateSignature(route, ts, nonceIron),
            "x-iron-ts" to ts,
            "x-iron-nonce" to nonceIron,
            "Content-Type" to "application/json; charset=UTF-8",
            "User-Agent" to HTTP_USER_AGENT,
            "Accept-Encoding" to "gzip",
        )
        val response = requestText("$mainUrl$route", "POST", headers, body)
        return decryptIfRequired(response, ts, nonce)
    }

    private fun ensureV3Initialized() {
        if (v3KeyId != null && v3DeviceSecret != null && keyPair != null) return
        ensureAnonymousToken()
        val generator = KeyPairGenerator.getInstance("EC")
        generator.initialize(ECGenParameterSpec("secp256r1"))
        val createdPair = generator.generateKeyPair()
        keyPair = createdPair
        val encodedPublic = Base64.encodeToString(createdPair.public.encoded, Base64.NO_WRAP)
        val publicPem = "-----BEGIN PUBLIC KEY-----\n" + encodedPublic.chunked(64).joinToString("\n") + "\n-----END PUBLIC KEY-----\n"

        val challengePath = "/api/v3/devices/challenge.php"
        val challengeTs = (System.currentTimeMillis() / 1000L).toString()
        val challengeNonce = randomNonce()
        val challengeHeaders = mapOf(
            "Authorization" to "Bearer $authToken",
            "x-device-id" to deviceId,
            "x-iron-sig" to generateSignature(challengePath, challengeTs, challengeNonce),
            "x-iron-ts" to challengeTs,
            "x-iron-nonce" to challengeNonce,
            "Content-Type" to "application/json; charset=UTF-8",
            "User-Agent" to HTTP_USER_AGENT,
        )
        val challengeBody = JSONObject().put("device_id", deviceId).toString()
        val challengeText = requestText("$mainUrl$challengePath", "POST", challengeHeaders, challengeBody)
        val challenge = parseJsonObject(challengeText).optString("challenge")
        require(challenge.isNotBlank()) { "أوسكار لم يُرجع تحدّي تسجيل صالحاً." }

        val registerPath = "/api/v3/devices/register.php"
        val registerTs = (System.currentTimeMillis() / 1000L).toString()
        val registerNonce = randomNonce()
        val attest = JSONObject()
            .put("file", ATTESTATION_HASH)
            .put("raw", ATTESTATION_HASH)
            .put("pm", ATTESTATION_HASH)
            .put("hook", 0)
            .put("acf", "ok")
        val registerBody = JSONObject()
            .put("app_version", "1.1.7")
            .put("attest", attest.toString())
            .put("attest_chain", JSONArray())
            .put("challenge", challenge)
            .put("device_id", deviceId)
            .put("platform", "android")
            .put("public_key", publicPem)
            .toString()
        val registerHeaders = mapOf(
            "Authorization" to "Bearer $authToken",
            "x-device-id" to deviceId,
            "x-iron-sig" to generateSignature(registerPath, registerTs, registerNonce),
            "x-iron-ts" to registerTs,
            "x-iron-nonce" to registerNonce,
            "Content-Type" to "application/json; charset=UTF-8",
            "User-Agent" to HTTP_USER_AGENT,
        )
        val registerText = requestText("$mainUrl$registerPath", "POST", registerHeaders, registerBody)
        val root = parseJsonObject(registerText)
        v3KeyId = root.optString("key_id").takeIf { it.isNotBlank() }
        v3DeviceSecret = root.optString("device_secret").takeIf { it.isNotBlank() }
        require(!v3KeyId.isNullOrBlank() && !v3DeviceSecret.isNullOrBlank()) {
            "تعذّر تهيئة جلسة تشغيل أوسكار."
        }
    }

    private fun decryptIfRequired(response: String, ts: String, nonce: String): String {
        val trimmed = response.trim()
        if (!trimmed.startsWith("{")) return response
        val encrypted = try { JSONObject(trimmed) } catch (_: Exception) { return response }
        if (!encrypted.has("ciphertext") || !encrypted.has("iv")) return response
        val keyId = v3KeyId ?: throw IllegalStateException("جلسة أوسكار غير جاهزة.")
        val secretHex = v3DeviceSecret ?: throw IllegalStateException("مفتاح جلسة أوسكار غير جاهز.")
        val hmac = Mac.getInstance("HmacSHA256")
        hmac.init(SecretKeySpec(hexToBytes(secretHex), "HmacSHA256"))
        val aesKey = hmac.doFinal("oscar-resp-v1|$keyId|$nonce|$ts".toByteArray(StandardCharsets.UTF_8))
        val iv = decodeBase64(encrypted.getString("iv"))
        val tag = decodeBase64(encrypted.getString("tag"))
        val aad = decodeBase64(encrypted.getString("aad"))
        val ciphertext = decodeBase64(encrypted.getString("ciphertext"))
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(aesKey, "AES"), GCMParameterSpec(128, iv))
        cipher.updateAAD(aad)
        return String(cipher.doFinal(ciphertext + tag), StandardCharsets.UTF_8)
    }

    private fun signV3(message: String): String {
        val privateKey: PrivateKey = keyPair?.private ?: throw IllegalStateException("مفتاح توقيع أوسكار غير جاهز.")
        val signer = Signature.getInstance("SHA256withECDSA")
        signer.initSign(privateKey)
        signer.update(message.toByteArray(StandardCharsets.UTF_8))
        return Base64.encodeToString(signer.sign(), Base64.NO_WRAP)
    }

    private fun requestText(url: String, method: String, headers: Map<String, String>, body: String?): String {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = 12000
            readTimeout = 20000
            instanceFollowRedirects = true
            headers.forEach { (key, value) -> setRequestProperty(key, value) }
            if (body != null) doOutput = true
        }
        try {
            if (body != null) {
                connection.outputStream.use { it.write(body.toByteArray(StandardCharsets.UTF_8)) }
            }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            val response = stream?.use { readMaybeGzip(it) } ?: ""
            if (status !in 200..299) throw ApiHttpException(status, response)
            return response
        } finally {
            connection.disconnect()
        }
    }

    private fun readUrlText(url: String, timeoutMs: Int): String {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = timeoutMs
            readTimeout = timeoutMs
            instanceFollowRedirects = true
            setRequestProperty("User-Agent", "AramTV-Oscar-Source/1.0")
            setRequestProperty("Accept", "text/plain,*/*;q=0.8")
        }
        try {
            val status = connection.responseCode
            if (status !in 200..299) throw ApiHttpException(status, "")
            return connection.inputStream.use { readMaybeGzip(it) }
        } finally {
            connection.disconnect()
        }
    }

    private fun readMaybeGzip(input: InputStream): String {
        val bytes = input.use { it.readBytesBounded(MAX_RESPONSE_BYTES) }
        val decoded = if (bytes.size >= 2 && bytes[0] == 0x1f.toByte() && bytes[1] == 0x8b.toByte()) {
            GZIPInputStream(bytes.inputStream()).use { it.readBytesBounded(MAX_RESPONSE_BYTES) }
        } else bytes
        return String(decoded, StandardCharsets.UTF_8)
    }

    private fun InputStream.readBytesBounded(maxBytes: Int): ByteArray {
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        var total = 0
        while (true) {
            val count = read(buffer)
            if (count < 0) break
            total += count
            if (total > maxBytes) throw IllegalStateException("استجابة أوسكار أكبر من الحد المسموح.")
            output.write(buffer, 0, count)
        }
        return output.toByteArray()
    }

    private fun generateSignature(path: String, ts: String, nonce: String): String {
        val part1 = "$ATTESTATION_HASH|$TARGET_PACKAGE_NAME".toByteArray(StandardCharsets.UTF_8)
        val xor1 = xorBytes(part1, "OscarTV".toByteArray(StandardCharsets.UTF_8)).reversedArray()
        val xor2 = xorBytes(xor1, "IronGuard".toByteArray(StandardCharsets.UTF_8))
        var hash = sha256(xor2)
        hash = sha256(hash)
        hash = sha256(hash)
        val payload = "$path|$ts|$nonce".toByteArray(StandardCharsets.UTF_8)
        val ipad = ByteArray(64) { 0x36.toByte() }
        val opad = ByteArray(64) { 0x5c.toByte() }
        for (index in hash.indices) {
            ipad[index] = (hash[index].toInt() xor 0x36).toByte()
            opad[index] = (hash[index].toInt() xor 0x5c).toByte()
        }
        val inner = sha256(ipad + payload)
        return sha256(opad + inner).joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private fun queryParts(path: String, parameters: Map<String, String>): QueryParts {
        val existing = path.substringAfter('?', "")
        val rawParts = ArrayList<String>()
        val wireParts = ArrayList<String>()
        if (existing.isNotBlank()) {
            rawParts.add(existing)
            wireParts.add(existing)
        }
        parameters.forEach { (key, value) ->
            rawParts.add("$key=$value")
            wireParts.add("${urlEncode(key)}=${urlEncode(value)}")
        }
        return QueryParts(rawParts.joinToString("&"), wireParts.joinToString("&"))
    }

    private fun isApiError(body: String): Boolean {
        return try {
            val root = JSONObject(body)
            root.optString("status").equals("error", ignoreCase = true) ||
                root.optString("message").contains("forbidden", ignoreCase = true)
        } catch (_: Exception) {
            body.contains("\"status\":\"error\"", ignoreCase = true) ||
                body.contains("\"message\":\"Forbidden\"", ignoreCase = true)
        }
    }

    private fun parseJsonObject(body: String): JSONObject = try {
        JSONObject(body.trim())
    } catch (error: Exception) {
        throw IllegalStateException("استجابة أوسكار ليست JSON صالحاً.")
    }

    private fun imageUrl(path: String?): String? {
        val value = path?.trim().orEmpty()
        if (value.isEmpty() || value.equals("null", ignoreCase = true)) return null
        if (value.startsWith("https://") || value.startsWith("http://")) return value
        return if (value.startsWith("/")) "$mainUrl$value" else "$mainUrl/$value"
    }

    private fun normalizePlayableUrl(raw: String?): String? {
        var value = raw?.trim().orEmpty()
        if (value.isEmpty()) return null
        if (value.endsWith("/index.css", ignoreCase = true)) value = value.removeSuffix("/index.css") + "/index.m3u"
        if (value.startsWith("//")) value = "https:$value"
        if (value.startsWith("/")) value = "$mainUrl$value"
        val uri = try { android.net.Uri.parse(value) } catch (_: Exception) { return null }
        if (uri.host.isNullOrBlank() || (uri.scheme != "http" && uri.scheme != "https")) return null
        return value
    }

    private fun deepLinkParameter(deepLink: String?, key: String): String? {
        if (deepLink.isNullOrBlank()) return null
        val match = Regex("(?:^|[?&])${Regex.escape(key)}=([^&]*)").find(deepLink) ?: return null
        return try { URLDecoder.decode(match.groupValues[1], StandardCharsets.UTF_8.name()) } catch (_: Exception) { null }
    }

    private fun randomNonce(): String = UUID.randomUUID().toString().replace("-", "").take(8)

    private fun randomV3Nonce(): String {
        val bytes = ByteArray(32)
        java.security.SecureRandom().nextBytes(bytes)
        return Base64.encodeToString(bytes, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
    }

    private fun urlEncode(value: String): String = URLEncoder.encode(value, StandardCharsets.UTF_8.name())

    private fun xorBytes(data: ByteArray, key: ByteArray): ByteArray = ByteArray(data.size) { index ->
        (data[index].toInt() xor key[index % key.size].toInt()).toByte()
    }

    private fun sha256(value: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(value)
    private fun sha256Hex(value: ByteArray): String = sha256(value).joinToString("") { "%02x".format(it.toInt() and 0xff) }

    private fun hexToBytes(value: String): ByteArray {
        val clean = value.trim()
        require(clean.length % 2 == 0 && clean.all { it.digitToIntOrNull(16) != null }) { "مفتاح جلسة أوسكار غير صالح." }
        return ByteArray(clean.length / 2) { index -> clean.substring(index * 2, index * 2 + 2).toInt(16).toByte() }
    }

    private fun decodeBase64(value: String): ByteArray = try {
        Base64.decode(value, Base64.DEFAULT)
    } catch (_: IllegalArgumentException) {
        Base64.decode(value, Base64.URL_SAFE)
    }

    private data class QueryParts(val raw: String, val wire: String)
    private class ApiHttpException(val statusCode: Int, body: String) : RuntimeException(body.take(150))

    companion object {
        private const val TAG = "OscarLiveBridge"
        private const val DEFAULT_MAIN_URL = "https://brightpebblenorthfield.shop"
        private const val PROVIDER_SOURCE_URL = "https://raw.githubusercontent.com/Abodabodd/re-3arabi/main/OscarTv/src/main/kotlin/com/oscartv/OscarTvProvider.kt"
        private const val TARGET_PACKAGE_NAME = "com.drama.mp4"
        private const val ATTESTATION_HASH = "6e2fcda8631eb49ebcba4ca8ef4c597abe84654c7d3e8096db32bdd21ecf763f"
        private const val DEFAULT_AUTH_TOKEN = "196886a6e022e0c8fa5f592e441f6cb6ecb166ef0ec997c490fc00b6f24f1351"
        private const val DEFAULT_COOKIE = "ot=itpud5t.OUQB-Kb-taxmpyChVBpTjE94NpU"
        private const val LIVE_USER_AGENT = "OSCARTV2021"
        private const val HTTP_USER_AGENT = "okhttp/4.12.0"
        private const val DOMAIN_REFRESH_MS = 6 * 60 * 60 * 1000L
        private const val TOKEN_REFRESH_MS = 5 * 60 * 1000L
        private const val MAX_RESPONSE_BYTES = 8 * 1024 * 1024
    }
}
