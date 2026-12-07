package app.lembreai.lembreai

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private var proactiveChannel: MethodChannel? = null

    private fun acceptProactiveOpen(notificationIntent: Intent?) {
        runCatching {
            if (ProactiveReceiver.onOpen(this, notificationIntent)) {
                proactiveChannel?.invokeMethod("openChat", null)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptProactiveOpen(intent)
    }

    override fun onResume() {
        super.onResume()
        acceptProactiveOpen(intent)
        runCatching { ProactiveReceiver.markActivity(this) }
        PopupReceiver.foreground = java.lang.ref.WeakReference(this)
    }

    override fun onPause() {
        PopupReceiver.foreground.clear()
        super.onPause()
    }

    private var pendingVoice: MethodChannel.Result? = null
    private val voiceRequest = 7201

    @Deprecated("Activity result delivered by Android")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != voiceRequest) return
        val result = pendingVoice ?: return
        pendingVoice = null
        result.success(if (resultCode == Activity.RESULT_OK)
            data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull() else null)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        proactiveChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "lembreai/proactive").also { channel ->
            channel.setMethodCallHandler { call, result ->
                runCatching {
                    when (call.method) {
                        "load" -> result.success(ProactiveReceiver.load(this))
                        "configure" -> result.success(
                            (call.arguments as? Map<*, *>)?.let { ProactiveReceiver.configure(this, it) } ?: false,
                        )
                        "activity" -> { ProactiveReceiver.markActivity(this); result.success(null) }
                        "takeOpenRequest" -> result.success(ProactiveReceiver.takeOpenRequest(this))
                        else -> result.notImplemented()
                    }
                }.onFailure { result.error("proactive", "Não consegui configurar sugestões agora.", null) }
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "lembreai/popup").setMethodCallHandler { call, result ->
            when (call.method) {
                "allowed" -> result.success(android.provider.Settings.canDrawOverlays(this))
                "settings" -> try {
                    startActivity(Intent(android.provider.Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                        android.net.Uri.parse("package:" + packageName)))
                    result.success(null)
                } catch (e: ActivityNotFoundException) {
                    result.error("settings", "Abra Acesso especial > Exibir sobre outros apps nas configurações.", null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "lembreai/voice").setMethodCallHandler { call, result ->
            if (call.method != "listen") { result.notImplemented(); return@setMethodCallHandler }
            if (pendingVoice != null) { result.error("busy","Ditado em andamento",null); return@setMethodCallHandler }
            val listen = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "pt-BR")
                putExtra(RecognizerIntent.EXTRA_PROMPT, "Diga o seu lembrete")
            }
            pendingVoice = result
            try {
                startActivityForResult(listen, voiceRequest)
            } catch (e: ActivityNotFoundException) {
                pendingVoice = null
                result.error("unavailable", "Reconhecimento de voz indisponível neste aparelho.", null)
            } catch (e: SecurityException) {
                pendingVoice = null
                result.error("denied", "Confira a permissão de microfone do serviço de voz do Android.", null)
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "lembreai/daily").setMethodCallHandler { call, result ->
            try {
                val id = call.argument<Int>("id")!!
                when (call.method) {
                    "schedule" -> {
                        val data = JSONObject(call.arguments as Map<*, *>)
                        DailyReceiver.store(this, id, data)
                        result.success(null)
                    }
                    "cancel" -> { DailyReceiver.cancel(this, id); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("daily_alarm", e.localizedMessage, null) }
        }
    }
}
