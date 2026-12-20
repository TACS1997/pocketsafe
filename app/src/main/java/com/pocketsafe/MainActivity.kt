package com.pocketsafe

import android.content.Intent
import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.appcompat.app.AppCompatActivity
import com.pocketsafe.ui.AppRoot
import com.pocketsafe.ui.Nav
import com.pocketsafe.ui.Screen

class MainActivity : AppCompatActivity() {
    private val nav = Nav()

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        openCaught(intent)
        setContent { AppRoot(nav) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        openCaught(intent)
    }

    /** A caught payment's "Edit" button: open it in the edit screen. */
    private fun openCaught(i: Intent?) {
        val id = i?.getLongExtra("caught", 0) ?: 0
        if (id > 0) { nav.go(Screen.Edit(caught = id)); i?.removeExtra("caught") }
    }
}
