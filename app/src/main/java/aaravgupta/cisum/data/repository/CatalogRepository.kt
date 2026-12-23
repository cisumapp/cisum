package aaravgupta.cisum.data.repository

import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.data.remote.swift.ChartItem
import aaravgupta.cisum.data.remote.swift.MusicArtist
import aaravgupta.cisum.data.remote.swift.MusicPlaylist
import aaravgupta.cisum.data.remote.swift.SwiftCatalog
import aaravgupta.cisum.di.ApplicationScope
import android.content.Context
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Catalog reads over the Swift SDKs. Charts are cached like iOS's DiscoverCache: the last
 * ones show at once, and a caller refreshes them once they are old. Concurrent asks share a request.
 */
@Singleton
class CatalogRepository @Inject constructor(
    @ApplicationContext context: Context,
    @ApplicationScope private val scope: CoroutineScope,
) {
    private val cacheDir = File(context.cacheDir, "charts").apply { mkdirs() }
    private val inFlight = HashMap<String, Deferred<List<ChartItem>>>()
    private val lock = Mutex()

    /** A chart as last fetched, however old, and when that was. */
    class CachedChart(val items: List<ChartItem>, val fetchedAt: Long)

    suspend fun cachedChart(kind: String, country: String): CachedChart? = readCache("$kind-$country")

    /** kind: topSongs | topVideos | topArtists | trending. Always from the network, then cached. */
    suspend fun charts(kind: String, country: String): List<ChartItem> {
        val key = "$kind-$country"
        return lock.withLock {
            inFlight[key] ?: scope.async {
                try {
                    SwiftCatalog.charts(kind, country).also { writeCache(key, it) }
                } finally {
                    lock.withLock { inFlight.remove(key) }
                }
            }.also { inFlight[key] = it }
        }.await()
    }

    suspend fun suggestions(query: String): List<String> = SwiftCatalog.suggestions(query)

    private suspend fun readCache(key: String): CachedChart? = withContext(Dispatchers.IO) {
        val f = File(cacheDir, "$key.json")
        if (!f.exists()) return@withContext null
        runCatching {
            val a = JSONArray(f.readText())
            (0 until a.length()).map { i ->
                a.getJSONObject(i).let { ChartItem(it.getString("id"), it.optString("title"), it.optString("subtitle"), it.optString("rank"), it.optString("thumbnailUrl").ifEmpty { null }, it.optString("type")) }
            }.let { CachedChart(it, f.lastModified()) }
        }.getOrNull()
    }

    private suspend fun writeCache(key: String, items: List<ChartItem>) = withContext(Dispatchers.IO) {
        runCatching {
            File(cacheDir, "$key.json").writeText(JSONArray(items.map {
                JSONObject().put("id", it.id).put("title", it.title).put("subtitle", it.subtitle).put("rank", it.rank)
                    .put("thumbnailUrl", it.thumbnailUrl ?: "").put("type", it.type)
            }).toString())
        }
    }
}
