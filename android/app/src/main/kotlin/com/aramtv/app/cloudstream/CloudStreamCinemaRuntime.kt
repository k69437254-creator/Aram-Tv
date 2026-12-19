package com.aramtv.app.cloudstream

import android.app.Activity
import android.content.Context
import android.os.Build
import android.util.Base64
import android.util.Log
import dalvik.system.DexClassLoader
import com.lagradost.cloudstream3.APIHolder
import com.lagradost.cloudstream3.plugins.BasePlugin
import com.lagradost.cloudstream3.AnimeLoadResponse
import com.lagradost.cloudstream3.Episode
import com.lagradost.cloudstream3.MainAPI
import com.lagradost.cloudstream3.MovieLoadResponse
import com.lagradost.cloudstream3.TvSeriesLoadResponse
import com.lagradost.cloudstream3.plugins.Plugin
import com.lagradost.cloudstream3.plugins.PluginManager
import com.lagradost.cloudstream3.utils.ExtractorLink
import com.lagradost.cloudstream3.utils.ExtractorLinkType
import com.lagradost.cloudstream3.utils.extractorApis
import com.lagradost.cloudstream3.utils.loadExtractor
import com.lagradost.cloudstream3.utils.newExtractorLink
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import java.io.File
import java.security.MessageDigest
import java.net.URLDecoder
import java.util.Locale
import java.util.concurrent.TimeUnit
import java.util.zip.ZipFile
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Executes original CloudStream .cs3 extensions and returns real ExtractorLink objects
 * to Aram TV's existing Media3/ExoPlayer playback screen.
 */
