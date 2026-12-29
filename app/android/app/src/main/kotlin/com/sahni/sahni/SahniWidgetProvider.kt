package com.sahni.sahni

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class SahniWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (widgetId in appWidgetIds) {
            updateSingleWidget(context, appWidgetManager, widgetId)
        }
    }

    companion object {
        private const val PREFS = "sahni_widget_prefs"

        fun saveAndRefresh(
            context: Context,
            consumedKcal: Int,
            goalKcal: Int,
            waterCups: Int,
            waterGoal: Int
        ) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putInt("consumedKcal", consumedKcal)
                .putInt("goalKcal", goalKcal)
                .putInt("waterCups", waterCups)
                .putInt("waterGoal", waterGoal)
                .apply()

            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, SahniWidgetProvider::class.java))
            for (id in ids) {
                updateSingleWidget(context, mgr, id)
            }
        }

        private fun updateSingleWidget(
            context: Context,
            mgr: AppWidgetManager,
            widgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val consumed = prefs.getInt("consumedKcal", 0)
            val goal = prefs.getInt("goalKcal", 2000)
            val water = prefs.getInt("waterCups", 0)
            val waterGoal = prefs.getInt("waterGoal", 8)
            val remaining = (goal - consumed).coerceAtLeast(0)

            val views = RemoteViews(context.packageName, R.layout.sahni_widget)
            views.setTextViewText(R.id.widget_remaining, "$remaining سعرة متبقية")
            views.setTextViewText(R.id.widget_sub, "المستهلك: $consumed / $goal  •  ماء: $water / $waterGoal")

            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (launchIntent != null) {
                val pending = PendingIntent.getActivity(
                    context,
                    0,
                    launchIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.widget_root, pending)
            }
            mgr.updateAppWidget(widgetId, views)
        }
    }
}
