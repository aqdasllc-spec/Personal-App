package app.auraaq

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * The folder its owner chose for the weekly backup. Auraaq may write into that one folder and nowhere else, and takes away
 * only backups it wrote there itself.
 */
class BackupFolder(private val a: Activity) {
    companion object {
        const val PICK = 7401
        private const val PREFS = "auraaq_backup_folder"
        private val work = Executors.newSingleThreadExecutor()

        /** Which of [written] (oldest first) to take away so that [keep] stay. */
        fun old(written: List<String>, keep: Int): List<String> = written.dropLast(keep.coerceAtLeast(1))
    }

    private val prefs get() = a.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private val files get() = a.applicationContext.contentResolver
    private var asked: MethodChannel.Result? = null

    private fun tree(): Uri? = prefs.getString("tree", null)?.let(Uri::parse)
    private fun allowed(u: Uri) = files.persistedUriPermissions.any { it.uri == u && it.isWritePermission }

    /** "Documents/Auraaq", as far as the address tells. */
    private fun name(u: Uri): String = DocumentsContract.getTreeDocumentId(u).substringAfter(':').ifEmpty { "Your chosen folder" }

    fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "folder" -> result.success(tree()?.takeIf(::allowed)?.let(::name))
            "pick" -> {
                asked?.success(null)
                asked = result
                try {
                    @Suppress("DEPRECATION")
                    a.startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION),
                        PICK,
                    )
                } catch (e: Exception) {
                    asked = null
                    result.error("pick", "This phone cannot choose a folder.", null)
                }
            }
            "save" -> {
                val from = File(call.argument<String>("path")!!)
                val name = call.argument<String>("name")!!
                val keep = call.argument<Int>("keep") ?: 2
                val main = Handler(Looper.getMainLooper())
                work.execute {
                    try {
                        save(from, name, keep)
                        main.post { result.success(null) }
                    } catch (e: SecurityException) {
                        main.post { result.error("folder", e.message, null) }
                    } catch (e: Exception) {
                        main.post { result.error("write", e.message, null) }
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun onResult(code: Int, data: Intent?) {
        val r = asked ?: return
        asked = null
        val u = data?.data
        if (code != Activity.RESULT_OK || u == null) return r.success(null)
        try {
            val both = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            files.takePersistableUriPermission(u, both)
            val before = tree()
            if (before != null && before != u) {
                try {
                    files.releasePersistableUriPermission(before, both)
                } catch (e: SecurityException) {
                }
                prefs.edit().remove("written").apply() // those in the old folder stay there
            }
            prefs.edit().putString("tree", u.toString()).apply()
            r.success(name(u))
        } catch (e: Exception) {
            r.error("pick", "Auraaq was not allowed to write there. Choose another folder.", null)
        }
    }

    private fun save(from: File, name: String, keep: Int) {
        val u = tree()?.takeIf(::allowed) ?: throw SecurityException("no folder")
        val dir = DocumentsContract.buildDocumentUriUsingTree(u, DocumentsContract.getTreeDocumentId(u))
        val doc = try {
            DocumentsContract.createDocument(files, dir, "application/octet-stream", name)
        } catch (e: java.io.FileNotFoundException) {
            throw SecurityException("the folder is gone")
        } catch (e: IllegalArgumentException) {
            throw SecurityException("the folder is gone")
        } ?: throw SecurityException("the folder is gone")
        try {
            var n = 0L
            from.inputStream().use { i -> (files.openOutputStream(doc) ?: throw IOException("cannot write")).use { o -> n = i.copyTo(o) } }
            if (n != from.length()) throw IOException("not all of it was written")
        } catch (e: Exception) {
            try {
                DocumentsContract.deleteDocument(files, doc)
            } catch (x: Exception) {
            }
            throw e
        }
        // only now, with the new one safely there, the oldest of our own go
        val was = JSONArray(prefs.getString("written", "[]")).let { l -> List(l.length()) { l.getString(it) } } + doc.toString()
        val gone = old(was, keep)
        for (g in gone) {
            try {
                DocumentsContract.deleteDocument(files, Uri.parse(g))
            } catch (e: Exception) {
            }
        }
        prefs.edit().putString("written", JSONArray(was - gone.toSet()).toString()).apply()
    }
}
