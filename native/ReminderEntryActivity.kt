package app.lembreai.lembreai

import android.app.Activity
import android.app.AlertDialog
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Intent
import android.os.Bundle

// The notification plugin delivers its full-screen intent to the launcher.
class ReminderEntryActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.action != "SELECT_NOTIFICATION" ||
            intent.getStringExtra("payload") != "lembreai_alarm") {
            startActivity(Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP
            })
            finish()
            return
        }

        val id = intent.getIntExtra("notificationId", -1)
        val manager = getSystemService(NotificationManager::class.java)
        val notification = manager.activeNotifications.firstOrNull { it.id == id }?.notification
        setShowWhenLocked(true)
        setTurnScreenOn(true)
        val locked = getSystemService(KeyguardManager::class.java).isKeyguardLocked
        val message = if (locked) "Você tem um lembrete agora." else
            notification?.extras?.getCharSequence(android.app.Notification.EXTRA_TITLE)
                ?: "Você tem um lembrete agora."
        AlertDialog.Builder(this)
            .setTitle("Alerta do LembreAI")
            .setMessage(message)
            .setPositiveButton("Entendi") { _, _ -> manager.cancel(id) }
            .setOnDismissListener { finish() }
            .show()
    }
}
