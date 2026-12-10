package app.lembreai.lembreai

import android.app.Activity
import android.app.AlertDialog
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.WindowManager
import java.lang.ref.WeakReference

class PopupReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id",-1)
        if (id >= 0) show(context, id, intent.getStringExtra("title") ?: "Seu lembrete")
    }

    companion object {
        var foreground = WeakReference<Activity>(null)
        private var active: AlertDialog? = null
        fun show(context: Context, id: Int, title: String) {
            val notifications = context.getSystemService(NotificationManager::class.java)
            if (!notifications.areNotificationsEnabled() ||
                !context.getSystemService(PowerManager::class.java).isInteractive ||
                context.getSystemService(KeyguardManager::class.java).isKeyguardLocked) return
            val activity = foreground.get()?.takeUnless { it.isFinishing || it.isDestroyed }
            if (activity == null && !Settings.canDrawOverlays(context)) return
            active?.dismiss()
            val theme = ContextThemeWrapper(activity ?: context.applicationContext, android.R.style.Theme_Material_Light_Dialog_Alert)
            val dialog = AlertDialog.Builder(theme)
                .setTitle("LembreAI")
                .setMessage(title)
                .setPositiveButton("Entendi") { _, _ -> notifications.cancel(id) }.create()
            val window = dialog.window ?: return
            if (activity == null) window.setType(WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY)
            window.setGravity(Gravity.CENTER)
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            val handler = Handler(Looper.getMainLooper())
            val close = Runnable { if (dialog.isShowing) dialog.dismiss() }
            dialog.setOnDismissListener {
                handler.removeCallbacks(close)
                if (active === dialog) active = null
            }
            try {
                dialog.show()
                active = dialog
                handler.postDelayed(close, 60000L)
            } catch (_: WindowManager.BadTokenException) {
                // The notification stays available if Android refuses this window.
            } catch (_: SecurityException) {
                // Permission may have changed since the check.
            }
        }
    }
}
