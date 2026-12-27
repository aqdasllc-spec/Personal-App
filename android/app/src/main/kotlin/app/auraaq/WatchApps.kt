package app.auraaq

import android.content.Context
import android.content.Intent

/** The apps that bring messages to a watch (lib/features/settings/watch.dart): which are here, and opening one. */
internal object WatchApps {
    private fun way(c: Context, name: String): Intent? = c.packageManager.getLaunchIntentForPackage(name)

    fun installed(c: Context, names: List<String>) = names.filter { way(c, it) != null }

    fun open(c: Context, name: String): Boolean = try {
        way(c, name)?.let { c.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true } ?: false
    } catch (e: Exception) {
        false
    }
}
