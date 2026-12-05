package com.smart_money_tracker

import android.content.Context
import android.util.Log
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

class DailySummaryWorker(
    context: Context,
    workerParams: WorkerParameters
) : Worker(context, workerParams) {

    override fun doWork(): Result {
        return try {
            val prefs = applicationContext.getSharedPreferences(
                "FlutterSharedPreferences",
                Context.MODE_PRIVATE
            )
            val isEnabled = prefs.getBoolean("flutter.is_daily_reminder_enabled", true)
            if (!isEnabled) {
                DailySummaryReceiver.cancelAlarm(applicationContext)
                return Result.success()
            }

            // Always ensure the exact AlarmManager alarm for 9:30 PM is armed
            DailySummaryReceiver.scheduleNextAlarm(applicationContext)

            // Fallback safety net: if 9:30 PM already passed today and the alarm was
            // delayed or dropped by Doze/reboot, post today's summary once now.
            val now = Calendar.getInstance()
            val hour = now.get(Calendar.HOUR_OF_DAY)
            val minute = now.get(Calendar.MINUTE)
            val isPastTargetToday =
                hour > DailySummaryReceiver.TARGET_HOUR ||
                    (hour == DailySummaryReceiver.TARGET_HOUR &&
                        minute >= DailySummaryReceiver.TARGET_MINUTE)

            if (isPastTargetToday) {
                val todayPrefix = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date())
                val lastPostedDate = prefs.getString(DailySummaryReceiver.PREF_LAST_POSTED_DATE, null)
                if (lastPostedDate != todayPrefix) {
                    Log.d(
                        DailySummaryReceiver.TAG,
                        "Watchdog detected missed 9:30 PM summary for $todayPrefix. Triggering fallback."
                    )
                    DailySummaryReceiver.triggerDailySummaryNotification(applicationContext)
                }
            }

            Result.success()
        } catch (e: Exception) {
            Log.e(DailySummaryReceiver.TAG, "Error in DailySummaryWorker", e)
            Result.retry()
        }
    }
}
