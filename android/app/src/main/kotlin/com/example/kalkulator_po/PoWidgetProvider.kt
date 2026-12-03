package com.example.kalkulator_po

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews

/// Provider homescreen widget Arsip PO.
///
/// FIX V9 — TEMPLATE INTENT UNTUK TIAP IKON:
/// FIX V9.1 — baris 58: R.id.header_widget -> R.id.widget_header,
/// karena layout po_widget_layout.xml memakai id widget_header.
/// (Error compile: Unresolved reference 'header_widget'.)
/// setPendingIntentTemplate dipasang ke ListView. Tiap ikon di tiap baris
/// sudah punya fill-in intent sendiri (aksi + dbId) dari PoWidgetService.
/// Android menggabungkan keduanya: tap ikon edit -> MainActivity dengan
/// action PO_WIDGET_AKSI + aksi="edit" + dbId PO itu. Tanpa template ini,
/// fill-in intent di Service tidak akan sampai ke mana-mana.
/// Tap header (judul Arsip PO) tetap cuma membuka aplikasi, tanpa aksi.
class PoWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.po_widget_layout)

            // Adapter daftar PO.
            val svc = Intent(context, PoWidgetService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                // data Uri unik per widget, supaya Intent-nya tidak tertukar.
                data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
            }
            views.setRemoteAdapter(R.id.daftar_statis, svc)
            views.setEmptyView(R.id.daftar_statis, R.id.widget_kosong)

            // ===== V9: TEMPLATE untuk tap ikon per baris =====
            val template = Intent(context, MainActivity::class.java).apply {
                action = "PO_WIDGET_AKSI"
            }
            val templatePi = PendingIntent.getActivity(
                context,
                0,
                template,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setPendingIntentTemplate(R.id.daftar_statis, templatePi)

            // Tap header -> buka aplikasi saja, tanpa aksi apa pun.
            val bukaApp = PendingIntent.getActivity(
                context,
                1,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_header, bukaApp)

            appWidgetManager.updateAppWidget(widgetId, views)
            appWidgetManager.notifyAppWidgetViewDataChanged(widgetId, R.id.daftar_statis)
        }
    }
}
