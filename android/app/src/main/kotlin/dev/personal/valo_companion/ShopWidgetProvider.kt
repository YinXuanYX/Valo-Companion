package dev.personal.valo_companion

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.text.format.DateFormat
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.util.Date
import java.util.Locale

class ShopWidgetProvider : AppWidgetProvider() {
    companion object {
        private const val REQUEST_OPEN_SHOP = 1001
        private const val WIDE_MIN_WIDTH_DP = 360
        private const val TARGET_THUMB_WIDTH_PX = 200
        private const val FALLBACK_TIER_ARGB = 0xFF8E9AA3.toInt()

        private val CELL_IDS = intArrayOf(R.id.skin_cell_0, R.id.skin_cell_1, R.id.skin_cell_2, R.id.skin_cell_3)
        private val TIER_IDS = intArrayOf(R.id.skin_tier_0, R.id.skin_tier_1, R.id.skin_tier_2, R.id.skin_tier_3)
        private val THUMB_IDS = intArrayOf(R.id.skin_thumb_0, R.id.skin_thumb_1, R.id.skin_thumb_2, R.id.skin_thumb_3)
        private val STAR_IDS = intArrayOf(R.id.skin_star_0, R.id.skin_star_1, R.id.skin_star_2, R.id.skin_star_3)
        private val NAME_IDS = intArrayOf(R.id.skin_name_0, R.id.skin_name_1, R.id.skin_name_2, R.id.skin_name_3)
        private val PRICE_IDS = intArrayOf(R.id.skin_price_0, R.id.skin_price_1, R.id.skin_price_2, R.id.skin_price_3)

        fun refreshAll(ctx: Context) {
            val manager = AppWidgetManager.getInstance(ctx) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(ctx, ShopWidgetProvider::class.java))
            if (ids.isEmpty()) return
            updateWidgets(ctx, manager, ids)
        }

        fun hasWidget(ctx: Context): Boolean {
            val manager = AppWidgetManager.getInstance(ctx) ?: return false
            return manager.getAppWidgetIds(ComponentName(ctx, ShopWidgetProvider::class.java)).isNotEmpty()
        }

        private fun updateWidgets(ctx: Context, manager: AppWidgetManager, ids: IntArray) {
            val snapshot = readSnapshot(ctx)
            val bitmaps = if (snapshot.effectiveStatus == Status.OK) {
                val thumbsDir = File(ctx.filesDir, "widget_thumbs")
                snapshot.skins.map { decodeThumb(thumbsDir, it.thumb) }
            } else {
                emptyList()
            }
            val tapIntent = openShopPendingIntent(ctx)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val narrow = buildRemoteViews(ctx, R.layout.widget_shop, snapshot, bitmaps, tapIntent)
                val wide = buildRemoteViews(ctx, R.layout.widget_shop_wide, snapshot, bitmaps, tapIntent)
                val sized = RemoteViews(
                    mapOf(
                        SizeF(180f, 90f) to narrow,
                        SizeF(WIDE_MIN_WIDTH_DP.toFloat(), 90f) to wide,
                    ),
                )
                for (id in ids) {
                    manager.updateAppWidget(id, sized)
                }
                return
            }

