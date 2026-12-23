package com.example.neo_ai

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

/**
 * Official Android DevicePolicyManager receiver scoped exclusively to `<force-lock />`
 * so user-approved bedtime schedules can lock the screen via `lockNow()`.
 */
class SmartScheduleDeviceAdminReceiver : DeviceAdminReceiver() {
    override fun onEnabled(context: Context, intent: Intent) {
        super.onEnabled(context, intent)
        SmartScheduleEngine.rescheduleAllFromDisk(context)
    }

    override fun onDisabled(context: Context, intent: Intent) {
        super.onDisabled(context, intent)
        SmartScheduleEngine.cancelAllLockAlarms(context)
    }

    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        return "Disabling NEOERA Device Admin turns off automatic bedtime screen locking while preserving health reminder notifications."
    }
}
