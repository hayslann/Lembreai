package app.lembreai.lembreai

import android.app.*
import android.content.*
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.util.Log
import java.time.*
import org.json.JSONException
import org.json.JSONObject

class DailyReceiver : BroadcastReceiver() {
    companion object {
        private const val FIRE = "app.lembreai.DAILY"
        private const val TAG = "LembreAIDaily"
        private fun prefs(c: Context) = c.getSharedPreferences("daily_series", Context.MODE_PRIVATE)
        private fun pending(c: Context, id: Int, day: String = "") = PendingIntent.getBroadcast(c, id,
            Intent(c, DailyReceiver::class.java).setAction(FIRE).putExtra("id", id).putExtra("day", day),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        fun store(c: Context, id: Int, data: JSONObject) {
            schedule(c, id, data)
            prefs(c).edit().putString(id.toString(), data.toString()).apply()
        }
        fun cancel(c: Context, id: Int) {
            prefs(c).edit().remove(id.toString()).apply()
            c.getSystemService(AlarmManager::class.java).cancel(pending(c,id))
            c.getSystemService(NotificationManager::class.java).cancel(id * 3 + 2)
        }
        private fun schedule(c: Context, id: Int, data: JSONObject) {
            val now = ZonedDateTime.now()
            val first = LocalDate.parse(data.getString("first"))
            val until = LocalDate.parse(data.getString("until"))
            val time = LocalTime.of(data.getInt("hour"), data.getInt("minute"))
            var day = maxOf(first, now.toLocalDate())
            if (!day.atTime(time).atZone(now.zone).isAfter(now) || data.optString("last") == day.toString()) day = day.plusDays(1)
            if (day >= until) return
            val at = day.atTime(time).atZone(now.zone).toInstant().toEpochMilli()
            val alarm = c.getSystemService(AlarmManager::class.java)
            val intent = pending(c,id,day.toString())
            if (Build.VERSION.SDK_INT < 31 || alarm.canScheduleExactAlarms()) {
                try {
                    alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
                    return
                } catch (e: SecurityException) {
                    if (Build.VERSION.SDK_INT < 31) throw e
                    // A permissão pode mudar entre a consulta e a chamada ao Android.
                }
            }
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val records = prefs(context)
        if (intent.action != FIRE) {
            var recoveriesSkipped = 0
            for ((key, value) in records.all) {
                val id = key.toIntOrNull()
                if (id == null || id < 0 || value !is String) {
                    recoveriesSkipped++
                    continue
                }
                try {
                    schedule(context, id, JSONObject(value))
                } catch (_: JSONException) {
                    recoveriesSkipped++
                } catch (_: DateTimeException) {
                    recoveriesSkipped++
                } catch (_: SecurityException) {
                    recoveriesSkipped++
                } catch (_: IllegalArgumentException) {
                    recoveriesSkipped++
                }
            }
            // Não registrar o texto, identificadores ou os horários dos lembretes.
            if (recoveriesSkipped > 0) Log.w(TAG, "Lembretes não reagendados: $recoveriesSkipped")
            return
        }
        val id = intent.getIntExtra("id",-1)
        val data = JSONObject(records.getString(id.toString(), null) ?: return)
        val today = LocalDate.now().toString()
        if (today == intent.getStringExtra("day") && today < data.getString("until") && today != data.optString("last")) {
            data.put("last",today)
            records.edit().putString(id.toString(),data.toString()).apply()
            val manager = context.getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel("lembreai_alarmes","LembreAI — alarmes na tela",NotificationManager.IMPORTANCE_HIGH)
            channel.enableVibration(true)
            channel.setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM), AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build())
            manager.createNotificationChannel(channel)
            val nid = id * 3 + 2
            val open = PendingIntent.getActivity(context,nid,Intent(context,ReminderEntryActivity::class.java)
                .setAction("SELECT_NOTIFICATION").putExtra("payload","lembreai_alarm").putExtra("notificationId",nid),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            manager.notify(nid, Notification.Builder(context,channel.id).setSmallIcon(R.drawable.ic_stat_reminder)
                .setContentTitle(data.getString("title")).setContentText("Chegou o horário do seu lembrete diário.")
                .setCategory(Notification.CATEGORY_ALARM).setVisibility(Notification.VISIBILITY_PRIVATE)
                .setContentIntent(open).setFullScreenIntent(open,true).build())
            PopupReceiver.show(context, nid, data.getString("title"))
        }
        schedule(context,id,data)
    }
}
