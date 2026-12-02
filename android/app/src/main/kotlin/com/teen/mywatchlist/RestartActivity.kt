package com.teen.mywatchlist

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Process

/**
 * ProcessPhoenix-style translucent trampoline running in `android:process=":restart"`.
 *
 * Killing the main process from a separate process and then starting the relaunch intent
 * ensures Android spawns a brand-new main process (fresh Dart isolate, BLoCs, and static
 * singletons) without any in-process race condition.
 */
class RestartActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val mainPid = intent.getIntExtra(EXTRA_MAIN_PID, -1)
        val relaunchIntent = extractRelaunchIntent()
        relaunchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)

        if (mainPid > 0 && mainPid != Process.myPid()) {
            Process.killProcess(mainPid)
        }
        startActivity(relaunchIntent)
        finish()
        Runtime.getRuntime().exit(0)
    }

    private fun extractRelaunchIntent(): Intent {
        val extra = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(EXTRA_RELAUNCH_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(EXTRA_RELAUNCH_INTENT)
        }
        return extra
            ?: packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
    }

    companion object {
        const val EXTRA_RELAUNCH_INTENT = "com.teen.mywatchlist.extra.RELAUNCH_INTENT"
        const val EXTRA_MAIN_PID = "com.teen.mywatchlist.extra.MAIN_PID"

        fun triggerRestart(context: Context) {
            val relaunch = context.packageManager
                .getLaunchIntentForPackage(context.packageName)
                ?: Intent(context, MainActivity::class.java)
            relaunch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)

            val restart = Intent(context, RestartActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                putExtra(EXTRA_RELAUNCH_INTENT, relaunch)
                putExtra(EXTRA_MAIN_PID, Process.myPid())
            }
            context.startActivity(restart)
        }
    }
}
