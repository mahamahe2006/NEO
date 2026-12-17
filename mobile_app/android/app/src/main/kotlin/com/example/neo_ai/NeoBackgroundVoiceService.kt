package com.example.neo_ai

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.ContactsContract
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Foreground microphone service + optional floating overlay pill that keeps NEO AI
 * actively listening, responding, and automating across any phone app or browser tab.
 */
class NeoBackgroundVoiceService : Service(), TextToSpeech.OnInitListener {

    companion object {
        const val ACTION_START = "com.example.neo_ai.action.START_BG_VOICE"
        const val ACTION_STOP = "com.example.neo_ai.action.STOP_BG_VOICE"
        const val ACTION_TOGGLE_PAUSE = "com.example.neo_ai.action.TOGGLE_PAUSE_BG_VOICE"

        const val EXTRA_BASE_URL = "base_url"
        const val EXTRA_AUTH_TOKEN = "auth_token"
        const val EXTRA_LANGUAGE = "language"

        private const val TAG = "NeoBgVoice"
        private const val CHANNEL_ID = "neo_bg_voice_channel"
        private const val NOTIFICATION_ID = 4102

        @Volatile
        var isRunning: Boolean = false
            private set

        @Volatile
        var isPaused: Boolean = false
            private set
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val networkExecutor = Executors.newSingleThreadExecutor()

    private var baseUrl: String = "http://127.0.0.1:5000"
    private var authToken: String = ""
    private var activeLanguage: String = "en-IN"

    private var speechRecognizer: SpeechRecognizer? = null
    private var tts: TextToSpeech? = null
    private var ttsReady: Boolean = false
    private var isSpeaking: Boolean = false
    private var isListening: Boolean = false
    private var turnInFlight: Boolean = false

    private val history = ArrayList<Pair<String, String>>()
    private var pendingAction: JSONObject? = null

    private var windowManager: WindowManager? = null
    private var overlayView: LinearLayout? = null
    private var overlayStatusText: TextView? = null
    private var overlayDotView: View? = null
    private var wakeLock: PowerManager.WakeLock? = null

    private val listenWatchdogRunnable = Runnable {
        if (isRunning && !isPaused && !isSpeaking && !turnInFlight && isListening) {
            Log.w(TAG, "Listening watchdog reset — restarting recognizer")
            stopListeningInternal()
            scheduleListen(350L)
        }
    }

    private val ttsWatchdogRunnable = Runnable {
        if (isSpeaking) {
            Log.w(TAG, "TTS watchdog cleared stuck speaking state")
            isSpeaking = false
            if (isRunning && !isPaused && !turnInFlight) {
                scheduleListen(350L)
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        tts = TextToSpeech(this, this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSelfCleanly()
                return START_NOT_STICKY
            }
            ACTION_TOGGLE_PAUSE -> {
                isPaused = !isPaused
                if (isPaused) {
                    stopListeningInternal()
                    updateUiState("Paused", Color.parseColor("#9E9E9E"))
                } else {
                    updateUiState("Listening...", Color.parseColor("#E3A84B"))
                    scheduleListen(250L)
                }
                return START_STICKY
            }
        }

        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            Log.e(TAG, "RECORD_AUDIO not granted; stopping background service")
            stopSelf()
            return START_NOT_STICKY
        }

        val incomingUrl = intent?.getStringExtra(EXTRA_BASE_URL)?.trim().orEmpty()
        if (incomingUrl.isNotEmpty() && !incomingUrl.contains("10.0.2.2")) {
            baseUrl = incomingUrl.trimEnd('/')
        } else if (baseUrl.contains("10.0.2.2")) {
            baseUrl = "http://127.0.0.1:5000"
        }
        val incomingToken = intent?.getStringExtra(EXTRA_AUTH_TOKEN)?.trim().orEmpty()
        if (incomingToken.isNotEmpty()) {
            authToken = incomingToken
        }
        val incomingLang = intent?.getStringExtra(EXTRA_LANGUAGE)?.trim().orEmpty()
        if (incomingLang.isNotEmpty()) {
            activeLanguage = incomingLang
        }

        Log.i(TAG, "onStartCommand baseUrl=$baseUrl lang=$activeLanguage canDrawOverlays=${Settings.canDrawOverlays(this)}")
        acquireWakeLockIfNeeded()
        isRunning = true
        isPaused = false
        startForegroundCompat("Listening across apps...")
        ensureOverlayBubble()
        scheduleListen(450L)
        return START_STICKY
    }

    override fun onInit(status: Int) {
        ttsReady = status == TextToSpeech.SUCCESS
        if (ttsReady) {
            tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                override fun onStart(utteranceId: String?) {
                    isSpeaking = true
                }

                override fun onDone(utteranceId: String?) {
                    mainHandler.post {
                        mainHandler.removeCallbacks(ttsWatchdogRunnable)
                        isSpeaking = false
                        if (isRunning && !isPaused && !turnInFlight) {
                            val label = if (pendingAction != null) "Say Approve or Cancel" else "Listening..."
                            updateUiState(label, Color.parseColor("#E3A84B"))
                            scheduleListen(350L)
                        }
                    }
                }

                @Deprecated("Deprecated in Java")
                override fun onError(utteranceId: String?) {
                    onDone(utteranceId)
                }
            })
        }
    }

    private fun startForegroundCompat(statusText: String) {
        val notification = buildNotification(statusText)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "NEO AI Always-On Voice",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Keeps NEO AI listening and automating while using other apps."
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(statusText: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, NeoBackgroundVoiceService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val pauseIntent = Intent(this, NeoBackgroundVoiceService::class.java).apply {
            action = ACTION_TOGGLE_PAUSE
        }
        val pausePending = PendingIntent.getService(
            this,
            2,
            pauseIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("NEO AI Always-On")
            .setContentText(statusText)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setOngoing(true)
            .setContentIntent(openPending)
            .addAction(
                android.R.drawable.ic_media_pause,
                if (isPaused) "Resume" else "Pause",
                pausePending
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Stop",
                stopPending
            )
            .build()
    }

    private fun updateUiState(statusText: String, dotColor: Int) {
        if (overlayView == null && isRunning && Settings.canDrawOverlays(this)) {
            ensureOverlayBubble()
        }
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (isRunning) {
            nm.notify(NOTIFICATION_ID, buildNotification(statusText))
        }
        overlayStatusText?.text = "NEO • $statusText"
        val bg = overlayDotView?.background
        if (bg is GradientDrawable) {
            bg.setColor(dotColor)
        }
    }

    private fun acquireWakeLockIfNeeded() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:NeoBgVoice").apply {
                setReferenceCounted(false)
                acquire(10 * 60 * 1000L)
            }
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun ensureOverlayBubble() {
        if (overlayView != null || !Settings.canDrawOverlays(this)) {
            return
        }
        try {
            val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
            windowManager = wm

            val container = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                val padH = dp(12)
                val padV = dp(8)
                setPadding(padH, padV, padH, padV)
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#EE161412"))
                    setStroke(dp(1), Color.parseColor("#E3A84B"))
                    cornerRadius = dp(999).toFloat()
                }
            }

            val dot = View(this).apply {
                layoutParams = LinearLayout.LayoutParams(dp(9), dp(9)).apply {
                    marginEnd = dp(8)
                }
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(Color.parseColor("#E3A84B"))
                }
            }

            val label = TextView(this).apply {
                text = "NEO • Listening..."
                setTextColor(Color.parseColor("#FFF4E6"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
                maxLines = 1
            }

            container.addView(dot)
            container.addView(label)

            val layoutType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            }

            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.WRAP_CONTENT,
                layoutType,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
                PixelFormat.TRANSLUCENT
            ).apply {
                gravity = Gravity.TOP or Gravity.END
                x = dp(14)
                y = dp(120)
            }

            var initialX = 0
            var initialY = 0
            var downRawX = 0f
            var downRawY = 0f
            var moved = false
            var longPressed = false
            val longPressRunnable = Runnable {
                if (!moved) {
                    longPressed = true
                    val openApp = Intent(this, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }
                    startActivity(openApp)
                }
            }

            container.setOnTouchListener { _, event ->
                when (event.action) {
                    MotionEvent.ACTION_DOWN -> {
                        initialX = params.x
                        initialY = params.y
                        downRawX = event.rawX
                        downRawY = event.rawY
                        moved = false
                        longPressed = false
                        mainHandler.removeCallbacks(longPressRunnable)
                        mainHandler.postDelayed(longPressRunnable, 550L)
                        true
                    }
                    MotionEvent.ACTION_MOVE -> {
                        val dx = (downRawX - event.rawX).toInt()
                        val dy = (event.rawY - downRawY).toInt()
                        if (abs(dx) > dp(4) || abs(dy) > dp(4)) {
                            moved = true
                            mainHandler.removeCallbacks(longPressRunnable)
                            params.x = initialX + dx
                            params.y = initialY + dy
                            wm.updateViewLayout(container, params)
                        }
                        true
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        mainHandler.removeCallbacks(longPressRunnable)
                        if (event.action == MotionEvent.ACTION_UP && !moved && !longPressed) {
                            val toggle = Intent(this, NeoBackgroundVoiceService::class.java).apply {
                                action = ACTION_TOGGLE_PAUSE
                            }
                            startService(toggle)
                        }
                        true
                    }
                    else -> false
                }
            }

            wm.addView(container, params)
            overlayView = container
            overlayStatusText = label
            overlayDotView = dot
        } catch (_: Exception) {
            overlayView = null
        }
    }

    private fun dp(value: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()
    }

    private fun scheduleListen(delayMs: Long) {
        mainHandler.removeCallbacks(listenRunnable)
        if (!isRunning || isPaused || isSpeaking || turnInFlight) {
            return
        }
        mainHandler.postDelayed(listenRunnable, delayMs)
    }

    private val listenRunnable = Runnable {
        startListeningInternal()
    }

    private fun startListeningInternal() {
        if (!isRunning || isPaused || isSpeaking || turnInFlight || isListening) {
            return
        }
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            updateUiState("Speech unavailable", Color.parseColor("#CF6679"))
            return
        }

        try {
            speechRecognizer?.destroy()
            val recognizer = SpeechRecognizer.createSpeechRecognizer(this)
            speechRecognizer = recognizer

            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    Log.i(TAG, "onReadyForSpeech")
                    isListening = true
                    mainHandler.removeCallbacks(listenWatchdogRunnable)
                    mainHandler.postDelayed(listenWatchdogRunnable, 15000L)
                    val label = if (pendingAction != null) "Say Approve or Cancel" else "Listening..."
                    updateUiState(label, Color.parseColor("#E3A84B"))
                }

                override fun onBeginningOfSpeech() {
                    Log.i(TAG, "onBeginningOfSpeech")
                }
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    Log.i(TAG, "onEndOfSpeech")
                    isListening = false
                }

                override fun onError(error: Int) {
                    Log.w(TAG, "onError code=$error")
                    mainHandler.removeCallbacks(listenWatchdogRunnable)
                    isListening = false
                    if (error == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS &&
                        checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED
                    ) {
                        isPaused = true
                        updateUiState("Mic permission needed", Color.parseColor("#CF6679"))
                        return
                    }
                    if (isRunning && !isPaused && !isSpeaking && !turnInFlight) {
                        val delayMs = when (error) {
                            SpeechRecognizer.ERROR_RECOGNIZER_BUSY,
                            SpeechRecognizer.ERROR_CLIENT,
                            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS,
                            SpeechRecognizer.ERROR_AUDIO -> {
                                stopListeningInternal()
                                1000L
                            }
                            SpeechRecognizer.ERROR_NO_MATCH,
                            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> 500L
                            else -> {
                                stopListeningInternal()
                                750L
                            }
                        }
                        scheduleListen(delayMs)
                    }
                }

                override fun onResults(results: Bundle?) {
                    mainHandler.removeCallbacks(listenWatchdogRunnable)
                    isListening = false
                    val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    val spoken = matches?.firstOrNull()?.trim().orEmpty()
                    Log.i(TAG, "onResults spoken='$spoken'")
                    if (spoken.isEmpty()) {
                        scheduleListen(500L)
                        return
                    }
                    handleSpokenInstruction(spoken)
                }

                override fun onPartialResults(partialResults: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, packageName)
                if (activeLanguage.isNotEmpty() && activeLanguage != "auto") {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, activeLanguage)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_PREFERENCE, activeLanguage)
                }
            }
            Log.i(TAG, "startListening called (lang=$activeLanguage)")
            isListening = true
            mainHandler.removeCallbacks(listenWatchdogRunnable)
            mainHandler.postDelayed(listenWatchdogRunnable, 15000L)
            recognizer.startListening(intent)
        } catch (e: Exception) {
            Log.e(TAG, "startListeningInternal failed: ${e.message}")
            mainHandler.removeCallbacks(listenWatchdogRunnable)
            isListening = false
            scheduleListen(900L)
        }
    }

    private fun stopListeningInternal() {
        mainHandler.removeCallbacks(listenRunnable)
        mainHandler.removeCallbacks(listenWatchdogRunnable)
        isListening = false
        try {
            speechRecognizer?.cancel()
            speechRecognizer?.destroy()
        } catch (_: Exception) {
        }
        speechRecognizer = null
    }

    private fun handleSpokenInstruction(spoken: String) {
        val lower = spoken.lowercase(Locale.ROOT).trim()

        if (lower == "stop neo" || lower == "pause neo" || lower == "stop listening") {
            isPaused = true
            updateUiState("Paused", Color.parseColor("#9E9E9E"))
            speakReply("Paused.", activeLanguage)
            return
        }

        val currentPending = pendingAction
        if (currentPending != null) {
            if (isApprovalPhrase(spoken)) {
                pendingAction = null
                updateUiState("Running action...", Color.parseColor("#6BD69B"))
                val outcome = executeBackgroundAction(currentPending)
                speakReply(outcome, activeLanguage)
                return
            }
            if (isRejectionPhrase(spoken)) {
                pendingAction = null
                updateUiState("Cancelled", Color.parseColor("#E3A84B"))
                speakReply("Cancelled. Action will not run.", activeLanguage)
                return
            }
        }

        turnInFlight = true
        stopListeningInternal()
        updateUiState("Thinking...", Color.parseColor("#64B5F6"))

        networkExecutor.execute {
            val responseJson = postAgentTurn(spoken)
            mainHandler.post {
                turnInFlight = false
                if (!isRunning) {
                    return@post
                }
                if (responseJson == null || !responseJson.optBoolean("success", false)) {
                    val errMsg = responseJson?.optString("error").orEmpty()
                        .ifEmpty { "Could not reach NEO backend." }
                    updateUiState("Retrying...", Color.parseColor("#CF6679"))
                    speakReply(errMsg, activeLanguage)
                    return@post
                }

                val reply = responseJson.optString("spoken_reply")
                    .ifEmpty { responseJson.optString("reply") }
                    .trim()
                val detectedLang = responseJson.optString("detected_lang").trim()
                if (detectedLang.isNotEmpty() && detectedLang != "auto") {
                    activeLanguage = detectedLang
                }

                synchronized(history) {
                    history.add("user" to spoken)
                    history.add("assistant" to reply)
                    while (history.size > 12) {
                        history.removeAt(0)
                    }
                }

                val actionObj = responseJson.optJSONObject("action")
                if (actionObj != null) {
                    val requiresApproval = responseJson.optBoolean(
                        "requires_approval",
                        actionObj.optBoolean("requires_approval", true)
                    )
                    if (requiresApproval) {
                        pendingAction = actionObj
                        updateUiState("Say Approve / Cancel", Color.parseColor("#E3A84B"))
                        speakReply("$reply Say Approve to run, or Cancel to stop.", activeLanguage)
                        return@post
                    } else {
                        val execMsg = executeBackgroundAction(actionObj)
                        val spokenOut = if (reply.isNotEmpty()) reply else execMsg
                        updateUiState("Done", Color.parseColor("#6BD69B"))
                        speakReply(spokenOut, activeLanguage)
                        return@post
                    }
                }

                updateUiState("Speaking...", Color.parseColor("#E3A84B"))
                speakReply(reply, activeLanguage)
            }
        }
    }

    private fun postAgentTurn(message: String): JSONObject? {
        val candidates = linkedSetOf(
            baseUrl,
            "http://127.0.0.1:5000",
            "http://10.143.160.219:5000",
        )
        val historyArr = JSONArray()
        synchronized(history) {
            for ((role, content) in history) {
                historyArr.put(JSONObject().apply {
                    put("role", role)
                    put("content", content)
                })
            }
        }
        val body = JSONObject().apply {
            put("message", message)
            put("language", activeLanguage)
            put("source", "voice_background")
            put("history", historyArr)
        }.toString()

        for (candidate in candidates) {
            val cleanBase = candidate.trim().trimEnd('/')
            if (cleanBase.isEmpty() || cleanBase.contains("10.0.2.2")) continue
            try {
                val endpoint = URL("$cleanBase/api/agent/turn")
                val conn = (endpoint.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 6000
                    readTimeout = 35000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("Accept", "application/json")
                    if (authToken.isNotEmpty()) {
                        setRequestProperty("Authorization", "Bearer $authToken")
                    }
                }
                OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                    writer.write(body)
                    writer.flush()
                }
                val stream = if (conn.responseCode in 200..299) conn.inputStream else conn.errorStream
                val text = BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { it.readText() }
                conn.disconnect()
                baseUrl = cleanBase
                Log.i(TAG, "postAgentTurn ok via $cleanBase")
                return JSONObject(text)
            } catch (e: Exception) {
                Log.w(TAG, "postAgentTurn failed via $cleanBase: ${e.message}")
            }
        }
        return null
    }

    private fun executeBackgroundAction(action: JSONObject): String {
        val name = action.optString("name").lowercase(Locale.ROOT)
        val payload = action.optJSONObject("payload") ?: JSONObject()

        return when (name) {
            "open_phone_app" -> {
                val pkg = payload.optString("package_name").trim()
                val target = payload.optString("target_app").ifEmpty { payload.optString("target") }.trim()
                val url = payload.optString("url").trim()
                val a11y = NeoAccessibilityService.instance
                if (a11y != null && a11y.openTargetApp(pkg.ifEmpty { target })) {
                    "Opened ${target.ifEmpty { pkg }}."
                } else if (launchAppByNameOrPkg(pkg, target)) {
                    "Opened ${target.ifEmpty { pkg }}."
                } else if (url.isNotEmpty() && launchUri(url)) {
                    "Opened ${target.ifEmpty { url }}."
                } else {
                    "Could not open ${target.ifEmpty { pkg }}."
                }
            }

            "set_alarm", "alarm" -> {
                val hour = payload.optInt("hour", -1)
                val minute = payload.optInt("minute", 0)
                val label = payload.optString("label", "NEO AI Alarm")
                if (hour in 0..23 && minute in 0..59) {
                    val intent = Intent(AlarmClock.ACTION_SET_ALARM).apply {
                        putExtra(AlarmClock.EXTRA_HOUR, hour)
                        putExtra(AlarmClock.EXTRA_MINUTES, minute)
                        putExtra(AlarmClock.EXTRA_MESSAGE, label)
                        putExtra(AlarmClock.EXTRA_SKIP_UI, true)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    try {
                        startActivity(intent)
                        "Alarm set for ${payload.optString("time", "$hour:$minute")}."
                    } catch (_: Exception) {
                        "Unable to open Clock alarm."
                    }
                } else {
                    "Invalid alarm time."
                }
            }

            "call", "call_phone" -> {
                val rawTarget = payload.optString("recipient").ifEmpty { payload.optString("target") }.trim()
                val number = resolvePhoneNumber(rawTarget)
                if (number != null) {
                    val callIntent = Intent(Intent.ACTION_CALL, Uri.parse("tel:$number")).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    val dialIntent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    try {
                        if (checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED) {
                            startActivity(callIntent)
                        } else {
                            startActivity(dialIntent)
                        }
                        "Calling $rawTarget."
                    } catch (_: Exception) {
                        "Unable to place call."
                    }
                } else {
                    "Contact $rawTarget not found."
                }
            }

            "send_sms" -> {
                val channel = payload.optString("channel").lowercase(Locale.ROOT)
                val recipient = payload.optString("recipient").trim()
                val msg = payload.optString("message").trim()
                if (channel == "whatsapp") {
                    executeWhatsAppFromBackground(recipient, msg)
                } else {
                    val number = resolvePhoneNumber(recipient) ?: recipient
                    val smsUri = Uri.parse("smsto:${Uri.encode(number)}")
                    val smsIntent = Intent(Intent.ACTION_SENDTO, smsUri).apply {
                        if (msg.isNotEmpty()) putExtra("sms_body", msg)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    try {
                        startActivity(smsIntent)
                        "Prepared SMS to $recipient."
                    } catch (_: Exception) {
                        "Unable to open SMS."
                    }
                }
            }

            "share_contact_number" -> {
                val sourceContact = payload.optString("source_contact").trim()
                val recipient = payload.optString("recipient").trim()
                val channel = payload.optString("channel", "whatsapp").lowercase(Locale.ROOT)
                val number = resolvePhoneNumber(sourceContact)
                if (number == null) {
                    "Contact $sourceContact not found."
                } else {
                    val shareText = "$sourceContact: $number"
                    try {
                        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                        cm?.setPrimaryClip(ClipData.newPlainText("Copied Contact", shareText))
                    } catch (_: Exception) {
                    }
                    if (channel == "sms") {
                        val recNum = resolvePhoneNumber(recipient) ?: recipient
                        val smsIntent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:${Uri.encode(recNum)}")).apply {
                            putExtra("sms_body", shareText)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        try {
                            startActivity(smsIntent)
                            "Copied $sourceContact number and prepared SMS to $recipient."
                        } catch (_: Exception) {
                            "Copied $sourceContact number, unable to open SMS."
                        }
                    } else {
                        executeWhatsAppFromBackground(recipient, shareText)
                    }
                }
            }

            "phone_app_automation", "gmeet_whatsapp_share", "screen_ui_action" -> {
                val a11y = NeoAccessibilityService.instance
                if (a11y == null) {
                    "Please enable NEO AI Accessibility Service in Settings to automate across apps."
                } else {
                    val stepsArr = payload.optJSONArray("steps")
                    val stepsList = mutableListOf<Map<String, Any?>>()
                    if (stepsArr != null) {
                        for (i in 0 until stepsArr.length()) {
                            val obj = stepsArr.optJSONObject(i) ?: continue
                            val m = mutableMapOf<String, Any?>()
                            val keys = obj.keys()
                            while (keys.hasNext()) {
                                val k = keys.next()
                                m[k] = obj.opt(k)
                            }
                            stepsList.add(m)
                        }
                    } else if (name == "gmeet_whatsapp_share") {
                        val recipient = payload.optString("recipient").trim()
                        stepsList.add(mapOf("action" to "OPEN_APP", "package_name" to "com.google.android.apps.tachyon"))
                        stepsList.add(mapOf("action" to "CLICK_TEXT", "target" to "New", "optional" to true))
                        stepsList.add(mapOf("action" to "CLICK_TEXT", "target" to "Create link"))
                        stepsList.add(mapOf("action" to "WAIT_MS", "ms" to 900))
                        stepsList.add(mapOf("action" to "CAPTURE_MEET_LINK"))
                        stepsList.add(mapOf("action" to "OPEN_APP", "package_name" to "com.whatsapp"))
                        if (recipient.isNotEmpty()) {
                            stepsList.add(mapOf("action" to "CLICK_TEXT", "target" to "Search"))
                            stepsList.add(mapOf("action" to "INPUT_TEXT", "label" to "Search", "value" to recipient))
                            stepsList.add(mapOf("action" to "WAIT_MS", "ms" to 900))
                            stepsList.add(mapOf("action" to "CLICK_TEXT", "target" to recipient))
                            stepsList.add(mapOf("action" to "WAIT_MS", "ms" to 600))
                            stepsList.add(mapOf("action" to "INPUT_TEXT", "label" to "Message", "value" to "Join my Google Meet: {captured}"))
                            stepsList.add(mapOf("action" to "CLICK_TEXT", "target" to "Send"))
                        }
                    }
                    if (stepsList.isNotEmpty()) {
                        a11y.executeSteps(stepsList) { _, _ -> }
                        "Automation started."
                    } else {
                        "No automation steps provided."
                    }
                }
            }

            "open_url", "open_maps", "open_youtube", "web_search", "gmeet", "google_meet" -> {
                val url = payload.optString("url").ifEmpty {
                    if (name.contains("meet")) "https://meet.google.com/new" else ""
                }
                if (url.isNotEmpty() && launchUri(url)) {
                    "Opened."
                } else {
                    "Unable to open link."
                }
            }

            "navigate_app" -> {
                val openIntent = Intent(this, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                }
                startActivity(openIntent)
                "Opening NEO AI."
            }

            else -> action.optString("title", "Done.")
        }
    }

    private fun executeWhatsAppFromBackground(recipient: String, msg: String): String {
        val number = resolvePhoneNumber(recipient)
        if (number != null) {
            var digits = number.replace(Regex("\\D"), "")
            if (digits.length == 10 && digits.first() in '6'..'9') {
                digits = "91$digits"
            }
            val url = "https://wa.me/$digits" + if (msg.isNotEmpty()) "?text=${Uri.encode(msg)}" else ""
            if (launchUri(url)) {
                val a11y = NeoAccessibilityService.instance
                if (a11y != null && msg.isNotEmpty()) {
                    a11y.executeSteps(
                        listOf(
                            mapOf("action" to "WAIT_MS", "ms" to 2200),
                            mapOf("action" to "CLICK_TEXT", "target" to "Send")
                        )
                    ) { _, _ -> }
                    return "Sent WhatsApp message to $recipient."
                }
                return "Opened WhatsApp chat with $recipient."
            }
        }

        val a11y = NeoAccessibilityService.instance
        if (a11y != null && recipient.isNotEmpty()) {
            val steps = mutableListOf<Map<String, Any?>>(
                mapOf("action" to "OPEN_APP", "package_name" to "com.whatsapp"),
                mapOf("action" to "WAIT_MS", "ms" to 500),
                mapOf("action" to "CLICK_TEXT", "target" to "Search"),
                mapOf("action" to "WAIT_MS", "ms" to 450),
                mapOf("action" to "INPUT_TEXT", "label" to "Search", "value" to recipient),
                mapOf("action" to "WAIT_MS", "ms" to 1100),
                mapOf("action" to "CLICK_TEXT", "target" to recipient)
            )
            if (msg.isNotEmpty()) {
                steps.add(mapOf("action" to "WAIT_MS", "ms" to 650))
                steps.add(mapOf("action" to "INPUT_TEXT", "label" to "Message", "value" to msg))
                steps.add(mapOf("action" to "WAIT_MS", "ms" to 450))
                steps.add(mapOf("action" to "CLICK_TEXT", "target" to "Send"))
            }
            a11y.executeSteps(steps) { _, _ -> }
            return if (msg.isNotEmpty()) "Sending WhatsApp message to $recipient." else "Opening WhatsApp chat with $recipient."
        }

        launchAppByNameOrPkg("com.whatsapp", "WhatsApp")
        return "Opened WhatsApp."
    }

    private fun resolvePhoneNumber(query: String): String? {
        val clean = query.trim()
        if (clean.isEmpty()) return null
        val digitsOnly = clean.replace(Regex("[^0-9+]"), "")
        if (digitsOnly.length >= 7 && clean.none { it.isLetter() }) {
            return digitsOnly
        }
        if (checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
            return null
        }

        val needle = normalizeName(clean)
        val collapsedNeedle = collapseRepeats(needle)
        if (needle.isEmpty()) return null

        var fuzzyMatch: String? = null
        try {
            contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null,
                null,
                null
            )?.use { cursor ->
                val nameIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
                val numIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
                while (cursor.moveToNext()) {
                    val rawName = cursor.getString(nameIdx) ?: continue
                    val rawNum = cursor.getString(numIdx)?.trim() ?: continue
                    val norm = normalizeName(rawName)
                    if (norm == needle || norm.contains(needle)) {
                        return rawNum
                    }
                    if (fuzzyMatch == null && collapseRepeats(norm).contains(collapsedNeedle)) {
                        fuzzyMatch = rawNum
                    }
                }
            }
        } catch (_: Exception) {
        }
        return fuzzyMatch
    }

    private fun normalizeName(raw: String): String {
        val sb = StringBuilder()
        for (ch in raw.lowercase(Locale.ROOT)) {
            if (ch.isLetterOrDigit() || ch.isWhitespace()) {
                sb.append(ch)
            }
        }
        return sb.toString().replace(Regex("\\s+"), " ").trim()
    }

    private fun collapseRepeats(text: String): String {
        val sb = StringBuilder()
        var prev: Char? = null
        for (ch in text) {
            if (ch != prev) {
                sb.append(ch)
                prev = ch
            }
        }
        return sb.toString()
    }

    private fun launchAppByNameOrPkg(pkg: String, appName: String): Boolean {
        if (pkg.isNotEmpty()) {
            val intent = packageManager.getLaunchIntentForPackage(pkg)
            if (intent != null) {
                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                startActivity(intent)
                return true
            }
        }
        val query = appName.lowercase(Locale.ROOT)
        if (query.isEmpty()) return false
        val mainIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        for (info in packageManager.queryIntentActivities(mainIntent, 0)) {
            val p = info.activityInfo?.packageName ?: continue
            val label = info.loadLabel(packageManager)?.toString()?.trim()?.lowercase(Locale.ROOT).orEmpty()
            if (label == query || label.contains(query) || p.lowercase(Locale.ROOT).contains(query)) {
                val launch = packageManager.getLaunchIntentForPackage(p) ?: continue
                launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                startActivity(launch)
                return true
            }
        }
        return false
    }

    private fun launchUri(rawUrl: String): Boolean {
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(rawUrl)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun speakReply(text: String, langTag: String) {
        val clean = text.trim()
        if (clean.isEmpty() || !ttsReady) {
            isSpeaking = false
            scheduleListen(450L)
            return
        }
        stopListeningInternal()
        isSpeaking = true
        mainHandler.removeCallbacks(ttsWatchdogRunnable)
        mainHandler.postDelayed(ttsWatchdogRunnable, 12000L)
        val locale = Locale.forLanguageTag(langTag.ifEmpty { "en-IN" })
        tts?.language = locale
        val params = Bundle().apply {
            putString(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, "neo_bg_tts")
        }
        val res = tts?.speak(clean, TextToSpeech.QUEUE_FLUSH, params, "neo_bg_tts")
        if (res != TextToSpeech.SUCCESS) {
            mainHandler.removeCallbacks(ttsWatchdogRunnable)
            isSpeaking = false
            scheduleListen(450L)
        }
    }

    private fun isApprovalPhrase(text: String): Boolean {
        val clean = normalizeName(text)
        return Regex("(?:^|\\s)(approve|approved|confirm|proceed|yes|ok|okay|pannu|pogu|seri|sari|aama|haan|han|avunu|athe|run|do it|send|go)(?=\\s|$)").containsMatchIn(clean) ||
            text.contains("ஆம்") || text.contains("சரி") || text.contains("பண்ணு") ||
            text.contains("हाँ") || text.contains("हां") || text.contains("అవును") || text.contains("അതെ")
    }

    private fun isRejectionPhrase(text: String): Boolean {
        val clean = normalizeName(text)
        return Regex("(?:^|\\s)(cancel|reject|abort|no|nope|stop|venda|vendam|venam|illa|niruthu|nahi|nahin|vaddu)(?=\\s|$)").containsMatchIn(clean) ||
            text.contains("வேண்டாம்") || text.contains("இல்லை") || text.contains("नहीं") ||
            text.contains("వద్దు") || text.contains("വേണ്ട")
    }

    private fun stopSelfCleanly() {
        Log.i(TAG, "stopSelfCleanly")
        isRunning = false
        isPaused = false
        isSpeaking = false
        turnInFlight = false
        pendingAction = null
        mainHandler.removeCallbacks(ttsWatchdogRunnable)
        stopListeningInternal()
        releaseWakeLock()
        try {
            tts?.stop()
        } catch (_: Exception) {
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        isRunning = false
        mainHandler.removeCallbacks(ttsWatchdogRunnable)
        stopListeningInternal()
        releaseWakeLock()
        try {
            tts?.stop()
            tts?.shutdown()
        } catch (_: Exception) {
        }
        overlayView?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {
            }
        }
        overlayView = null
        networkExecutor.shutdownNow()
        super.onDestroy()
    }
}