internal class CloudStreamCinemaRuntime(context: Context) {
    private val appContext = context.applicationContext
    private val extensionDirectory = File(appContext.filesDir, "cloudstream/extensions")
    private val optimizedDirectory = File(appContext.codeCacheDir, "cloudstream-dex")
    private val http = OkHttpClient.Builder()
        .connectTimeout(18, TimeUnit.SECONDS)
        .readTimeout(35, TimeUnit.SECONDS)
        .writeTimeout(25, TimeUnit.SECONDS)
        .callTimeout(35, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()

    private val loadMutex = Mutex()
    private val loadedPlugins = LinkedHashMap<String, LoadedPlugin>()
    @Volatile private var pluginCatalog: List<PluginDescriptor>? = null
    @Volatile private var externalExtractorWarmupAttempted = false

    init {
        extensionDirectory.mkdirs()
        optimizedDirectory.mkdirs()
    }

    fun resolve(
        activity: Activity,
        providerId: String,
        title: String,
        pageUrl: String,
        episodeTitle: String,
        seasonNumber: Int?,
        episodeNumber: Int?,
        episodeData: String = "",
    ): Map<String, Any> = runBlocking {
        withTimeout(95_000L) {
            CloudStreamRuntimeBootstrap.initialize(appContext, activity)

            val descriptor = findDescriptor(providerId)
                ?: throw IllegalStateException("لم يُعثر على إضافة CloudStream للمصدر: $providerId")
            val loaded = loadPlugin(descriptor, activity)
            val api = selectApi(loaded.apis, pageUrl)
                ?: throw IllegalStateException("الإضافة ${descriptor.name} لم تسجّل أي MainAPI قابل للاستخدام.")

            // Prefer the exact payload selected from CloudStream's episode list.
            // This avoids loading a series page again and accidentally choosing another episode.
            val directData = episodeData.trim()
            val playbackData = if (directData.isNotBlank()) {
                directData
            } else {
                var response = safelyLoad(api, pageUrl)
                var data = response?.let {
                    extractEpisodeData(it, seasonNumber, episodeNumber, episodeTitle)
                }
                if (data.isNullOrBlank()) {
                    val matchedUrl = searchForPage(api, title, pageUrl)
                    if (matchedUrl != null) {
                        response = safelyLoad(api, matchedUrl)
                        data = response?.let {
                            extractEpisodeData(it, seasonNumber, episodeNumber, episodeTitle)
                        }
                    }
                }
                data?.takeIf { it.isNotBlank() }
                    ?: throw IllegalStateException("لم تُرجع الإضافة بيانات تشغيل للفيلم أو الحلقة المحددة.")
            }

            val linkAttempts = mutableListOf<LinkAttempt>()
            linkAttempts += collectLinks(api, playbackData)
            if (linkAttempts.last().links.isEmpty()) {
                // Some providers delegate mirror URLs to ExtractorApi classes registered by
                // sibling extensions. Warm the known shared extractors once, then retry the
                // exact same provider-defined Episode.data payload.
                warmExternalExtractors(activity, descriptor.internalName)
                linkAttempts += collectLinks(api, playbackData)
            }
            if (linkAttempts.last().links.isEmpty() && isHttpUrl(playbackData)) {
                // Provider markup can drift ahead of the compiled plugin: the
                // episode page may expose plain server anchors while the
                // plugin only understands its legacy encoded payload, so
                // loadLinks returns true with zero links and never reaches
                // loadExtractor. Harvest the server targets the page actually
                // exposes and hand each one to CloudStream's extractor
                // registry, mirroring what the plugin would have done.
                linkAttempts += harvestServerLinks(api, playbackData)
            }
            val links = linkAttempts.last().links
            // Episode.data may itself be the selected episode page. Resolve relative media
            // URLs against that page, not against the parent series URL passed for API lookup.
            val mediaBaseUrl = if (isHttpUrl(directData)) directData else pageUrl
            val cleanLinks = links.mapNotNull { link ->
                val streamUrl = normalizeMediaUrl(link.url, mediaBaseUrl)
                    ?: return@mapNotNull null
                link to streamUrl
            }
                .distinctBy { "${it.second}\n${it.first.referer}\n${it.first.name}" }
                .sortedWith(
                    compareByDescending<Pair<ExtractorLink, String>> { it.first.quality }
                        .thenBy { it.first.name },
                )

            if (cleanLinks.isEmpty()) {
                val attemptDetails = linkAttempts.mapIndexed { index, attempt ->
                    val outcome = when {
                        attempt.failure != null -> "فشل ${attempt.failure.javaClass.simpleName}: ${attempt.failure.message ?: "دون رسالة"}"
                        attempt.returned == false -> "loadLinks أعادت false دون إرسال ExtractorLink"
                        attempt.returned == true -> "loadLinks أعادت true دون إرسال ExtractorLink"
                        else -> "لم تُسجل نتيجة واضحة من الإضافة"
                    }
                    "المحاولة ${index + 1}: $outcome"
                }.joinToString("؛ ")
                val dataKind = when {
                    directData.isBlank() -> "غير متوفر"
                    isHttpUrl(directData) -> "رابط صفحة الحلقة"
                    else -> "بيانات داخلية خاصة بالإضافة"
                }
                val pageHost = runCatching { java.net.URI(pageUrl).host }.getOrNull() ?: "غير معروف"
                throw IllegalStateException(
                    "فشلت إضافة ${descriptor.name} (plugin=${descriptor.internalName}, version=${descriptor.version}) " +
                        "عبر API=${api.name} (${api.mainUrl})؛ pageHost=$pageHost؛ episodeData=$dataKind؛ " +
                        "ExtractorLink=${links.size}، الصالح=${cleanLinks.size}. $attemptDetails",
                )
            }

            mapOf(
                "provider" to descriptor.name,
                "pluginId" to descriptor.internalName,
                "api" to api.name,
                "streams" to cleanLinks.map { (link, streamUrl) -> linkToMap(link, api.name, streamUrl) },
            )
        }
    }

    /** Loads anime/series metadata and exact episode payloads through the original CloudStream extension. */
    fun details(
        activity: Activity,
        providerId: String,
        title: String,
        pageUrl: String,
    ): Map<String, Any> = runBlocking {
        withTimeout(42_000L) {
            CloudStreamRuntimeBootstrap.initialize(appContext, activity)
            val descriptor = findDescriptor(providerId)
                ?: throw IllegalStateException("لم يُعثر على إضافة CloudStream للمصدر: $providerId")
            val loaded = loadPlugin(descriptor, activity)
            val api = selectApi(loaded.apis, pageUrl)
                ?: throw IllegalStateException("الإضافة ${descriptor.name} لم تسجّل أي MainAPI قابل للاستخدام.")
            val response = safelyLoad(api, pageUrl)
                ?: throw IllegalStateException("لم تُرجع إضافة ${descriptor.name} تفاصيل العمل خلال المهلة المحددة.")

            var kind = "series"
            var responseTitle = title
            var description = ""
            var posterUrl = ""
            var backgroundUrl = ""
            var year: Int? = null
            var genres: List<String> = emptyList()
            var movieData = ""
            var episodes: List<Episode> = emptyList()

            when (response) {
                is MovieLoadResponse -> {
                    kind = "movie"
                    responseTitle = response.name.ifBlank { title }
                    description = response.plot.orEmpty()
                    posterUrl = response.posterUrl.orEmpty()
                    backgroundUrl = response.backgroundPosterUrl.orEmpty()
                    year = response.year
                    genres = response.tags.orEmpty()
                    movieData = response.dataUrl
                }
                is TvSeriesLoadResponse -> {
                    kind = "series"
                    responseTitle = response.name.ifBlank { title }
                    description = response.plot.orEmpty()
                    posterUrl = response.posterUrl.orEmpty()
                    backgroundUrl = response.backgroundPosterUrl.orEmpty()
                    year = response.year
                    genres = response.tags.orEmpty()
                    episodes = response.episodes
                }
                is AnimeLoadResponse -> {
                    kind = "anime"
                    responseTitle = response.name.ifBlank { title }
                    description = response.plot.orEmpty()
                    posterUrl = response.posterUrl.orEmpty()
                    backgroundUrl = response.backgroundPosterUrl.orEmpty()
                    year = response.year
                    genres = response.tags.orEmpty()
                    episodes = response.episodes.values.flatten()
                }
                else -> throw IllegalStateException(
                    "أعادت إضافة ${descriptor.name} نوع بيانات لا يدعم تفاصيل الأفلام أو الحلقات."
                )
            }

            val episodeRows = episodes.mapIndexedNotNull { index, episode ->
                if (episode.data.isBlank()) return@mapIndexedNotNull null
                val number = episode.episode ?: (index + 1)
                val season = episode.season ?: 1
                mapOf<String, Any>(
                    "title" to (episode.name?.takeIf { it.isNotBlank() } ?: "الحلقة $number"),
                    // The stream payload, not this page URL, identifies the selected episode.
                    "url" to pageUrl,
                    "season" to season,
                    "number" to number,
                    "cloudStreamData" to episode.data,
                    "posterUrl" to episode.posterUrl.orEmpty(),
                )
            }
            val seasons = episodeRows
                .groupBy { it["season"] as Int }
                .toSortedMap()
                .map { (seasonNumber, seasonEpisodes) ->
                    mapOf<String, Any>(
                        "number" to seasonNumber,
                        "title" to "الموسم $seasonNumber",
                        "episodes" to seasonEpisodes.sortedBy { it["number"] as Int },
                    )
                }

            buildMap<String, Any> {
                put("kind", kind)
                put("title", responseTitle)
                put("description", description)
                put("posterUrl", posterUrl)
                put("backgroundUrl", backgroundUrl)
                put("genres", genres)
                put("seasons", seasons)
                if (year != null) put("year", year!!)
                if (movieData.isNotBlank()) put("cloudStreamData", movieData)
                put("provider", descriptor.name)
                put("pluginId", descriptor.internalName)
                put("api", api.name)
            }
        }
    }

    private suspend fun findDescriptor(providerId: String): PluginDescriptor? {
        val all = catalog()
        val expected = providerAliases[normalise(providerId)] ?: providerId
        val key = normalise(expected)
        return all.firstOrNull { normalise(it.internalName) == key }
            ?: all.firstOrNull { normalise(it.name) == key }
            ?: all.firstOrNull { normalise(it.internalName) == normalise(providerId) }
            ?: all.firstOrNull { normalise(it.name) == normalise(providerId) }
    }

    private suspend fun catalog(): List<PluginDescriptor> {
        pluginCatalog?.let { return it }
        return withContext(Dispatchers.IO) {
            pluginCatalog?.let { return@withContext it }
            val request = Request.Builder()
                .url(PLUGIN_LIST_URL)
                .header("User-Agent", USER_AGENT)
                .header("Cache-Control", "no-cache")
                .build()
            val json = http.newCall(request).execute().use { response ->
                if (!response.isSuccessful) {
                    throw IllegalStateException("تعذّر جلب قائمة إضافات re-3arabi (HTTP ${response.code}).")
                }
                response.body?.string() ?: throw IllegalStateException("قائمة إضافات re-3arabi فارغة.")
            }
            val array = JSONArray(json)
            val entries = buildList {
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    val name = item.optString("name").trim()
                    val internalName = item.optString("internalName").trim()
                    val url = item.optString("url").trim()
                    val hash = item.optString("fileHash").removePrefix("sha256-").lowercase(Locale.ROOT)
                    val size = item.optLong("fileSize", -1L)
                    if (name.isBlank() || internalName.isBlank() || !isTrustedPluginUrl(url)) continue
                    if (item.optInt("status", 1) != 1) continue
                    if (!hash.matches(Regex("[a-f0-9]{64}")) || size <= 0L || size > MAX_PLUGIN_BYTES) continue
                    add(
                        PluginDescriptor(
                            name = name,
                            internalName = internalName,
                            url = url,
                            version = item.optInt("version", 0),
                            expectedSize = size,
                            sha256 = hash,
                        ),
                    )
                }
            }
            if (entries.isEmpty()) throw IllegalStateException("قائمة الإضافات لا تحتوي عناصر صالحة.")
            pluginCatalog = entries
            entries
        }
    }

