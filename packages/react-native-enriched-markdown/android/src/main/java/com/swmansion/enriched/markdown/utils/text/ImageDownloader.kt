package com.swmansion.enriched.markdown.utils.text

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import androidx.annotation.VisibleForTesting
import androidx.core.graphics.createBitmap
import com.caverock.androidsvg.SVG
import okhttp3.Cache
import okhttp3.CacheControl
import okhttp3.Call
import okhttp3.Callback
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.math.ceil

object ImageDownloader {
  private const val TAG = "ImageDownloader"
  private const val MAX_SVG_SIDE = 4096f
  private const val EMBEDDED_SVG_SIDE = 64
  private const val MAX_BADGE_HEIGHT = 32
  private const val EMBEDDED_SVG = "data:image/svg+xml;base64,"
  private val EMBEDDED_SVG_REGEX = Regex(Regex.escape(EMBEDDED_SVG) + "([A-Za-z0-9+/=]++)")
  private const val DISK_CACHE_SIZE = 100L * 1024 * 1024
  private const val TIMEOUT = 15L

  private val mainHandler = Handler(Looper.getMainLooper())

  @Volatile
  private var client: OkHttpClient? = null

  // No disk cache: it keys by URL alone and would mix header sets.
  @Volatile
  private var headerClient: OkHttpClient? = null
  private var maxTargetWidth: Int = 0
  private var density: Float = 1f

  private val inFlight = HashMap<String, MutableList<(Bitmap?) -> Unit>>()

  /** Replaceable so unit tests never touch the network. */
  @VisibleForTesting
  internal var remoteLoader: (Context, String, Map<String, String>, (Bitmap?) -> Unit) -> Unit = ::fetch

  private fun getClient(context: Context): OkHttpClient =
    client ?: synchronized(this) {
      client ?: buildClient(context).also {
        client = it
        maxTargetWidth = context.applicationContext.resources.displayMetrics.widthPixels
        density = context.applicationContext.resources.displayMetrics.density
      }
    }

  private fun getHeaderClient(context: Context): OkHttpClient =
    headerClient ?: synchronized(this) {
      headerClient ?: getClient(context)
        .newBuilder()
        .cache(null)
        .build()
        .also { headerClient = it }
    }

  private fun buildClient(context: Context): OkHttpClient {
    val cacheDir = File(context.applicationContext.cacheDir, "enrm_image_cache")
    return OkHttpClient
      .Builder()
      .cache(Cache(cacheDir, DISK_CACHE_SIZE))
      .connectTimeout(TIMEOUT, TimeUnit.SECONDS)
      .readTimeout(TIMEOUT, TimeUnit.SECONDS)
      .build()
  }

  fun download(
    context: Context,
    url: String,
    headers: Map<String, String> = emptyMap(),
    callback: (Bitmap?) -> Unit,
  ) = remoteLoader(context, url, headers, callback)

  private fun fetch(
    context: Context,
    url: String,
    headers: Map<String, String>,
    callback: (Bitmap?) -> Unit,
  ) {
    val headers = ImageCache.normalizedHeaders(headers)
    val requestKey = ImageCache.requestKey(url, headers)

    ImageCache.getOriginal(requestKey)?.let {
      callback(it)
      return
    }

    synchronized(inFlight) {
      val existing = inFlight[requestKey]
      if (existing != null) {
        existing.add(callback)
        return
      }
      inFlight[requestKey] = mutableListOf(callback)
    }

    // OkHttp throws on a URL or header it cannot use; report that like any failed download.
    val request =
      try {
        Request
          .Builder()
          .url(url)
          .apply {
            headers.forEach { (name, value) -> addHeader(name, value) }
            // The HTTP cache keys by URL and server Vary, which may omit the headers
            // that make this request distinct; keep header-bearing responses out of it.
            if (headers.isNotEmpty()) {
              cacheControl(
                CacheControl
                  .Builder()
                  .noCache()
                  .noStore()
                  .build(),
              )
            }
          }.build()
      } catch (e: IllegalArgumentException) {
        Log.e(TAG, "Invalid image request: $url", e)
        dispatchCallbacks(requestKey, null)
        return
      }
    val client = if (headers.isEmpty()) getClient(context) else getHeaderClient(context)
    client.newCall(request).enqueue(
      object : Callback {
        override fun onResponse(
          call: Call,
          response: Response,
        ) {
          val bitmap =
            response.use {
              try {
                val bytes = it.body?.bytes() ?: return@use null
                decodeDownsampled(bytes, maxTargetWidth, density)
              } catch (_: OutOfMemoryError) {
                Log.e(TAG, "OOM decoding image: $url")
                null
              } catch (e: Exception) {
                Log.e(TAG, "Failed to decode image: $url", e)
                null
              }
            }

          bitmap?.let { ImageCache.putOriginal(requestKey, it) }
          dispatchCallbacks(requestKey, bitmap)
        }

        override fun onFailure(
          call: Call,
          e: IOException,
        ) {
          Log.e(TAG, "Failed to download image: $url", e)
          dispatchCallbacks(requestKey, null)
        }
      },
    )
  }

  private fun decodeDownsampled(
    bytes: ByteArray,
    targetWidth: Int,
    density: Float,
    maxDimension: Int? = null,
  ): Bitmap? {
    val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
    if (opts.outWidth <= 0 || opts.outHeight <= 0) return decodeSvg(bytes, targetWidth, density, maxDimension)
    return decodeWithSampleSize(opts, targetWidth, maxDimension) {
      BitmapFactory.decodeByteArray(bytes, 0, bytes.size, it)
    }
  }