            for (id in ids) {
                val minWidth = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                val layoutId = if (minWidth >= WIDE_MIN_WIDTH_DP) R.layout.widget_shop_wide else R.layout.widget_shop
                manager.updateAppWidget(id, buildRemoteViews(ctx, layoutId, snapshot, bitmaps, tapIntent))
            }
        }

        private fun buildRemoteViews(
            ctx: Context,
            layoutId: Int,
            snapshot: ParsedSnapshot,
            bitmaps: List<Bitmap?>,
            tapIntent: PendingIntent,
        ): RemoteViews {
            val views = RemoteViews(ctx.packageName, layoutId)
            views.setOnClickPendingIntent(R.id.widget_root, tapIntent)

            val isOk = snapshot.effectiveStatus == Status.OK
            views.setViewVisibility(R.id.widget_wishlist_pill, if (isOk && snapshot.wishlistHit) View.VISIBLE else View.GONE)

            val expiresAtMs = snapshot.expiresAtMs
            if (isOk && expiresAtMs != null) {
                val timeText = DateFormat.getTimeFormat(ctx).format(Date(expiresAtMs))
                views.setTextViewText(R.id.widget_reset_time, "Resets $timeText")
                views.setViewVisibility(R.id.widget_reset_time, View.VISIBLE)
            } else {
                views.setViewVisibility(R.id.widget_reset_time, View.GONE)
            }

            if (!isOk) {
                views.setViewVisibility(R.id.widget_grid, View.GONE)
                views.setViewVisibility(R.id.widget_message, View.VISIBLE)
                views.setTextViewText(
                    R.id.widget_message,
                    when (snapshot.effectiveStatus) {
                        Status.SIGNED_OUT -> "Sign in to Valo Companion to see your daily shop"
                        Status.SESSION_EXPIRED -> "Riot session expired. Tap to sign in again."
                        Status.NO_SHOP -> "Tap to load today's shop"
                        Status.OK -> ""
                    },
                )
                return views
            }

            views.setViewVisibility(R.id.widget_message, View.GONE)
            views.setViewVisibility(R.id.widget_grid, View.VISIBLE)

            for (i in 0 until 4) {
                if (i >= snapshot.skins.size) {
                    views.setViewVisibility(CELL_IDS[i], View.INVISIBLE)
                    continue
                }
                val skin = snapshot.skins[i]
                views.setViewVisibility(CELL_IDS[i], View.VISIBLE)
                views.setInt(
                    CELL_IDS[i],
                    "setBackgroundResource",
                    if (skin.starred) R.drawable.widget_cell_starred else R.drawable.widget_cell,
                )
                views.setInt(TIER_IDS[i], "setBackgroundColor", skin.tierArgb)
                views.setViewVisibility(STAR_IDS[i], if (skin.starred) View.VISIBLE else View.GONE)
                views.setTextViewText(NAME_IDS[i], skin.name)
                views.setTextViewText(PRICE_IDS[i], String.format(Locale.US, "%,d VP", skin.vp))
                val bmp = bitmaps.getOrNull(i)
                if (bmp != null) {
                    views.setImageViewBitmap(THUMB_IDS[i], bmp)
                } else {
                    views.setImageViewResource(THUMB_IDS[i], R.drawable.widget_thumb_placeholder)
                }
            }
            return views
        }

        private fun openShopPendingIntent(ctx: Context): PendingIntent {
            val intent = Intent(ctx, MainActivity::class.java).apply {
                putExtra("openTab", "shop")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }
            return PendingIntent.getActivity(
                ctx,
                REQUEST_OPEN_SHOP,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        private fun readSnapshot(ctx: Context): ParsedSnapshot {
            return try {
                val file = File(ctx.filesDir, "widget_shop.json")
                if (!file.isFile) return ParsedSnapshot(Status.NO_SHOP)
                val obj = JSONObject(file.readText())
                if (obj.optInt("v", -1) != 1) return ParsedSnapshot(Status.NO_SHOP)

                val rawStatus = when (obj.optString("status", "")) {
                    "signedOut" -> Status.SIGNED_OUT
                    "sessionExpired" -> Status.SESSION_EXPIRED
                    "noShop" -> Status.NO_SHOP
                    "ok" -> Status.OK
                    else -> Status.NO_SHOP
                }
                val expiresAtMs = if (obj.has("expiresAtMs") && !obj.isNull("expiresAtMs")) {
                    obj.getLong("expiresAtMs")
                } else {
                    null
                }
                val wishlistHit = obj.optBoolean("wishlistHit", false)
                val skinsArr = obj.optJSONArray("skins")
                val skins = buildList {
                    if (skinsArr != null) {
                        val count = minOf(4, skinsArr.length())
                        for (i in 0 until count) {
                            val item = skinsArr.optJSONObject(i) ?: continue
                            add(
                                ParsedSkin(
                                    name = item.optString("name", ""),
                                    vp = item.optInt("vp", 0),
                                    tierArgb = item.optLong("tierArgb", FALLBACK_TIER_ARGB.toLong()).toInt(),
                                    starred = item.optBoolean("starred", false),
                                    thumb = item.optString("thumb", ""),
                                ),
                            )
                        }
                    }
                }
                val expired = rawStatus == Status.OK &&
                    (skins.isEmpty() || (expiresAtMs != null && expiresAtMs <= System.currentTimeMillis()))
                val effective = if (expired) Status.NO_SHOP else rawStatus
                ParsedSnapshot(effective, expiresAtMs, wishlistHit, skins)
            } catch (_: Exception) {
                ParsedSnapshot(Status.NO_SHOP)
            }
        }

        private fun decodeThumb(thumbsDir: File, fileName: String): Bitmap? {
            if (fileName.isBlank()) return null
            val safeName = File(fileName).name
            if (safeName.isBlank() || safeName != fileName) return null
            val file = File(thumbsDir, safeName)
            if (!file.isFile) return null
            return try {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.absolutePath, bounds)
                if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
                var sampleSize = 1
                while (bounds.outWidth / (sampleSize * 2) >= TARGET_THUMB_WIDTH_PX * 3 / 4) {
                    sampleSize *= 2
                }
                val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
                BitmapFactory.decodeFile(file.absolutePath, opts)
            } catch (_: Throwable) {
                null
            }
        }
    }

    private enum class Status { SIGNED_OUT, SESSION_EXPIRED, NO_SHOP, OK }

    private data class ParsedSkin(
        val name: String,
        val vp: Int,
        val tierArgb: Int,
        val starred: Boolean,
        val thumb: String,
    )

    private data class ParsedSnapshot(
        val effectiveStatus: Status,
        val expiresAtMs: Long? = null,
        val wishlistHit: Boolean = false,
        val skins: List<ParsedSkin> = emptyList(),
    )

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        updateWidgets(context, appWidgetManager, appWidgetIds)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        updateWidgets(context, appWidgetManager, intArrayOf(appWidgetId))
    }
}
