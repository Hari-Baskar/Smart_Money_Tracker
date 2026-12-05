package com.smart_money_tracker

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import java.text.DecimalFormat
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit

class DailySummaryReceiver : BroadcastReceiver() {

    companion object {
        const val TAG = "DAILY_SUMMARY"
        const val ACTION_TRIGGER_SUMMARY = "com.smart_money_tracker.ACTION_TRIGGER_DAILY_SUMMARY"
        const val CHANNEL_ID = "daily_summary_channel_id"
        const val NOTIFICATION_ID = 100
        const val TARGET_HOUR = 21   // 9 PM
        const val TARGET_MINUTE = 30 // 30 mins -> 9:30 PM
        const val WORK_NAME = "finzo_daily_summary_watchdog"
        const val PREF_LAST_POSTED_DATE = "flutter.last_daily_summary_date"

        fun scheduleNextAlarm(context: Context, isFromTrigger: Boolean = false) {
            try {
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val isEnabled = prefs.getBoolean("flutter.is_daily_reminder_enabled", true)
                if (!isEnabled) {
                    Log.d(TAG, "Daily reminder disabled in preferences. Skipping schedule.")
                    cancelAlarm(context)
                    return
                }

                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return

                val bufferMs = if (isFromTrigger) 120_000L else 0L
                val calendar = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, TARGET_HOUR)
                    set(Calendar.MINUTE, TARGET_MINUTE)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)

                    // 2-minute buffer when rescheduling from trigger prevents scheduling for the
                    // same day if Android wakes the receiver slightly early around 21:30.
                    if (timeInMillis <= System.currentTimeMillis() + bufferMs) {
                        add(Calendar.DAY_OF_YEAR, 1)
                    }
                }

                val intent = Intent(context, DailySummaryReceiver::class.java).apply {
                    action = ACTION_TRIGGER_SUMMARY
                }

