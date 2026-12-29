package com.mich94al.serial_tracker

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class SerialTrackerWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.serial_tracker_widget).apply {
                val launchIntent = HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java,
                )
                setOnClickPendingIntent(R.id.widget_header, launchIntent)

                val watchingCount = widgetData.getInt("watching_count", 0)
                val rowIds = intArrayOf(R.id.widget_row_0, R.id.widget_row_1, R.id.widget_row_2)
                val titleIds = intArrayOf(R.id.widget_title_0, R.id.widget_title_1, R.id.widget_title_2)
                val subtitleIds = intArrayOf(R.id.widget_subtitle_0, R.id.widget_subtitle_1, R.id.widget_subtitle_2)
                val buttonIds = intArrayOf(R.id.widget_btn_0, R.id.widget_btn_1, R.id.widget_btn_2)

                var visibleRows = 0
                for (i in 0..2) {
                    val seriesId = widgetData.getInt("item_${i}_id", -1)
                    val title = widgetData.getString("item_${i}_title", "") ?: ""
                    val nextEp = widgetData.getString("item_${i}_next", "") ?: ""
                    val progress = widgetData.getString("item_${i}_progress", "") ?: ""

                    if (i < watchingCount && seriesId > 0 && title.isNotEmpty()) {
                        visibleRows++
                        setViewVisibility(rowIds[i], View.VISIBLE)
                        setTextViewText(titleIds[i], title)
                        val subtitle = if (progress.isNotEmpty()) {
                            "$nextEp • $progress"
                        } else {
                            nextEp
                        }
                        setTextViewText(subtitleIds[i], subtitle)

                        val incrementUri = Uri.parse("serialtracker://increment?seriesId=$seriesId")
                        val incrementIntent = HomeWidgetBackgroundIntent.getBroadcast(
                            context,
                            incrementUri,
                        )
                        setOnClickPendingIntent(buttonIds[i], incrementIntent)
                    } else {
                        setViewVisibility(rowIds[i], View.GONE)
                    }
                }

                setViewVisibility(
                    R.id.widget_empty,
                    if (visibleRows == 0) View.VISIBLE else View.GONE,
                )

                val nextPremiere = widgetData.getString("next_premiere", "") ?: ""
                if (nextPremiere.isNotEmpty()) {
                    setViewVisibility(R.id.widget_premiere, View.VISIBLE)
                    setTextViewText(R.id.widget_premiere, nextPremiere)
                } else {
                    setViewVisibility(R.id.widget_premiere, View.GONE)
                }
            }

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }
}
