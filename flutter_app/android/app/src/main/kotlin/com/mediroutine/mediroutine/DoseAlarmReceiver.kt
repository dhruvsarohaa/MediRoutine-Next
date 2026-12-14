package com.mediroutine.mediroutine

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import java.util.UUID

/** Keeps one pending wall-clock alarm per saved dose, even when Flutter is closed. */
class DoseAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val now = ZonedDateTime.now()
        val reminders = load(context)
        if (intent.action != fireAction) {
            for (reminder in reminders) schedule(context, reminder, now)
            return
        }

        val reminder = reminders.find { it.id == intent.getIntExtra(alarmId, -1) } ?: return
        val date = now.toLocalDate()
        try {
            if (intent.getStringExtra(alarmDate) == date.toString() && reminder.includes(date)) {
                show(context, reminder, date)
            }
        } finally {
            schedule(context, reminder, now)
        }
    }

    companion object {
        private const val preferences = "mediroutine_dose_alarms"
        private const val schedulesKey = "schedules"
        private const val fireAction = "mediroutine.FIRE_DOSE_ALARM"
        private const val alarmId = "alarm_id"
        private const val alarmDate = "alarm_date"
        private const val channelId = "medicine_reminders_v2"
        private const val responsePayload = "mediroutine.dose_alarm_payload"
        private const val responseAction = "mediroutine.dose_alarm_action"
        private const val responseToken = "mediroutine.dose_alarm_token"

        fun replace(context: Context, schedules: String) {
            val newReminders = decode(schedules)
            val oldReminders = load(context)
            val keepIds = newReminders.map { it.id }.toSet()
            for (reminder in oldReminders.filterNot { it.id in keepIds }) {
                cancel(context, reminder.id)
                store(context).edit().remove(tokenKey(reminder.id)).apply()
                context.getSystemService(NotificationManager::class.java).cancel(reminder.id)
            }
            store(context).edit().putString(schedulesKey, schedules).apply()
            val now = ZonedDateTime.now()
            for (reminder in newReminders) schedule(context, reminder, now)
        }

        fun takeResponse(context: Context, intent: Intent): Map<String, String?>? {
            val payload = intent.getStringExtra(responsePayload) ?: return null
            val action = intent.getStringExtra(responseAction)
            val token = intent.getStringExtra(responseToken)
            val id = intent.getIntExtra(alarmId, -1)
            intent.removeExtra(responsePayload)
            intent.removeExtra(responseAction)
            intent.removeExtra(responseToken)
            // MainActivity is exported for the launcher. Only this receiver can issue a token.
            val prefs = store(context)
            if (token == null || token != prefs.getString(tokenKey(id), null)) return null
            prefs.edit().remove(tokenKey(id)).apply()
            if (action == "TAKEN_ACTION" || action == "SKIP_ACTION") {
                context.getSystemService(NotificationManager::class.java).cancel(id)
            }
            return mapOf("payload" to payload, "action" to action)
        }

        private fun store(context: Context) =
            context.getSharedPreferences(preferences, Context.MODE_PRIVATE)

        private fun tokenKey(id: Int) = "response_token_$id"

        private fun load(context: Context): List<DoseAlarm> {
            val json = store(context).getString(schedulesKey, "[]") ?: "[]"
            return decode(json)
        }

        private fun decode(json: String): List<DoseAlarm> {
            val entries = JSONArray(json)
            return List(entries.length()) { DoseAlarm(entries.getJSONObject(it)) }
        }

        private fun alarmIntent(context: Context, id: Int) =
            Intent(context, DoseAlarmReceiver::class.java)
                .setAction(fireAction)
                .putExtra(alarmId, id)

        private fun cancel(context: Context, id: Int) {
            val pending = PendingIntent.getBroadcast(
                context, id, alarmIntent(context, id),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
            ) ?: return
            context.getSystemService(AlarmManager::class.java).cancel(pending)
            pending.cancel()
        }

        private fun schedule(context: Context, reminder: DoseAlarm, now: ZonedDateTime) {
            val next = reminder.nextAfter(now)
            if (next == null || !context.getSystemService(NotificationManager::class.java)
                    .areNotificationsEnabled()
            ) {
                cancel(context, reminder.id)
                return
            }
            val pending = PendingIntent.getBroadcast(
                context,
                reminder.id,
                alarmIntent(context, reminder.id).putExtra(alarmDate, next.toLocalDate().toString()),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val manager = context.getSystemService(AlarmManager::class.java)
            val millis = next.toInstant().toEpochMilli()
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || manager.canScheduleExactAlarms()) {
                try {
                    manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, pending)
                    return
                } catch (_: SecurityException) {
                    // Exact alarm access may have changed after the check.
                }
            }
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, pending)
        }

        @Suppress("DEPRECATION")
        private fun show(context: Context, reminder: DoseAlarm, date: LocalDate) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (!manager.areNotificationsEnabled()) return
            val notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, channelId)
            } else {
                Notification.Builder(context).setDefaults(Notification.DEFAULT_SOUND)
                    .setPriority(Notification.PRIORITY_HIGH)
            }
            val info = reminder.data
            val token = UUID.randomUUID().toString()
            store(context).edit().putString(tokenKey(reminder.id), token).apply()
            val payload = JSONObject()
                .put("doseId", info.getString("doseId"))
                .put("medicineName", info.getString("medicineName"))
                .put("date", date.toString())
                .toString()
            fun response(action: String): PendingIntent {
                val intent = Intent(context, MainActivity::class.java)
                    .setAction("mediroutine.DOSE_RESPONSE.$action")
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra(responsePayload, payload)
                    .putExtra(responseAction, action)
                    .putExtra(responseToken, token)
                    .putExtra(alarmId, reminder.id)
                return PendingIntent.getActivity(
                    context, reminder.id, intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }
            manager.notify(
                reminder.id,
                notification
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setContentTitle(info.getString("title"))
                    .setContentText(info.getString("body"))
                    .setCategory(Notification.CATEGORY_REMINDER)
                    .setAutoCancel(true)
                    .setContentIntent(response("OPEN"))
                    .addAction(Notification.Action.Builder(
                        null, "✓ ${info.getString("takenLabel")}", response("TAKEN_ACTION"),
                    ).build())
                    .addAction(Notification.Action.Builder(
                        null, "✕ ${info.getString("skipLabel")}", response("SKIP_ACTION"),
                    ).build())
                    .build(),
            )
        }
    }
}