                val pendingIntent = PendingIntent.getBroadcast(
                    context,
                    NOTIFICATION_ID,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    if (alarmManager.canScheduleExactAlarms()) {
                        alarmManager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            calendar.timeInMillis,
                            pendingIntent
                        )
                    } else {
                        alarmManager.setAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            calendar.timeInMillis,
                            pendingIntent
                        )
                    }
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setExactAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        calendar.timeInMillis,
                        pendingIntent
                    )
                } else {
                    alarmManager.setExact(
                        AlarmManager.RTC_WAKEUP,
                        calendar.timeInMillis,
                        pendingIntent
                    )
                }

                scheduleWatchdog(context)
                Log.d(TAG, "Scheduled next daily summary alarm for: ${Date(calendar.timeInMillis)}")
            } catch (e: Exception) {
                Log.e(TAG, "Error scheduling daily summary alarm", e)
            }
        }

        fun scheduleWatchdog(context: Context) {
            try {
                val workRequest = PeriodicWorkRequest.Builder(
                    DailySummaryWorker::class.java,
                    4, TimeUnit.HOURS,
                    30, TimeUnit.MINUTES
                )
                    .setInitialDelay(4, TimeUnit.HOURS)
                    .build()

                WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                    WORK_NAME,
                    ExistingPeriodicWorkPolicy.KEEP,
                    workRequest
                )
            } catch (e: Exception) {
                Log.e(TAG, "Error scheduling WorkManager watchdog", e)
            }
        }

        fun cancelAlarm(context: Context) {
            try {
                val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val intent = Intent(context, DailySummaryReceiver::class.java).apply {
                    action = ACTION_TRIGGER_SUMMARY
                }
                val pendingIntent = PendingIntent.getBroadcast(
                    context,
                    NOTIFICATION_ID,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                alarmManager.cancel(pendingIntent)
                try {
                    WorkManager.getInstance(context).cancelUniqueWork(WORK_NAME)
                } catch (_: Exception) {}
                Log.d(TAG, "Cancelled daily summary alarm and watchdog")
            } catch (e: Exception) {
                Log.e(TAG, "Error cancelling daily summary alarm", e)
            }
        }

        fun triggerDailySummaryNotification(context: Context) {
            try {
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val isEnabled = prefs.getBoolean("flutter.is_daily_reminder_enabled", true)
                if (!isEnabled) {
                    Log.d(TAG, "Daily reminder disabled, not showing notification.")
                    return
                }

                val uid = prefs.getString("flutter.current_user_uid", null)
                if (uid.isNullOrEmpty()) {
                    Log.d(TAG, "No logged-in user UID found for daily summary.")
                    return
                }

                val todayPrefix = SimpleDateFormat("yyyy-MM-dd", Locale.getDefault()).format(Date())
                val lastPostedDate = prefs.getString(PREF_LAST_POSTED_DATE, null)
                if (lastPostedDate == todayPrefix) {
                    Log.d(TAG, "Daily summary already posted for $todayPrefix. Skipping duplicate.")
                    return
                }

                var totalIncome = 0.0
                var totalExpense = 0.0

                val dbFile = context.getDatabasePath("transactions_$uid.db")
                if (dbFile.exists()) {
                    val db = SQLiteDatabase.openDatabase(
                        dbFile.absolutePath,
                        null,
                        SQLiteDatabase.OPEN_READONLY
                    )
                    try {
                        val cursor = db.rawQuery(
                            "SELECT type, SUM(amount) FROM transactions WHERE date LIKE ? GROUP BY type",
                            arrayOf("$todayPrefix%")
                        )

                        if (cursor.moveToFirst()) {
                            do {
                                val type = cursor.getString(0) ?: ""
                                val sum = cursor.getDouble(1)
                                if (type.equals("credit", ignoreCase = true)) {
                                    totalIncome += sum
                                } else {
                                    totalExpense += sum
                                }
                            } while (cursor.moveToNext())
                        }
                        cursor.close()
                    } catch (e: Exception) {
                        Log.e(TAG, "Error querying today's transactions for daily summary", e)
                    } finally {
                        db.close()
                    }
                } else {
                    Log.d(TAG, "Database file does not exist yet for UID: $uid. Sending 0-total reminder.")
                }

                val rawName = prefs.getString("flutter.user_profile_name_$uid", null)?.trim()
                val userName = rawName?.takeIf { it.isNotEmpty() }

                val posted = showNotification(context, totalIncome, totalExpense, userName)
                if (posted) {
                    prefs.edit().putString(PREF_LAST_POSTED_DATE, todayPrefix).apply()
                }
            } catch (e: Exception) {
                Log.e(TAG, "Error generating daily summary notification", e)
            }
        }

        private fun showNotification(
            context: Context,
            totalIncome: Double,
            totalExpense: Double,
            userName: String?
        ): Boolean {
            val notificationManager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return false

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                !notificationManager.areNotificationsEnabled()
            ) {
                Log.d(TAG, "OS notifications disabled for Finzo; skipping daily summary.")
                return false
            }

            // Create notification channel if Android O+
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "Daily Summary",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Channel for daily income and expense summaries"
                }
                notificationManager.createNotificationChannel(channel)
            }

            val formatter = DecimalFormat("#,##0.##")
            val formattedIncome = formatter.format(totalIncome)
            val formattedExpense = formatter.format(totalExpense)

            var title = if (userName != null) "Hi $userName, Daily Summary" else "Daily Summary"
            val body: String

            if (totalIncome > 0 && totalExpense > 0) {
                body = "Today's Total: Income ₹$formattedIncome • Expense ₹$formattedExpense"
            } else if (totalExpense > 0) {
                body = "Today's Total Expense: ₹$formattedExpense"
            } else if (totalIncome > 0) {
                body = "Today's Total Income: ₹$formattedIncome"
            } else {
                title = if (userName != null) {
                    "Hi $userName, did you spend anything today?"
                } else {
                    "Did you spend anything today?"
                }
                body = "No transactions recorded today. Tap to add your expenses!"
            }

            // Tap to open app
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }

            val contentPendingIntent = PendingIntent.getActivity(
                context,
                NOTIFICATION_ID,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val builder = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(R.mipmap.launcher_icon)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(contentPendingIntent)

            notificationManager.notify(NOTIFICATION_ID, builder.build())
            Log.d(TAG, "Native daily summary notification posted successfully: $title - $body")
            return true
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        Log.d(TAG, "DailySummaryReceiver received action: $action")

        val isTrigger = action == ACTION_TRIGGER_SUMMARY
        // If triggered by AlarmManager at 9:30 PM, calculate fresh totals and post notification
        if (isTrigger) {
            triggerDailySummaryNotification(context)
        }

        // Always keep tomorrow's alarm and watchdog armed (handles trigger, boot, time/timezone changes)
        scheduleNextAlarm(context, isFromTrigger = isTrigger)
    }
}
