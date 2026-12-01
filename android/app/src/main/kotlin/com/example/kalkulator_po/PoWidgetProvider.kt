package com.example.kalkulator_po // SAMA dengan MainActivity.kt / applicationId
// FIX_TAP_FOLDER_V3 — file ini yang bikin folder bisa ditap. Kalau baris ini tidak ada di filemu, berarti file LAMA yang masih kepasang.

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/// Provider homescreen widget Arsip PO.
/// Folder kastamer / tanggal bisa BUKA-TUTUP seperti arsip in-app:
/// tap folder -> toggle, tap lagi -> tutup. State buka disimpan di
/// SharedPreferences 'po_widget_buka' (StringSet 'buka'), dibaca factory.
/// Tap daun PO membuka aplikasi; MainActivity menyimpan dbId-nya, lalu Dart
/// (PoHomescreenSync.ambilPoDibuka) membuka PO tersebut lewat _muatPO.
class PoWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        // Klik baris dari ListView: template broadcast + fill-in intent per baris.
        when (intent.action) {
            ACTION_TOGGLE_FOLDER -> {
                // Tap folder kastamer / tanggal: toggle buka-tutup, lalu refresh.
                val kunci = intent.getStringExtra(EXTRA_FOLDER) ?: return
                val prefs = context.getSharedPreferences(PREFS_BUKA, Context.MODE_PRIVATE)
                val buka = prefs.getStringSet(KEY_BUKA, emptySet())?.toMutableSet()
                    ?: mutableSetOf()
                if (!buka.add(kunci)) buka.remove(kunci)
                prefs.edit().putStringSet(KEY_BUKA, buka).apply()
                refreshSemua(context)
                return
            }
            ACTION_BUKA_PO, ACTION_EDIT_PO, ACTION_PREVIEW_PO,
            ACTION_PDF_PO, ACTION_HAPUS_PO -> {
                // Tap baris / tombol PO: teruskan ke MainActivity dengan
                // action yang SAMA (buka/edit/preview/pdf/hapus) + po_dbid,
                // supaya MainActivity + Dart tahu aksi mana yang diminta.
                val buka = Intent(context, MainActivity::class.java).apply {
                    action = intent.action
                    putExtra(EXTRA_PO_DBID, intent.getIntExtra(EXTRA_PO_DBID, -1))
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(buka)
                return
            }
        }
        super.onReceive(context, intent)
        // Dipanggil saat Flutter kirim broadcast update lewat MethodChannel.
        if (intent.action == AppWidgetManager.ACTION_APPWIDGET_UPDATE) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PoWidgetProvider::class.java)
            )
            onUpdate(context, manager, ids)
        }
    }

    companion object {
        const val ACTION_TOGGLE_FOLDER = "PO_WIDGET_TOGGLE_FOLDER"
        const val ACTION_BUKA_PO = "PO_WIDGET_BUKA_PO"
        const val ACTION_EDIT_PO = "PO_WIDGET_EDIT_PO"
        const val ACTION_PREVIEW_PO = "PO_WIDGET_PREVIEW_PO"
        const val ACTION_PDF_PO = "PO_WIDGET_PDF_PO"
        const val ACTION_HAPUS_PO = "PO_WIDGET_HAPUS_PO"
        const val EXTRA_FOLDER = "folder"
        const val EXTRA_PO_DBID = "po_dbid"
        const val PREFS_BUKA = "po_widget_buka"
        const val KEY_BUKA = "buka"

        fun refreshSemua(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PoWidgetProvider::class.java)
            )
            for (id in ids) updateAppWidget(context, manager, id)
        }

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val views = RemoteViews(context.packageName, R.layout.po_widget_layout)

            // Daftar PO: RemoteViewsService yang membaca snapshot JSON.
            val serviceIntent = Intent(context, PoWidgetService::class.java)
            views.setRemoteAdapter(R.id.daftar_po, serviceIntent)
            views.setEmptyView(R.id.daftar_po, R.id.widget_kosong)

            // Template klik SEMUA baris: broadcast ke provider ini.
            // Tiap baris mengisi action + extra sendiri lewat fill-in intent:
            // folder -> ACTION_TOGGLE_FOLDER, PO -> ACTION_BUKA_PO.
            // FLAG_IMMUTABLE wajib di Android 12+ (API 31).
            val klikTemplate = Intent(context, PoWidgetProvider::class.java).apply {
                action = "PO_WIDGET_KLIK_BARIS"
            }
            val klikPending = PendingIntent.getBroadcast(
                context,
                0,
                klikTemplate,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setPendingIntentTemplate(R.id.daftar_po, klikPending)

            // Header: tap buka aplikasi biasa (tanpa PO tertentu).
            val bukaApp = PendingIntent.getActivity(
                context,
                1,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header, bukaApp)

            appWidgetManager.updateAppWidget(appWidgetId, views)
            // Beri tahu ListView bahwa datanya berubah.
            appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.daftar_po)
        }
    }
}
