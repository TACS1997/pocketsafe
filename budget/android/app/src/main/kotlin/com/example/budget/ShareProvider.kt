package com.budget.tracker_app

// PocketSafe: lets CavyLife (the owner's health app, its Shopping list) read what is left in the budgets chosen in
// Settings -> Share with CavyLife. Read only; any other app, or a CavyLife signed by someone else, gets nothing.
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Build
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray

const val SHARE_KEY = "psShareCavy" // written by psWidgets.dart: [{id, name, left, currency, at}]
private const val CAVYLIFE = "com.cavylife"
private const val CAVYLIFE_CERT = "c381bb9ad8783445378f8068c3755f272c7a40c8463460c70454b775c01f46b6" // SHA-256
val SHARE_COLUMNS = arrayOf("id", "name", "left", "currency", "at")

/** The shared budgets as table rows; empty when nothing is shared or the text can't be read. */
fun shareRows(json: String?): List<Array<Any>> = runCatching {
    val a = JSONArray(json ?: "[]")
    (0 until a.length()).map { i -> a.getJSONObject(i).let { arrayOf<Any>(it.getString("id"), it.getString("name"), it.getDouble("left"), it.getString("currency"), it.getLong("at")) } }
}.getOrDefault(emptyList())

class ShareProvider : ContentProvider() {
    // shortcut: Android 9+ only (older ones can't check a certificate this way), add a signature check if someone needs it.
    private fun trusted(ctx: Context) = callingPackage == CAVYLIFE && Build.VERSION.SDK_INT >= 28 &&
        ctx.packageManager.hasSigningCertificate(CAVYLIFE, CAVYLIFE_CERT.chunked(2).map { it.toInt(16).toByte() }.toByteArray(), PackageManager.CERT_INPUT_SHA256)

    override fun onCreate() = true
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? {
        val ctx = context ?: return null
        if (!trusted(ctx)) return null
        return MatrixCursor(SHARE_COLUMNS).apply { shareRows(HomeWidgetPlugin.getData(ctx).getString(SHARE_KEY, null)).forEach { addRow(it) } }
    }
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
}
