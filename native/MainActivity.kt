package app.lembreai.lembreai

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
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