  /**
   * Rasterizes SVG bytes, which BitmapFactory cannot read, at the screen density and no
   * wider than [targetWidth] (or [maxDimension] on the long side). Detected by content:
   * badge services serve SVG from URLs without an extension.
   */
  private fun decodeSvg(
    bytes: ByteArray,
    targetWidth: Int,
    density: Float,
    maxDimension: Int?,
  ): Bitmap? {
    val source = String(bytes, Charsets.UTF_8)
    if (!source.contains("<svg")) return null
    return try {
      renderSvg(rasterizeEmbeddedSvgs(source, density)) { width, height ->
        val limit = if (maxDimension != null) maxDimension / maxOf(width, height) else targetWidth / width
        minOf(density, limit, MAX_SVG_SIDE / maxOf(width, height))
      }
    } catch (e: Exception) {
      Log.e(TAG, "Failed to decode SVG", e)
      null
    } catch (_: StackOverflowError) {
      // AndroidSVG walks the document recursively.
      Log.e(TAG, "SVG is nested too deeply")
      null
    }
  }

  // AndroidSVG draws an <image> only from raster data, and Shields embeds its logos as SVG.
  private fun rasterizeEmbeddedSvgs(
    source: String,
    density: Float,
  ): String {
    if (!source.contains(EMBEDDED_SVG)) return source
    return EMBEDDED_SVG_REGEX.replace(source) { match ->
      val svg = String(Base64.decode(match.groupValues[1], Base64.DEFAULT), Charsets.UTF_8)
      val bitmap =
        renderSvg(svg) { width, height -> EMBEDDED_SVG_SIDE * density / maxOf(width, height) }
          ?: return@replace match.value
      val png = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
      "data:image/png;base64," + Base64.encodeToString(png.toByteArray(), Base64.NO_WRAP)
    }
  }

  private inline fun renderSvg(
    source: String,
    scaleFor: (width: Float, height: Float) -> Float,
  ): Bitmap? {
    val svg = SVG.getFromString(source)
    val viewBox = svg.documentViewBox
    val width = svg.documentWidth.takeIf { it > 0f } ?: viewBox?.width() ?: return null
    val height = svg.documentHeight.takeIf { it > 0f } ?: viewBox?.height() ?: return null
    if (width <= 0f || height <= 0f) return null
    // Without a viewBox the document draws at its own size instead of scaling to the bitmap.
    if (viewBox == null) svg.setDocumentViewBox(0f, 0f, width, height)
    // A root width and height draw at that many pixels, ignoring the larger viewport.
    svg.setDocumentWidth("100%")
    svg.setDocumentHeight("100%")
    val scale = scaleFor(width, height)
    val bitmap = createBitmap(ceil(width * scale).toInt().coerceAtLeast(1), ceil(height * scale).toInt().coerceAtLeast(1))
    svg.renderToCanvas(Canvas(bitmap), RectF(0f, 0f, bitmap.width.toFloat(), bitmap.height.toFloat()))
    // Tells an SVG, drawn at the screen density, from a raster image (see isBadge).
    bitmap.density = Bitmap.DENSITY_NONE
    return bitmap
  }

  /** Whether an image is an SVG no taller than a badge at its own size, so it reads as part of its line. */
  fun isBadge(
    bitmap: Bitmap,
    density: Float,
  ): Boolean = bitmap.density == Bitmap.DENSITY_NONE && bitmap.height <= MAX_BADGE_HEIGHT * density

  fun decodeBytesDownsampled(
    context: Context,
    bytes: ByteArray,
    maxDimension: Int? = null,
  ): Bitmap? = context.resources.displayMetrics.let { decodeDownsampled(bytes, it.widthPixels, it.density, maxDimension) }

  fun decodeFileDownsampled(
    context: Context,
    path: String,
    maxDimension: Int? = null,
  ): Bitmap? {
    val targetWidth = context.resources.displayMetrics.widthPixels
    val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(path, opts)
    if (opts.outWidth <= 0 || opts.outHeight <= 0) {
      val file = File(path).takeIf { it.isFile } ?: return null
      return decodeSvg(file.readBytes(), targetWidth, context.resources.displayMetrics.density, maxDimension)
    }
    return decodeWithSampleSize(opts, targetWidth, maxDimension) {
      BitmapFactory.decodeFile(path, it)
    }
  }

  private inline fun decodeWithSampleSize(
    opts: BitmapFactory.Options,
    targetWidth: Int,
    maxDimension: Int?,
    decode: (BitmapFactory.Options) -> Bitmap?,
  ): Bitmap? {
    if (opts.outWidth <= 0 || opts.outHeight <= 0) return null
    opts.inSampleSize =
      if (maxDimension == null) {
        calculateInSampleSize(opts.outWidth, targetWidth)
      } else {
        var sample = 1
        val limit = maxDimension.coerceAtLeast(1).toLong()
        while (maxOf(opts.outWidth, opts.outHeight).toLong() > limit * sample) sample *= 2
        sample
      }
    opts.inJustDecodeBounds = false
    return decode(opts)
  }

  private fun calculateInSampleSize(
    srcWidth: Int,
    reqWidth: Int,
  ): Int {
    if (srcWidth in 0..reqWidth) return 1
    return Integer.highestOneBit(srcWidth / reqWidth)
  }

  private fun dispatchCallbacks(
    requestKey: String,
    bitmap: Bitmap?,
  ) {
    val callbacks = synchronized(inFlight) { inFlight.remove(requestKey) } ?: return
    mainHandler.post {
      callbacks.forEach { it(bitmap) }
    }
  }
}