    private suspend fun loadPlugin(descriptor: PluginDescriptor, activity: Activity): LoadedPlugin {
        loadedPlugins[descriptor.internalName]?.let { return it }
        return loadMutex.withLock {
            loadedPlugins[descriptor.internalName]?.let { return@withLock it }
            CloudStreamRuntimeBootstrap.initialize(appContext, activity)
            val file = downloadAndVerify(descriptor)
            val pluginClassName = readPluginClassName(file)
                ?: throw IllegalStateException("ملف ${descriptor.name} لا يحتوي pluginClassName في manifest.json.")
            if (!pluginClassName.matches(Regex("[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)+"))) {
                throw IllegalStateException("اسم صنف الإضافة في ${descriptor.name} غير صالح.")
            }
            if (pluginClassName.startsWith("com.lagradost.cloudstream3.")) {
                throw IllegalStateException("رفض تحميل صنف الإضافة من مساحة أسماء CloudStream الأساسية.")
            }

            val loader = DexClassLoader(
                file.absolutePath,
                optimizedDirectory.absolutePath,
                null,
                appContext.classLoader,
            )
            val pluginClass = loader.loadClass(pluginClassName)
            val instance = pluginClass.getDeclaredConstructor().newInstance()
            PluginManager.currentlyLoading = file.absolutePath
            val registered: List<MainAPI>
            val extractorCount: Int
            try {
                when (instance) {
                    is Plugin -> {
                        instance.filename = file.absolutePath
                        instance.resources = appContext.resources
                        // Plugin extends BasePlugin in the original CloudStream ABI.
                        // The base registration methods populate these process registries.
                        instance.load(activity as Context)
                        registered = APIHolder.allProviders.filter { it.sourcePlugin == file.absolutePath }
                        extractorCount = extractorApis.count { it.sourcePlugin == file.absolutePath }
                    }
                    is BasePlugin -> {
                        instance.filename = file.absolutePath
                        instance.load()
                        // BasePlugin's registration methods add to CloudStream's global
                        // registries; isolate entries belonging to this .cs3 package.
                        registered = APIHolder.allProviders.filter { it.sourcePlugin == file.absolutePath }
                        extractorCount = extractorApis.count { it.sourcePlugin == file.absolutePath }
                    }
                    else -> throw IllegalStateException(
                        "الإضافة ${descriptor.name} لا ترث Plugin أو BasePlugin من CloudStream."
                    )
                }
            } finally {
                PluginManager.currentlyLoading = null
            }

            // Mirror CloudStream's provider initialisation step after registration.
            registered.forEach { provider -> provider.init() }
            val finalApis = (registered + APIHolder.allProviders.filter { it.sourcePlugin == file.absolutePath })
                .distinctBy { "${it.name}|${it.mainUrl}" }
            (instance as? BasePlugin)?.let { plugin ->
                PluginManager.plugins[file.absolutePath] = plugin
                PluginManager.urlPlugins[descriptor.url] = plugin
            }
            val loaded = LoadedPlugin(descriptor, file, loader, instance, finalApis)
            loadedPlugins[descriptor.internalName] = loaded
            Log.i(TAG, "Loaded ${descriptor.name}: ${loaded.apis.size} MainAPI, $extractorCount ExtractorApi")
            loaded
        }
    }

