package com.pushup.pushup_tracker

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    private fun isHealthPolicyIntent(intent: Intent?): Boolean {
        val action = intent?.action ?: return false
        return action == "android.intent.action.VIEW_PERMISSION_USAGE" ||
            action == "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"
    }

    override fun getInitialRoute(): String? {
        if (isHealthPolicyIntent(intent)) return "/privacy"
        return super.getInitialRoute()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isHealthPolicyIntent(intent)) {
            getFlutterEngine()?.navigationChannel?.pushRoute("/privacy")
        }
    }
}
