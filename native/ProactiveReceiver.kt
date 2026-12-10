package app.lembreai.lembreai

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import java.security.SecureRandom
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZonedDateTime

/**
 * The optional check-in is intentionally independent of scheduled reminders,
 * uses no precise alarm permission and sends no network requests.
 */
internal data class ProactivePolicy(
    val mode: String,
    val start: Int,
    val end: Int,
    val interval: Int,
) {
    val enabled get() = mode != "off"
    private val cap get() = if (mode == "daily") 1 else 2
    private val spacing get() = if (mode == "custom") interval else 6

    private fun deliveredOn(date: LocalDate, now: ZonedDateTime, recent: List<Long>) =
        recent.count { it > 0 && Instant.ofEpochMilli(it).atZone(now.zone).toLocalDate() == date }

    fun next(now: ZonedDateTime, recent: List<Long>, pauseUntil: Long): ZonedDateTime? {
        if (!enabled) return null
        val minLead = now.plusSeconds(30L)
        val first = start + minOf(120, (end - start) / 3)
        val candidates = if (cap == 1) listOf(first) else {
            val startForTwo = minOf(first, maxOf(start, end - 30 - spacing * 60))
            listOf(startForTwo, startForTwo + spacing * 60)
        }
        for (offset in 0L..10L) {
            val date = now.toLocalDate().plusDays(offset)
            if (deliveredOn(date, now, recent) >= cap) continue
            for (minute in candidates) {
                if (minute >= end) continue
                val slot = date.atTime(minute / 60, minute % 60).atZone(now.zone)
                val slotAt = slot.toInstant().toEpochMilli()
                if (slot.isAfter(minLead) && slotAt >= pauseUntil &&
                    recent.none { it > 0L && slotAt - it < Duration.ofHours(spacing.toLong()).toMillis() }) {
                    return slot
                }
            }
        }
        return null
    }

    fun shouldPost(
        now: ZonedDateTime,
        slotAt: Long,
        lastUse: Long,
        recent: List<Long>,
        pauseUntil: Long,
    ): Boolean {
        if (!enabled || slotAt <= 0L) return false
        val nowAt = now.toInstant().toEpochMilli()
        val localMinute = now.hour * 60 + now.minute
        val scheduled = Instant.ofEpochMilli(slotAt).atZone(now.zone)
        if (localMinute !in start until end || scheduled.toLocalDate() != now.toLocalDate() ||
            nowAt < slotAt || nowAt - slotAt >= Duration.ofHours(1).toMillis() || nowAt < pauseUntil) return false
        if (lastUse > 0 && nowAt - lastUse < Duration.ofMinutes(90).toMillis()) return false
        if (deliveredOn(now.toLocalDate(), now, recent) >= cap) return false
        return recent.none { it > 0L && nowAt - it < Duration.ofHours(spacing.toLong()).toMillis() }
    }

    fun asMap(): Map<String, Any> = mapOf("mode" to mode, "start" to start, "end" to end, "interval" to interval)

    companion object {
        val off = ProactivePolicy("off", 9 * 60, 20 * 60, 6)
        fun parse(mode: String?, start: Int?, end: Int?, interval: Int?): ProactivePolicy? {
            if (mode !in setOf("off", "daily", "twice", "sixHours", "custom") ||
                start == null || end == null || interval == null ||
                start !in 9 * 60..19 * 60 || end !in 10 * 60..20 * 60 ||
                end - start < 60 || interval !in 6..12) return null
            return ProactivePolicy(mode!!, start, end, interval)
        }
    }
}

class ProactiveReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val p = preferences(context)
        when (intent.action) {
            FIRE -> {
                val slot = intent.getLongExtra(SLOT, 0L)
                if (slot <= 0L || slot != p.getLong(SLOT, 0L)) return
                p.edit().remove(SLOT).apply()
                val now = ZonedDateTime.now()
                val policy = read(p)
                val already = recent(p)
                if (policy.shouldPost(now, slot, p.getLong(LAST_USE, 0L), already, p.getLong(PAUSE, 0L))) {
                    post(context, p, now.toInstant().toEpochMilli(), already)
                }
                configureAlarm(context, p, policy, now)
            }
            DISMISS -> {
                val token = intent.getLongExtra(TOKEN, 0L)
                if (token <= 0L || token != p.getLong(TOKEN, 0L)) return
                val ignored = p.getInt("ignored", 0) + 1
                val now = ZonedDateTime.now()
                p.edit().remove(TOKEN)
                    .putInt("ignored", if (ignored >= 3) 0 else ignored)
                    .apply {
                        if (ignored >= 3) putLong(PAUSE, now.plusDays(3).toInstant().toEpochMilli())
                    }.apply()
                if (ignored >= 3) configureAlarm(context, p, read(p), now)
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED ->
                configureAlarm(context, p, read(p), ZonedDateTime.now())
        }
    }

    companion object {
        private const val CHANNEL_ID = "lembreai_sugestoes_opcionais"
        private const val FIRE = "app.lembreai.proactive.FIRE"
        private const val DISMISS = "app.lembreai.proactive.DISMISS"
        private const val OPEN = "app.lembreai.proactive.OPEN"
        private const val SLOT = "slot"
        private const val TOKEN = "token"
        private const val PAUSE = "pause"
        private const val LAST_USE = "lastUse"
        private const val INBOX = "openChat"
        // Negative IDs and dedicated intents are never shared with reminder slots.
        private const val NOTIFICATION_ID = -17230
        private const val ALARM_REQUEST = -17231
        private const val OPEN_REQUEST = -17232
        private const val DISMISS_REQUEST = -17233
        private val copy = listOf(
            "Tem alguma coisa que você não pode esquecer hoje?",
            "Algo novo na agenda? Posso te ajudar a lembrar.",
            "Quer organizar o resto do seu dia?",
            "Surgiu algum compromisso novo?",
            "Quer deixar algo programado para amanhã?",
            "O que precisamos lembrar hoje?",
            "Deixa comigo aquilo que você não quer esquecer.",
            "Alguma coisa ocupando espaço na cabeça? Transforme em lembrete.",
        )

        private fun preferences(c: Context) = c.getSharedPreferences("lembreai_proactive_v1", Context.MODE_PRIVATE)
        private fun read(p: SharedPreferences): ProactivePolicy = ProactivePolicy.parse(
            p.getString("mode", "off"), p.getInt("start", 540),
            p.getInt("end", 1200), p.getInt("interval", 6),
        ) ?: ProactivePolicy.off

        fun load(c: Context): Map<String, Any> = read(preferences(c)).asMap()

        fun configure(c: Context, arguments: Map<*, *>): Boolean {
            val policy = ProactivePolicy.parse(arguments["mode"] as? String, arguments["start"] as? Int,
                arguments["end"] as? Int, arguments["interval"] as? Int) ?: return false
            val p = preferences(c)
            if (policy.enabled && !c.getSystemService(NotificationManager::class.java).areNotificationsEnabled()) return false
            val old = read(p)
            val now = ZonedDateTime.now()
            // Enabling/checking settings is itself recent activity.
            if (policy.enabled && !configureAlarm(c, p, policy, now)) {
                configureAlarm(c, p, old, now)
                return false
            }
            p.edit().putString("mode", policy.mode).putInt("start", policy.start)
                .putInt("end", policy.end).putInt("interval", policy.interval)
                .putLong(LAST_USE, now.toInstant().toEpochMilli()).apply()
            if (!policy.enabled) {
                p.edit().remove(PAUSE).remove(TOKEN).remove(INBOX).remove("ignored").apply()
                configureAlarm(c, p, policy, now)
                runCatching { c.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_ID) }
            }
            return true
        }

        fun markActivity(c: Context) {
            val p = preferences(c)
            val policy = read(p)
            if (!policy.enabled) return
            val now = ZonedDateTime.now()
            val nowAt = now.toInstant().toEpochMilli()
            val last = p.getLong(LAST_USE, 0L)
            if (last > nowAt || nowAt - last >= Duration.ofMinutes(5).toMillis()) {
                p.edit().putLong(LAST_USE, nowAt).apply()
            }
            if (p.getLong(SLOT, 0L) <= nowAt) configureAlarm(c, p, policy, now)
        }

        fun onOpen(c: Context, intent: Intent?): Boolean {
            if (intent?.action != OPEN) return false
            val p = preferences(c)
            val token = intent.getLongExtra(TOKEN, 0L)
            if (!read(p).enabled || token <= 0 || token != p.getLong(TOKEN, 0L)) return false
            intent.removeExtra(TOKEN)
            p.edit().remove(TOKEN).remove("ignored").remove(PAUSE).putBoolean(INBOX, true).apply()
            return true
        }

        fun takeOpenRequest(c: Context): Boolean {
            val p = preferences(c)
            val open = p.getBoolean(INBOX, false)
            if (open) p.edit().remove(INBOX).apply()
            return open
        }

        private fun recent(p: SharedPreferences) = listOf(p.getLong("sent0", 0L), p.getLong("sent1", 0L))

        private fun alarmIntent(c: Context, slot: Long) = PendingIntent.getBroadcast(
            c, ALARM_REQUEST, Intent(c, ProactiveReceiver::class.java).setAction(FIRE).putExtra(SLOT, slot),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        // RTC (not RTC_WAKEUP) avoids waking the device for a suggestion.
        // The receiver rechecks the time before posting, even when Android defers delivery.
        private fun configureAlarm(c: Context, p: SharedPreferences, policy: ProactivePolicy,
                                   now: ZonedDateTime): Boolean = runCatching {
            val alarm = c.getSystemService(AlarmManager::class.java)
            val next = policy.next(now, recent(p), p.getLong(PAUSE, 0L))
            if (next == null) {
                val existing = alarmIntent(c, 0L)
                alarm.cancel(existing)
                existing.cancel()
                p.edit().remove(SLOT).apply()
            } else {
                val slotAt = next.toInstant().toEpochMilli()
                alarm.set(AlarmManager.RTC, slotAt, alarmIntent(c, slotAt))
                p.edit().putLong(SLOT, slotAt).apply()
            }
        }.isSuccess

        private fun post(c: Context, p: SharedPreferences, now: Long, recent: List<Long>) {
            runCatching {
                val manager = c.getSystemService(NotificationManager::class.java)
                if (!manager.areNotificationsEnabled() ||
                    manager.activeNotifications.any {
                        it.id != NOTIFICATION_ID &&
                            it.notification.category in setOf(Notification.CATEGORY_ALARM, Notification.CATEGORY_REMINDER)
                    }) return
                val channel = NotificationChannel(CHANNEL_ID, "LembreAI — sugestões opcionais", NotificationManager.IMPORTANCE_LOW)
                channel.description = "Convites silenciosos e opcionais para anotar algo"
                channel.setSound(null, null)
                channel.enableVibration(false)
                manager.createNotificationChannel(channel)
                if (manager.getNotificationChannel(CHANNEL_ID)?.importance == NotificationManager.IMPORTANCE_NONE) return
                val token = (SecureRandom().nextLong() and Long.MAX_VALUE).coerceAtLeast(1)
                val open = PendingIntent.getActivity(c, OPEN_REQUEST,
                    Intent(c, MainActivity::class.java).setAction(OPEN).putExtra(TOKEN, token).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                val dismissed = PendingIntent.getBroadcast(c, DISMISS_REQUEST,
                    Intent(c, ProactiveReceiver::class.java).setAction(DISMISS).putExtra(TOKEN, token),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                val index = Math.floorMod(p.getInt("copyIndex", 0), copy.size)
                manager.notify(NOTIFICATION_ID, Notification.Builder(c, CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_stat_reminder).setContentTitle("LembreAI")
                    .setContentText(copy[index]).setStyle(Notification.BigTextStyle().bigText(copy[index]))
                    .setVisibility(Notification.VISIBILITY_PRIVATE)
                    .setOnlyAlertOnce(true).setAutoCancel(true).setTimeoutAfter(Duration.ofHours(2).toMillis())
                    .setContentIntent(open).setDeleteIntent(dismissed)
                    .addAction(Notification.Action.Builder(null, "Criar lembrete", open).build()).build())
                p.edit().putLong("sent0", now).putLong("sent1", recent.first())
                    .putLong(TOKEN, token).putInt("copyIndex", (index + 1) % copy.size).apply()
            }
        }
    }
}
