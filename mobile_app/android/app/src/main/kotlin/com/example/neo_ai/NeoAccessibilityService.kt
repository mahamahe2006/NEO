package com.example.neo_ai

import android.accessibilityservice.AccessibilityService
import android.content.Intent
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

    fun openTargetApp(packageName: String): Boolean {
        val cleanPkg = packageName.trim()
        if (cleanPkg.isEmpty()) return false
        return try {
            val launchIntent = packageManager.getLaunchIntentForPackage(cleanPkg) ?: return false
            launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            startActivity(launchIntent)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun clickNodeByText(targetText: String): Boolean {
        val needle = targetText.trim()
        if (needle.isEmpty()) return false
        val root = activeRootNode() ?: return false

        val matched = findFirstNode(root) { node ->
            val text = node.text?.toString()?.trim().orEmpty()
            val desc = node.contentDescription?.toString()?.trim().orEmpty()
            text.equals(needle, ignoreCase = true) ||
                desc.equals(needle, ignoreCase = true) ||
                text.contains(needle, ignoreCase = true) ||
                desc.contains(needle, ignoreCase = true)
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
            editableNodes.firstOrNull { it.isFocused } ?: editableNodes.first()
        } else {
            editableNodes.firstOrNull { node ->
                matchesInputLabel(node, needle)
            } ?: editableNodes.firstOrNull { node ->
                // Fuzzy match common title/note keywords across Calendar / Keep variants.
                val combined = buildInputMetadata(node)
                needle.split(" ").any { token ->
                    token.length >= 3 && combined.contains(token, ignoreCase = true)
                }
            }
        } ?: return false

        targetNode.performAction(AccessibilityNodeInfo.ACTION_FOCUS)
        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, value)
        }
        return targetNode.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }

    fun executeSteps(
        steps: List<Map<String, Any?>>,
        onComplete: (Boolean, String) -> Unit
    ) {
        if (steps.isEmpty()) {
            onComplete(false, "No automation steps were provided.")
            return
        }
        runStepAt(steps, index = 0, completedCount = 0, onComplete = onComplete)
    }

    private fun runStepAt(
        steps: List<Map<String, Any?>>,
        index: Int,
        completedCount: Int,
        onComplete: (Boolean, String) -> Unit
    ) {
        if (index >= steps.size) {
            onComplete(
                completedCount > 0,
                "Executed $completedCount of ${steps.size} automation steps."
            )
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
                    runStepAt(steps, index + 1, completedCount + 1, onComplete)
                }, 1100L)
            }

            "CLICK_TEXT" -> {
                val target = (step["target"] ?: step["text"] ?: "").toString().trim()
                attemptWithRetries(
                    maxAttempts = 4,
                    delayMs = 450L,
                    operation = { clickNodeByText(target) },
                    onFinished = { ok ->
                        val nextCount = if (ok) completedCount + 1 else completedCount
                        mainHandler.postDelayed({
                            runStepAt(steps, index + 1, nextCount, onComplete)
                        }, 550L)
                    }
                )
            }

            "INPUT_TEXT" -> {
                val label = (step["label"] ?: step["hint"] ?: "").toString().trim()
                val value = (step["value"] ?: step["text"] ?: "").toString()
                attemptWithRetries(
                    maxAttempts = 4,
                    delayMs = 450L,
                    operation = { setTextByHintOrLabel(label, value) },
                    onFinished = { ok ->
                        val nextCount = if (ok) completedCount + 1 else completedCount
                        mainHandler.postDelayed({
                            runStepAt(steps, index + 1, nextCount, onComplete)
                        }, 450L)
                    }
                )
            }

            else -> {
                mainHandler.postDelayed({
                    runStepAt(steps, index + 1, completedCount, onComplete)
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

    private fun matchesInputLabel(node: AccessibilityNodeInfo, label: String): Boolean {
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
