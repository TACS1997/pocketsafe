package com.budget.tracker_app

// PocketSafe: info widgets (left to spend, account balances, budget progress). The app writes
// "<prefix>Title", "<prefix>Big" and "<prefix>Lines" with HomeWidget; tapping opens the app.
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

open class PsInfoWidgetProvider(private val prefix: String) : HomeWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray, widgetData: SharedPreferences) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.ps_info_widget_layout).apply {
                setTextViewText(R.id.ps_title, widgetData.getString(prefix + "Title", null) ?: "PocketSafe")
                setTextViewText(R.id.ps_big, widgetData.getString(prefix + "Big", null) ?: "")
                setTextViewText(R.id.ps_lines, widgetData.getString(prefix + "Lines", null) ?: "Open PocketSafe once to fill this in")
                try {
                    setInt(R.id.widget_background, "setColorFilter", android.graphics.Color.parseColor(widgetData.getString("widgetColorBackground", null) ?: "#FFFFFF"))
                    setInt(R.id.widget_background, "setImageAlpha", Integer.parseInt(widgetData.getString("widgetAlpha", null) ?: "255"))
                    val text = android.graphics.Color.parseColor(widgetData.getString("widgetColorText", null) ?: "#000000")
                    setInt(R.id.ps_title, "setTextColor", text)
                    setInt(R.id.ps_big, "setTextColor", text)
                    setInt(R.id.ps_lines, "setTextColor", text)
                } catch (e: Exception) {}
                setOnClickPendingIntent(R.id.widget_container,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, Uri.parse("pocketsafeWidget")))
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}

class LeftToSpendWidgetProvider : PsInfoWidgetProvider("psLeft")
class BalancesWidgetProvider : PsInfoWidgetProvider("psBalances")
class BudgetWidgetProvider : PsInfoWidgetProvider("psBudget")
