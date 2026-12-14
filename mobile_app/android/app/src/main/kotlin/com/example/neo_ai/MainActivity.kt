package com.example.neo_ai

import android.content.Intent
import android.media.MediaPlayer
import android.provider.Settings
import android.text.TextUtils
import android.util.Base64
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "neo.ai/phone_automation"
    }

    private var activePlayer: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAccessibilityEnabled" -> {
                        result.success(isNeoAccessibilityEnabled())
                    }

                    "openAccessibilitySettings" -> {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    }

                    "runAutomation" -> {
                        val service = NeoAccessibilityService.instance
                        if (service == null) {
                            result.success(
                                mapOf(
                                    "success" to false,
                                    "needsAccessibility" to true,
                                    "message" to "NEO AI Accessibility Service is disabled. Enable it in Android Accessibility Settings."
                                )
                            )
                            return@setMethodCallHandler
                        }

                        val packageName = call.argument<String>("packageName")?.trim().orEmpty()
                        val rawSteps = call.argument<List<*>>("steps") ?: emptyList<Any?>()
                        val steps = mutableListOf<Map<String, Any?>>()

                        if (packageName.isNotEmpty()) {
                            val hasOpenStep = rawSteps.any { item ->
                                item is Map<*, *> &&
                                    (item["action"] ?: item["type"])?.toString()?.equals("OPEN_APP", ignoreCase = true) == true
                            }
                            if (!hasOpenStep) {
                                steps.add(
                                    mapOf(
                                        "action" to "OPEN_APP",
                                        "package_name" to packageName
                                    )
                                )
                            }
                        }

                        for (item in rawSteps) {
                            if (item is Map<*, *>) {
                                val normalized = mutableMapOf<String, Any?>()
                                item.forEach { (k, v) ->
                                    if (k != null) {
                                        normalized[k.toString()] = v
                                    }
                                }
                                steps.add(normalized)
                            }
                        }

                        service.executeSteps(steps) { success, message ->
                            result.success(
                                mapOf(
                                    "success" to success,
                                    "needsAccessibility" to false,
                                    "message" to message
                                )
                            )
                        }
                    }

                    "playAudioBase64" -> {
                        val base64Audio = call.argument<String>("audioBase64")?.trim().orEmpty()
                        if (base64Audio.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        result.success(playBase64Clip(base64Audio))
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun isNeoAccessibilityEnabled(): Boolean {
        if (NeoAccessibilityService.instance != null) {
            return true
        }
        val enabledServices = Settings.Secure.getString(
            contentResolver,
            Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false

        val expectedShort = "$packageName/.NeoAccessibilityService"
        val expectedFull = "$packageName/${NeoAccessibilityService::class.java.name}"
        val splitter = TextUtils.SimpleStringSplitter(':')
        splitter.setString(enabledServices)
        while (splitter.hasNext()) {
            val component = splitter.next()
            if (component.equals(expectedShort, ignoreCase = true) ||
                component.equals(expectedFull, ignoreCase = true)
            ) {
                return true
            }
        }
        return false
    }

    private fun playBase64Clip(base64Audio: String): Boolean {
        return try {
            val cleaned = base64Audio.substringAfter("base64,", base64Audio)
            val bytes = Base64.decode(cleaned, Base64.DEFAULT)
            val tempFile = File(cacheDir, "neo_reply_audio.mp3")
            tempFile.writeBytes(bytes)

            activePlayer?.release()
            activePlayer = MediaPlayer().apply {
                setDataSource(tempFile.absolutePath)
                setOnCompletionListener { mp ->
                    mp.release()
                    if (activePlayer === mp) {
                        activePlayer = null
                    }
                }
                prepare()
                start()
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        activePlayer?.release()
        activePlayer = null
        super.onDestroy()
    }
}