/** Finds the next occurrence by local date, so DST never shifts the requested hour. */
internal class DoseAlarm(val data: JSONObject) {
    val id = data.getInt("id")
    private val repeat = data.getString("repeat")
    private val startsOn = date("startDate")
    private val suppressedDate = date("suppressedDate")
    private val time = LocalTime.of(data.getInt("hour"), data.getInt("minute"))
    private val weekdays = data.optJSONArray("weekdays")?.let { array ->
        (0 until array.length()).map(array::getInt).toSet()
    } ?: emptySet()

    private fun date(key: String): LocalDate? =
        data.optString(key).takeIf { it.isNotEmpty() }?.let {
            LocalDate.parse(it.substringBefore('T'))
        }

    fun includes(day: LocalDate): Boolean {
        if (day == suppressedDate || (startsOn != null && day.isBefore(startsOn))) return false
        return when (repeat) {
            "daily" -> true
            "alternateDays" -> startsOn != null && ChronoUnit.DAYS.between(startsOn, day) % 2 == 0L
            "weekly", "specificDays" -> day.dayOfWeek.value in weekdays
            else -> false
        }
    }

    fun nextAfter(now: ZonedDateTime): ZonedDateTime? {
        val today = now.toLocalDate()
        val first = if (startsOn != null && startsOn.isAfter(today)) startsOn else today
        for (offset in 0L..7L) {
            val day = first.plusDays(offset)
            val candidate = day.atTime(time).atZone(now.zone)
            if (includes(day) && candidate.isAfter(now)) return candidate
        }
        return null
    }
}
