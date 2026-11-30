package com.example.kalkulator_po

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/// Provider homescreen widget Arsip PO.
/// Menampilkan daftar datar: header kastamer -> subheader tanggal -> daun PO.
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

    companion object {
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

            // Template klik: tiap baris PO mengisi extra 'po_dbid' sendiri.
            // FLAG_IMMUTABLE wajib di Android 12+ (API 31).
            val clickIntent = Intent(context, MainActivity::class.java).apply {
                action = "PO_WIDGET_BUKA_PO"
            }
            val clickPending = PendingIntent.getActivity(
                context,
                0,
                clickIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setPendingIntentTemplate(R.id.daftar_po, clickPending)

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