    private suspend fun downloadAndVerify(descriptor: PluginDescriptor): File = withContext(Dispatchers.IO) {
        val target = File(extensionDirectory, "${safeFileName(descriptor.internalName)}.cs3")
        if (target.isFile && target.length() == descriptor.expectedSize) {
            val existingHash = sha256(target)
            if (existingHash.equals(descriptor.sha256, ignoreCase = true)) {
                ensureDexReadOnly(target)
                return@withContext target
            }
        }

        val request = Request.Builder()
            .url(descriptor.url)
            .header("User-Agent", USER_AGENT)
            .header("Cache-Control", "no-cache")
            .build()
        val partial = File(extensionDirectory, target.name + ".part")
        http.newCall(request).execute().use { response ->
            if (!response.isSuccessful) {
                throw IllegalStateException("تعذّر تنزيل ${descriptor.name} (HTTP ${response.code}).")
            }
            val body = response.body ?: throw IllegalStateException("ملف ${descriptor.name} فارغ.")
            val advertised = response.header("Content-Length")?.toLongOrNull() ?: -1L
            if (advertised > MAX_PLUGIN_BYTES) throw IllegalStateException("ملف الإضافة ${descriptor.name} يتجاوز الحجم المسموح.")
            body.byteStream().use { input ->
                partial.outputStream().buffered().use { output ->
                    val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                    var total = 0L
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        total += count
                        if (total > MAX_PLUGIN_BYTES || total > descriptor.expectedSize) {
                            throw IllegalStateException("حجم ملف ${descriptor.name} لا يطابق بيانات المستودع.")
                        }
                        output.write(buffer, 0, count)
                    }
                    output.flush()
                    if (total != descriptor.expectedSize) {
                        throw IllegalStateException("الحجم الفعلي لملف ${descriptor.name} لا يطابق fileSize.")
                    }
                }
            }
        }

