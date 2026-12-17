package com.example.neo_ai

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Path
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

/**
 * Android AccessibilityService enabling NEO AI to launch external apps (Calendar,
 * Google Keep, etc.), locate buttons by text/description, and populate inputs
 * strictly when approved by the user.
 */
class NeoAccessibilityService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: NeoAccessibilityService? = null
            private set
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // Active window inspection happens on-demand during approved automation runs.
    }

    override fun onInterrupt() {
        // Nothing pending to cancel on interrupt.
    }

    override fun onUnbind(intent: Intent?): Boolean {
        if (instance === this) {
            instance = null
        }
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        if (instance === this) {
            instance = null
        }
        super.onDestroy()
    }

    fun openTargetApp(packageOrName: String): Boolean {
        val clean = packageOrName.trim()
        if (clean.isEmpty()) return false
        val resolvedPkg = resolveLaunchPackage(clean) ?: return false
        return try {
            val launchIntent = packageManager.getLaunchIntentForPackage(resolvedPkg) ?: return false
            launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            startActivity(launchIntent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun resolveLaunchPackage(query: String): String? {
        if (packageManager.getLaunchIntentForPackage(query) != null) {
            return query
        }
        val needle = query.lowercase()
        val mainIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val activities = packageManager.queryIntentActivities(mainIntent, 0)
        var startsWithPkg: String? = null
        var containsPkg: String? = null
        for (info in activities) {
            val pkg = info.activityInfo?.packageName ?: continue
            val label = info.loadLabel(packageManager)?.toString()?.trim()?.lowercase().orEmpty()
            if (label == needle || pkg.lowercase() == needle) {
                return pkg
            }
            if (startsWithPkg == null && label.startsWith(needle)) {
                startsWithPkg = pkg
            } else if (containsPkg == null && (label.contains(needle) || pkg.lowercase().contains(needle))) {
                containsPkg = pkg
            }
        }
        return startsWithPkg ?: containsPkg
    }

    private fun isEditableInput(node: AccessibilityNodeInfo): Boolean {
        val className = node.className?.toString().orEmpty()
        return node.isEditable || className.contains("EditText", ignoreCase = true)
    }

    private fun stripEmojisAndNormalize(text: String): String {
        val sb = StringBuilder()
        for (ch in text) {
            if (ch.isLetterOrDigit() || ch.isWhitespace() || ch == '.' || ch == '-' || ch == '_' || ch == '+') {
                sb.append(ch)
            }
        }
        return sb.toString().replace(Regex("\\s+"), " ").trim()
    }

    private fun collapseRepeats(text: String): String {
        val sb = StringBuilder()
        var prev: Char? = null
        for (ch in text.lowercase()) {
            if (ch != prev) {
                sb.append(ch)
                prev = ch
            }
        }
        return sb.toString()
    }

    fun clickNodeByText(targetText: String): Boolean {
        val needle = targetText.trim()
        val cleanNeedle = stripEmojisAndNormalize(needle)
        val collapsedNeedle = collapseRepeats(cleanNeedle)
        if (needle.isEmpty() && cleanNeedle.isEmpty()) return false
        val root = activeRootNode() ?: return false
        val isSendTarget = needle.equals("send", ignoreCase = true)
        val isSearchTarget = needle.equals("search", ignoreCase = true)

        fun matchesNode(node: AccessibilityNodeInfo, exactOnly: Boolean, allowCollapsed: Boolean = false): Boolean {
            val viewId = node.viewIdResourceName?.lowercase().orEmpty()
            if (isSendTarget &&
                (viewId.endsWith(":id/send") ||
                    viewId.endsWith("/send") ||
                    viewId.endsWith(":id/send_button") ||
                    viewId.contains("send_btn") ||
                    viewId.contains("btn_send"))
            ) {
                return true
            }
            if (isSearchTarget && (viewId.endsWith(":id/menuitem_search") || viewId.endsWith(":id/search_bar"))) {
                return true
            }
            val text = node.text?.toString()?.trim().orEmpty()
            val desc = node.contentDescription?.toString()?.trim().orEmpty()
            val normText = stripEmojisAndNormalize(text)
            val normDesc = stripEmojisAndNormalize(desc)
            if (allowCollapsed && collapsedNeedle.length >= 3) {
                val cText = collapseRepeats(normText)
                val cDesc = collapseRepeats(normDesc)
                if (cText.contains(collapsedNeedle) || cDesc.contains(collapsedNeedle)) {
                    return true
                }
            }
            if (exactOnly) {
                return text.equals(needle, ignoreCase = true) ||
                    desc.equals(needle, ignoreCase = true) ||
                    (cleanNeedle.isNotEmpty() &&
                        (normText.equals(cleanNeedle, ignoreCase = true) ||
                            normDesc.equals(cleanNeedle, ignoreCase = true)))
            }
            return text.contains(needle, ignoreCase = true) ||
                desc.contains(needle, ignoreCase = true) ||
                (cleanNeedle.isNotEmpty() &&
                    (normText.contains(cleanNeedle, ignoreCase = true) ||
                        normDesc.contains(cleanNeedle, ignoreCase = true)))
        }

        val matched = findFirstNode(root) { node ->
            !isEditableInput(node) && matchesNode(node, exactOnly = true)
        } ?: findFirstNode(root) { node ->
            !isEditableInput(node) && matchesNode(node, exactOnly = false)
        } ?: findFirstNode(root) { node ->
            matchesNode(node, exactOnly = true) || matchesNode(node, exactOnly = false)
        } ?: findFirstNode(root) { node ->
            !isEditableInput(node) && matchesNode(node, exactOnly = false, allowCollapsed = true)
        } ?: return false

        var clickable: AccessibilityNodeInfo? = matched
        while (clickable != null && !clickable.isClickable) {
            clickable = clickable.parent
        }

        val targetNode = clickable ?: matched
        return targetNode.performAction(AccessibilityNodeInfo.ACTION_CLICK)
    }

    fun setTextByHintOrLabel(label: String, value: String): Boolean {
        val needle = label.trim()
        val root = activeRootNode() ?: return false

        val editableNodes = mutableListOf<AccessibilityNodeInfo>()
        collectNodes(root) { node ->
            val className = node.className?.toString().orEmpty()
            node.isEditable || className.contains("EditText", ignoreCase = true)
        }.forEach { editableNodes.add(it) }

        if (editableNodes.isEmpty()) return false

        val targetNode = if (needle.isEmpty()) {
            editableNodes.firstOrNull { it.isFocused } ?: editableNodes.last()
        } else {
            editableNodes.firstOrNull { node ->
                matchesInputLabel(node, needle)
            } ?: editableNodes.firstOrNull { node ->
                // Fuzzy match common title/note keywords across Calendar / Keep / chat variants.
                val combined = buildInputMetadata(node)
                needle.split(" ").any { token ->
                    token.length >= 3 && combined.contains(token, ignoreCase = true)
                }
            } ?: editableNodes.firstOrNull { it.isFocused }
                ?: if (needle.equals("message", ignoreCase = true)) {
                    editableNodes.last()
                } else {
                    editableNodes.first()
                }
        }

        if (!targetNode.isFocused) {
            targetNode.performAction(AccessibilityNodeInfo.ACTION_CLICK)
        }
        targetNode.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, value)
        }
        return targetNode.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }

    private fun captureMeetLinkFromScreen(): String? {
        val root = activeRootNode() ?: return null
        val meetRegex = Regex("(?:https?://)?meet\\.google\\.com/[a-z]{3}-[a-z]{4}-[a-z]{3}", RegexOption.IGNORE_CASE)
        val matchedNode = findFirstNode(root) { node ->
            val text = node.text?.toString().orEmpty()
            val desc = node.contentDescription?.toString().orEmpty()
            meetRegex.containsMatchIn(text) || meetRegex.containsMatchIn(desc)
        } ?: return null
        val raw = (matchedNode.text?.toString().orEmpty() + " " + matchedNode.contentDescription?.toString().orEmpty())
        val found = meetRegex.find(raw)?.value ?: return null
        return if (found.startsWith("http", ignoreCase = true)) found else "https://$found"
    }

    fun executeSteps(
        steps: List<Map<String, Any?>>,
        onComplete: (Boolean, String) -> Unit
    ) {
        if (steps.isEmpty()) {
            onComplete(false, "No automation steps were provided.")
            return
        }
        runStepAt(steps, index = 0, completedCount = 0, capturedValue = "", onComplete = onComplete)
    }

    private fun runStepAt(
        steps: List<Map<String, Any?>>,
        index: Int,
        completedCount: Int,
        capturedValue: String,
        onComplete: (Boolean, String) -> Unit
    ) {
        if (index >= steps.size) {
            val detail = if (capturedValue.isNotEmpty()) {
                "Executed $completedCount of ${steps.size} steps ($capturedValue)."
            } else {
                "Executed $completedCount of ${steps.size} automation steps."
            }
            onComplete(completedCount > 0, detail)
            return
        }

        val step = steps[index]
        val action = (step["action"] ?: step["type"] ?: "").toString().trim().uppercase()

        when (action) {
            "OPEN_APP" -> {
                val pkg = (step["package_name"] ?: step["packageName"] ?: step["target"] ?: "")
                    .toString()
                    .trim()
                val ok = openTargetApp(pkg)
                if (!ok) {
                    onComplete(false, "Target app ($pkg) is not installed on this phone.")
                    return
                }
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, completedCount + 1, capturedValue, onComplete)
                }, 1100L)
            }

            "WAIT_MS" -> {
                val ms = (step["ms"] as? Number)?.toLong() ?: 800L
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, completedCount + 1, capturedValue, onComplete)
                }, ms.coerceIn(100L, 5000L))
            }

            "CAPTURE_MEET_LINK" -> {
                var captured = ""
                attemptWithRetries(
                    maxAttempts = 6,
                    delayMs = 500L,
                    operation = {
                        val link = captureMeetLinkFromScreen()
                        if (link != null) {
                            captured = link
                            true
                        } else {
                            false
                        }
                    },
                    onFinished = { ok ->
                        if (!ok || captured.isEmpty()) {
                            onComplete(false, "Created Google Meet screen, but could not capture the Meet link.")
                            return@attemptWithRetries
                        }
                        try {
                            val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            clipboard?.setPrimaryClip(
                                ClipData.newPlainText("Google Meet Link", "Join my Google Meet: $captured")
                            )
                        } catch (_: Exception) {
                        }
                        mainHandler.postDelayed({
                            runStepAt(steps, index + 1, completedCount + 1, captured, onComplete)
                        }, 450L)
                    }
                )
            }

            "CLICK_TEXT" -> {
                val target = (step["target"] ?: step["text"] ?: "").toString().trim()
                val optional = step["optional"] == true
                val isSend = target.equals("send", ignoreCase = true)
                attemptWithRetries(
                    maxAttempts = if (optional) 2 else if (isSend) 10 else 6,
                    delayMs = 500L,
                    operation = { clickNodeByText(target) },
                    onFinished = { ok ->
                        val nextCount = if (ok) completedCount + 1 else completedCount
                        mainHandler.postDelayed({
                            runStepAt(steps, index + 1, nextCount, capturedValue, onComplete)
                        }, 750L)
                    }
                )
            }

            "INPUT_TEXT" -> {
                val label = (step["label"] ?: step["hint"] ?: step["target"] ?: "").toString().trim()
                val rawValue = (step["value"] ?: step["text"] ?: "").toString()
                val resolvedValue = if (capturedValue.isNotEmpty()) {
                    rawValue.replace("{captured}", capturedValue)
                } else {
                    rawValue
                }
                attemptWithRetries(
                    maxAttempts = 5,
                    delayMs = 450L,
                    operation = { setTextByHintOrLabel(label, resolvedValue) },
                    onFinished = { ok ->
                        val nextCount = if (ok) completedCount + 1 else completedCount
                        mainHandler.postDelayed({
                            runStepAt(steps, index + 1, nextCount, capturedValue, onComplete)
                        }, 500L)
                    }
                )
            }

            "SCROLL" -> {
                val direction = (step["direction"] ?: step["target"] ?: "DOWN").toString().trim()
                val ok = performScroll(direction)
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, if (ok) completedCount + 1 else completedCount, capturedValue, onComplete)
                }, 450L)
            }

            "GLOBAL_BACK" -> {
                val ok = performGlobalAction(GLOBAL_ACTION_BACK)
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, if (ok) completedCount + 1 else completedCount, capturedValue, onComplete)
                }, 450L)
            }

            "GLOBAL_HOME" -> {
                val ok = performGlobalAction(GLOBAL_ACTION_HOME)
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, if (ok) completedCount + 1 else completedCount, capturedValue, onComplete)
                }, 450L)
            }

            "GLOBAL_RECENTS" -> {
                val ok = performGlobalAction(GLOBAL_ACTION_RECENTS)
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, if (ok) completedCount + 1 else completedCount, capturedValue, onComplete)
                }, 450L)
            }

            "GLOBAL_NOTIFICATIONS" -> {
                val ok = performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS)
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, if (ok) completedCount + 1 else completedCount, capturedValue, onComplete)
                }, 450L)
            }

            "PASTE_CLIPBOARD" -> {
                val ok = pasteFromClipboard()
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, if (ok) completedCount + 1 else completedCount, capturedValue, onComplete)
                }, 450L)
            }

            else -> {
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, completedCount, capturedValue, onComplete)
                }, 250L)
            }
        }
    }

    private fun attemptWithRetries(
        maxAttempts: Int,
        delayMs: Long,
        attempt: Int = 1,
        operation: () -> Boolean,
        onFinished: (Boolean) -> Unit
    ) {
        if (operation()) {
            onFinished(true)
            return
        }
        if (attempt >= maxAttempts) {
            onFinished(false)
            return
        }
        mainHandler.postDelayed({
            attemptWithRetries(maxAttempts, delayMs, attempt + 1, operation, onFinished)
        }, delayMs)
    }

    private fun activeRootNode(): AccessibilityNodeInfo? {
        rootInActiveWindow?.let { return it }
        return windows?.firstOrNull { it.isActive }?.root
    }

    private fun findFirstNode(
        root: AccessibilityNodeInfo,
        predicate: (AccessibilityNodeInfo) -> Boolean
    ): AccessibilityNodeInfo? {
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val current = queue.removeFirst()
            if (predicate(current)) {
                return current
            }
            for (i in 0 until current.childCount) {
                current.getChild(i)?.let { queue.add(it) }
            }
        }
        return null
    }

    private fun collectNodes(
        root: AccessibilityNodeInfo,
        predicate: (AccessibilityNodeInfo) -> Boolean
    ): List<AccessibilityNodeInfo> {
        val results = mutableListOf<AccessibilityNodeInfo>()
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        while (queue.isNotEmpty()) {
            val current = queue.removeFirst()
            if (predicate(current)) {
                results.add(current)
            }
            for (i in 0 until current.childCount) {
                current.getChild(i)?.let { queue.add(it) }
            }
        }
        return results
    }

    private fun performScroll(direction: String): Boolean {
        val dir = direction.trim().uppercase()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val dm = resources.displayMetrics
            val cx = dm.widthPixels / 2f
            val cy = dm.heightPixels / 2f
            val path = Path()
            when (dir) {
                "UP" -> {
                    path.moveTo(cx, dm.heightPixels * 0.30f)
                    path.lineTo(cx, dm.heightPixels * 0.78f)
                }
                "LEFT" -> {
                    path.moveTo(dm.widthPixels * 0.80f, cy)
                    path.lineTo(dm.widthPixels * 0.20f, cy)
                }
                "RIGHT" -> {
                    path.moveTo(dm.widthPixels * 0.20f, cy)
                    path.lineTo(dm.widthPixels * 0.80f, cy)
                }
                else -> {
                    path.moveTo(cx, dm.heightPixels * 0.75f)
                    path.lineTo(cx, dm.heightPixels * 0.25f)
                }
            }
            val gesture = GestureDescription.Builder()
                .addStroke(GestureDescription.StrokeDescription(path, 0L, 320L))
                .build()
            if (dispatchGesture(gesture, null, null)) {
                return true
            }
        }
        val root = activeRootNode() ?: return false
        val scrollable = findFirstNode(root) { it.isScrollable } ?: return false
        val action = if (dir == "UP" || dir == "LEFT") {
            AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD
        } else {
            AccessibilityNodeInfo.ACTION_SCROLL_FORWARD
        }
        return scrollable.performAction(action)
    }

    private fun pasteFromClipboard(): Boolean {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return false
        val clip = clipboard.primaryClip ?: return false
        if (clip.itemCount == 0) return false
        val value = clip.getItemAt(0).coerceToText(this)?.toString().orEmpty()
        if (value.isEmpty()) return false
        return setTextByHintOrLabel("", value)
    }

    private fun matchesInputLabel(node: AccessibilityNodeInfo, label: String): Boolean {
        val viewId = node.viewIdResourceName?.lowercase().orEmpty()
        if (label.equals("message", ignoreCase = true) && viewId.endsWith(":id/entry")) {
            return true
        }
        if (label.equals("search", ignoreCase = true) && viewId.endsWith(":id/search_src_text")) {
            return true
        }
        val metadata = buildInputMetadata(node)
        return metadata.contains(label, ignoreCase = true)
    }

    private fun buildInputMetadata(node: AccessibilityNodeInfo): String {
        val hint = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            node.hintText?.toString().orEmpty()
        } else {
            ""
        }
        val text = node.text?.toString().orEmpty()
        val desc = node.contentDescription?.toString().orEmpty()
        val viewId = node.viewIdResourceName.orEmpty()
        val labeledByText = node.labeledBy?.text?.toString().orEmpty()
        return "$hint $text $desc $viewId $labeledByText"
    }
}
