package com.pocketsafe.catcher

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.pocketsafe.AppDb
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/** The Add / Ignore buttons on a caught-payment notification. */
class Actions : BroadcastReceiver() {
    companion object { const val ADD = "add"; const val IGNORE = "ignore" }

    override fun onReceive(ctx: Context, intent: Intent) {
        val id = intent.getLongExtra("id", -1).takeIf { it >= 0 } ?: return
        val done = goAsync()
        CoroutineScope(Dispatchers.IO).launch {
            try {
                if (intent.action == ADD) Notify.add(ctx, id) else AppDb.dao(ctx).setCaught(id, "ignored")
                Notify.cancel(ctx, id)
            } finally { done.finish() }
        }
    }
}