        val actualHash = sha256(partial)
        if (!actualHash.equals(descriptor.sha256, ignoreCase = true)) {
            partial.delete()
            throw SecurityException("فشل التحقق من SHA-256 لإضافة ${descriptor.name}؛ رُفض تحميل الملف.")
        }
        if (target.exists()) target.delete()
        if (!partial.renameTo(target)) {
            partial.delete()
            throw IllegalStateException("تعذّر حفظ ملف الإضافة ${descriptor.name} بعد التحقق منه.")
        }
        ensureDexReadOnly(target)
        target
    }

    private fun readPluginClassName(file: File): String? {
        return runCatching {
            ZipFile(file).use { zip ->
                val manifest = zip.getEntry("manifest.json") ?: return@use null
                val content = zip.getInputStream(manifest).bufferedReader(Charsets.UTF_8).use { it.readText() }
                JSONObject(content).optString("pluginClassName").trim().ifBlank { null }
            }
        }.getOrNull()
    }

    private suspend fun safelyLoad(api: MainAPI, url: String): Any? {
        return try {
            withTimeout(api.loadTimeoutMs ?: 25_000L) { api.load(url) }
        } catch (error: TimeoutCancellationException) {
            throw IllegalStateException("${api.name}.load انتهت مهلته عند $url", error)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            Log.w(TAG, "${api.name}.load failed: ${error.message}", error)
            throw IllegalStateException("${api.name}.load فشل عند $url: ${error.message ?: error.javaClass.simpleName}", error)
        }
    }

    private suspend fun searchForPage(api: MainAPI, title: String, originalUrl: String): String? {
        val items = try {
            withTimeout(api.searchTimeoutMs ?: 25_000L) { api.search(title, 1)?.items.orEmpty() }
        } catch (error: TimeoutCancellationException) {
            throw IllegalStateException("${api.name}.search انتهت مهلته للعنوان: $title", error)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            Log.w(TAG, "${api.name}.search failed: ${error.message}", error)
            throw IllegalStateException("${api.name}.search فشل: ${error.message ?: error.javaClass.simpleName}", error)
        }
        if (items.isEmpty()) return null
        val target = normaliseTitle(title)
        val best = items.maxByOrNull { item ->
            val candidate = normaliseTitle(item.name)
            when {
                candidate == target -> 100
                candidate.contains(target) || target.contains(candidate) -> 75
                else -> tokenOverlap(candidate, target)
            }
        } ?: return null
        val bestTitle = normaliseTitle(best.name)
        val score = when {
            bestTitle == target -> 100
            bestTitle.contains(target) || target.contains(bestTitle) -> 75
            else -> tokenOverlap(bestTitle, target)
        }
        return best.url.takeIf { score >= 35 && isHttpUrl(it) && it != originalUrl }
    }

    private fun extractEpisodeData(
        response: Any,
        seasonNumber: Int?,
        episodeNumber: Int?,
        episodeTitle: String,
    ): String? {
        return when (response) {
            is MovieLoadResponse -> response.dataUrl.takeIf { it.isNotBlank() }
            is TvSeriesLoadResponse -> selectEpisode(response.episodes, seasonNumber, episodeNumber, episodeTitle)?.data
            is AnimeLoadResponse -> selectEpisode(response.episodes.values.flatten(), seasonNumber, episodeNumber, episodeTitle)?.data
            else -> null
        }?.takeIf { it.isNotBlank() }
    }

    private fun selectEpisode(
        episodes: List<Episode>,
        seasonNumber: Int?,
        episodeNumber: Int?,
        episodeTitle: String,
    ): Episode? {
        if (episodes.isEmpty()) return null
        if (episodeNumber != null) {
            episodes.firstOrNull { episode ->
                episode.episode == episodeNumber && (seasonNumber == null || episode.season == seasonNumber)
            }?.let { return it }
            episodes.firstOrNull { it.episode == episodeNumber }?.let { return it }
        }
        val title = normaliseTitle(episodeTitle)
        if (title.isNotBlank()) {
            episodes.firstOrNull { normaliseTitle(it.name.orEmpty()) == title }?.let { return it }
            episodes.firstOrNull {
                val candidate = normaliseTitle(it.name.orEmpty())
                candidate.isNotBlank() && (candidate.contains(title) || title.contains(candidate))
            }?.let { return it }
        }
        // Never silently substitute episode 1 when the user selected another
        // episode and the plugin's metadata did not match it.
        return if (episodeNumber == null && episodeTitle.isBlank()) {
            episodes.firstOrNull { it.data.isNotBlank() }
        } else null
    }

    private suspend fun collectLinks(api: MainAPI, data: String): LinkAttempt {
        val links = java.util.Collections.synchronizedList(mutableListOf<ExtractorLink>())
        val subtitles = java.util.Collections.synchronizedList(mutableListOf<com.lagradost.cloudstream3.SubtitleFile>())
        var returned: Boolean? = null
        var failure: Throwable? = null
        try {
            returned = withTimeout(minOf(api.loadLinksTimeoutMs ?: 35_000L, 35_000L)) {
                api.loadLinks(
                    data = data,
                    isCasting = false,
                    subtitleCallback = { subtitles.add(it) },
                    callback = { links.add(it) },
                )
            }
        } catch (error: TimeoutCancellationException) {
            failure = error
            Log.w(TAG, "${api.name}.loadLinks timed out: ${error.message}", error)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            failure = error
            Log.w(TAG, "${api.name}.loadLinks failed: ${error.message}", error)
        }
        if (subtitles.isNotEmpty()) Log.d(TAG, "${api.name} returned ${subtitles.size} subtitle tracks (Cinema subtitle UI is not part of this bridge yet).")
        return LinkAttempt(
            links = synchronized(links) { links.toList() },
            returned = returned,
            failure = failure,
        )
    }


    private data class ServerTarget(val name: String, val url: String, val direct: Boolean)

    /**
     * Fallback for providers whose episode page exposes server anchors the
     * compiled plugin no longer recognises (plain hrefs instead of encoded
     * payloads, or vice versa). Every harvested target is resolved through
     * CloudStream's own extractor registry; direct media targets become
     * ExtractorLinks with the episode page as referer.
     */
    private suspend fun harvestServerLinks(api: MainAPI, episodePageUrl: String): LinkAttempt {
        val links = java.util.Collections.synchronizedList(mutableListOf<ExtractorLink>())
        var failure: Throwable? = null
        try {
            val html = withContext(Dispatchers.IO) {
                val request = Request.Builder()
                    .url(episodePageUrl)
                    .header("User-Agent", BROWSER_USER_AGENT)
                    .header("Referer", api.mainUrl)
                    .header("Accept", "text/html,application/xhtml+xml")
                    .build()
                http.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) {
                        throw IllegalStateException("HTTP ${response.code} عند جلب صفحة الحلقة لاستخراج روابط الخوادم")
                    }
                    response.body?.string()?.take(MAX_EPISODE_HTML_CHARS).orEmpty()
                }
            }
            val document = Jsoup.parse(html, episodePageUrl)
            val targets = LinkedHashMap<String, ServerTarget>()
            for (element in document.select("[data-server], .server-link, a[data-url], a[data-embed], iframe[src]")) {
                val target = decodeServerTarget(element, episodePageUrl) ?: continue
                targets.putIfAbsent(target.url, target)
                if (targets.size >= MAX_SERVER_TARGETS) break
            }
            Log.i(TAG, "${api.name} server harvest found ${targets.size} targets on episode page")
            if (targets.isNotEmpty()) {
                supervisorScope {
                    targets.values.map { target ->
                        async {
                            withTimeoutOrNull(SERVER_TARGET_TIMEOUT_MS) {
                                runCatching {
                                    if (target.direct) {
                                        links.add(
                                            newExtractorLink(
                                                source = api.name,
                                                name = target.name.ifBlank { api.name },
                                                url = target.url,
                                            ) {
                                                referer = episodePageUrl
                                            },
                                        )
                                    } else {
                                        loadExtractor(
                                            url = target.url,
                                            referer = episodePageUrl,
                                            subtitleCallback = {},
                                            callback = { link -> links.add(link) },
                                        )
                                    }
                                }.onFailure { error ->
                                    if (error is CancellationException) throw error
                                    Log.w(TAG, "Server target failed (${target.name}): ${error.message}")
                                }
                            }
                        }
                    }.awaitAll()
                }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Throwable) {
            failure = error
            Log.w(TAG, "${api.name} server harvest failed: ${error.message}", error)
        }
        val collected = synchronized(links) { links.toList() }
        return LinkAttempt(links = collected, returned = collected.isNotEmpty(), failure = failure)
    }

    private fun decodeServerTarget(element: Element, episodePageUrl: String): ServerTarget? {
        var name = element.text().trim().take(48)
        var type = ""
        var rawTarget = ""
        val payload = element.attr("data-server").trim()
        if (payload.isNotBlank()) {
            val decoded = decodeServerPayload(payload)
            if (decoded != null) {
                rawTarget = decoded.optString("link")
                    .ifBlank { decoded.optString("url") }
                    .ifBlank { decoded.optString("src") }
                type = decoded.optString("type").lowercase(Locale.ROOT)
                if (name.isBlank()) name = decoded.optString("name").take(48)
            }
        }
        if (rawTarget.isBlank()) {
            for (attribute in listOf("href", "data-url", "data-embed", "data-src", "src")) {
                val value = element.absUrl(attribute).ifBlank { element.attr(attribute).trim() }
                if (value.isNotBlank() && value != "#" &&
                    !value.startsWith("javascript:", ignoreCase = true)
                ) {
                    rawTarget = value
                    break
                }
            }
        }
        if (rawTarget.isBlank()) {
            // onclick handlers sometimes embed the hoster URL as a string.
            val onclick = element.attr("onclick")
            rawTarget = Regex("""https?://[^\s"'<>]+""").find(onclick)?.value.orEmpty()
        }
        val resolved = normalizeMediaUrl(rawTarget, episodePageUrl) ?: return null
        if (resolved.substringBefore('#') == episodePageUrl.substringBefore('#')) return null
        val path = runCatching { java.net.URI(resolved).path.orEmpty() }.getOrDefault("")
        val direct = type == "direct" ||
            Regex("""\.(m3u8?|mpd|mp4|m4v|webm|mov|mkv|ts)$""", RegexOption.IGNORE_CASE)
                .containsMatchIn(path)
        return ServerTarget(name = name, url = resolved, direct = direct)
    }

    /** Decodes legacy server payloads: URL-encoded JSON, Base64 JSON, or both. */
    private fun decodeServerPayload(raw: String): JSONObject? {
        val candidates = LinkedHashSet<String>()
        candidates += raw
        runCatching { candidates += URLDecoder.decode(raw, "UTF-8") }
        val base64 = raw.replace('-', '+').replace('_', '/').filterNot { it.isWhitespace() }
        val padded = base64 + "=".repeat((4 - base64.length % 4) % 4)
        runCatching {
            val decoded = String(Base64.decode(padded, Base64.DEFAULT), Charsets.UTF_8)
            candidates += decoded
            runCatching { candidates += URLDecoder.decode(decoded, "UTF-8") }
        }
        for (candidate in candidates) {
            val text = candidate.trim().trim('\uFEFF')
            if (!text.startsWith("{")) continue
            runCatching { return JSONObject(text) }
        }
        return null
    }

    private suspend fun warmExternalExtractors(activity: Activity, activeInternalName: String) {
        if (externalExtractorWarmupAttempted) return
        externalExtractorWarmupAttempted = true
        // The selected repository has three add-ons that explicitly register shared
        // ExtractorApi implementations (confirmed from their plugin entry classes).
        // Loading these is enough for their providers without downloading all 46 packages.
        val extractorPluginNames = setOf("tuktukcima", "witanime", "animerco")
        val entries = runCatching { catalog() }.getOrDefault(emptyList())
            .filter { normalise(it.internalName) in extractorPluginNames }
            .filterNot { it.internalName.equals(activeInternalName, ignoreCase = true) }
        Log.i(TAG, "Warming CloudStream sibling extractors from ${entries.size} extension packages")
        for (entry in entries) {
            if (loadedPlugins.containsKey(entry.internalName)) continue
            runCatching {
                // Each download is bounded so a dead extension host cannot hold Cinema forever.
                kotlinx.coroutines.withTimeout(8_000L) { loadPlugin(entry, activity) }
            }.onFailure { Log.w(TAG, "Skipped sibling extension ${entry.internalName}: ${it.message}") }
        }
    }

    private fun linkToMap(link: ExtractorLink, apiName: String, streamUrl: String): Map<String, Any> {
        val headers = LinkedHashMap<String, String>()
        link.headers.forEach { (key, value) ->
            if (key.isNotBlank() && value.isNotBlank()) headers[key] = value
        }
        if (link.referer.isNotBlank() && headers.keys.none { it.equals("referer", true) }) {
            headers["Referer"] = link.referer
        }
        val format = when (link.type) {
            ExtractorLinkType.M3U8 -> "hls"
            ExtractorLinkType.DASH -> "dash"
            else -> "progressive"
        }
        return mapOf(
            "name" to link.name.ifBlank { apiName },
            "source" to apiName,
            "url" to streamUrl,
            "format" to format,
            "quality" to link.quality,
            "headers" to headers,
        )
    }

    private fun selectApi(apis: List<MainAPI>, pageUrl: String): MainAPI? {
        if (apis.isEmpty()) return null
        val host = runCatching { java.net.URI(pageUrl).host?.lowercase(Locale.ROOT) }.getOrNull()
        val matched = apis.mapNotNull { api ->
            val providerHost = runCatching { java.net.URI(api.mainUrl).host?.lowercase(Locale.ROOT) }.getOrNull()
            val sameProviderHost = host != null && providerHost != null &&
                (host == providerHost || host.endsWith(".$providerHost") || providerHost.endsWith(".$host"))
            if (sameProviderHost) api to providerHost!!.length else null
        }.maxByOrNull { it.second }?.first
        if (matched != null) return matched
        // A single-provider extension has an unambiguous API even when its page
        // uses an accepted alias/redirect host. Multi-provider extensions must
        // never silently dispatch a page to the first unrelated MainAPI.
        if (apis.size == 1) return apis.single()
        val registered = apis.joinToString { "${it.name}=${it.mainUrl}" }
        throw IllegalStateException(
            "تعذر اختيار MainAPI الصحيح: نطاق صفحة العمل '$host' لا يطابق أيًا من ${apis.size} واجهات الإضافة. " +
                "لن يتم اختيار أول API عشوائيًا. الواجهات المسجلة: $registered",
        )
    }

    /**
     * CloudStream providers occasionally return protocol-relative or relative media URLs.
     * Resolve them against the provider page before rejecting non-absolute strings.
     */
    private fun normalizeMediaUrl(raw: String, baseUrl: String): String? {
        val candidate = raw.trim()
        if (candidate.isBlank()) return null
        val resolved = runCatching {
            java.net.URI(baseUrl).resolve(candidate).toString()
        }.getOrNull() ?: return null
        return resolved.takeIf { isHttpUrl(it) }
    }

    private fun isHttpUrl(value: String): Boolean {
        val uri = runCatching { java.net.URI(value) }.getOrNull() ?: return false
        return (uri.scheme == "http" || uri.scheme == "https") && !uri.host.isNullOrBlank()
    }

    private fun isTrustedPluginUrl(value: String): Boolean {
        val uri = runCatching { java.net.URI(value) }.getOrNull() ?: return false
        return uri.scheme == "https" &&
            uri.host.equals("raw.githubusercontent.com", ignoreCase = true) &&
            uri.path.startsWith("/Abodabodd/re-3arabi/builds/")
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { input ->
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun ensureDexReadOnly(file: File) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && file.canWrite()) file.setReadOnly()
    }

    private fun safeFileName(value: String): String = value.replace(Regex("[^A-Za-z0-9._-]"), "_").take(90)
    private fun normalise(value: String): String = value.lowercase(Locale.ROOT).filter { it.isLetterOrDigit() }
    private fun normaliseTitle(value: String): String = value.lowercase(Locale.ROOT)
        .replace(Regex("[\\p{P}\\p{S}_ـ]+"), " ")
        .replace(Regex("\\s+"), " ")
        .trim()

    private fun tokenOverlap(a: String, b: String): Int {
        if (a.isBlank() || b.isBlank()) return 0
        val left = a.split(Regex("\\s+")).filter { it.length > 1 }.toSet()
        val right = b.split(Regex("\\s+")).filter { it.length > 1 }.toSet()
        return if (left.isEmpty() || right.isEmpty()) 0 else (left.intersect(right).size * 60 / maxOf(left.size, right.size))
    }

    private data class LinkAttempt(
        val links: List<ExtractorLink>,
        val returned: Boolean?,
        val failure: Throwable?,
    )

    private data class PluginDescriptor(
        val name: String,
        val internalName: String,
        val url: String,
        val version: Int,
        val expectedSize: Long,
        val sha256: String,
    )

    private data class LoadedPlugin(
        val descriptor: PluginDescriptor,
        val file: File,
        val classLoader: DexClassLoader,
        val plugin: Any,
        val apis: List<MainAPI>,
    )

    private companion object {
        const val TAG = "AramCloudStreamRuntime"
        const val PLUGIN_LIST_URL = "https://raw.githubusercontent.com/Abodabodd/re-3arabi/builds/plugins.json"
        const val USER_AGENT = "AramTV-CloudStreamRuntime/1.0"
        const val MAX_PLUGIN_BYTES = 12L * 1024L * 1024L
        const val MAX_SERVER_TARGETS = 12
        const val SERVER_TARGET_TIMEOUT_MS = 15_000L
        const val MAX_EPISODE_HTML_CHARS = 2_000_000
        const val BROWSER_USER_AGENT =
            "Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"

        val providerAliases = mapOf(
            "anime3rb" to "Anim3rb",
            "animephoenix" to "Anime-Phoenix",
            "anime4up" to "Anime4up",
            "animewitcher" to "Animewitcher",
            "asia2tv" to "Aia2tv 2",
            "brstej" to "Bristege",
            "egywatch" to "Egy",
            "eshek" to "eseek",
            "mycima" to "MyCimaProvider",
            "topcinema" to "Topcinema",
            "tuktukcima" to "TukTukcima",
            "tuniflexblog" to "TuniflexBlog",
            "dimatoon" to "dima-toon",
            "faselhd" to "Faselhd",
            "cimalight" to "Cimalight",
            "cinemana" to "cinemana",
        )
    }
}
