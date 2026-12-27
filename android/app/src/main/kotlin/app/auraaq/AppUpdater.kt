package app.auraaq

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File

/** Lets Android's installer read a downloaded update, and nothing else (update_paths.xml). */
class UpdateFileProvider : FileProvider()

/** The installed version, and handing a downloaded newer one to Android's own installer. */
class AppUpdater(private val activity: Activity) {
    private val pm get() = activity.packageManager

    /** Null in the build for Google Play, which may not install anything (src/play): the app then shows no updates. */
    @Suppress("DEPRECATION")
    fun installed(): Map<String, Any?>? {
        val p = pm.getPackageInfo(activity.packageName, PackageManager.GET_PERMISSIONS)
        if (p.requestedPermissions?.contains(android.Manifest.permission.REQUEST_INSTALL_PACKAGES) != true) return null
        val build = if (Build.VERSION.SDK_INT >= 28) p.longVersionCode.toInt() else p.versionCode
        return mapOf("package" to activity.packageName, "version" to (p.versionName ?: ""), "build" to build)
    }

    fun install(path: String): String {
        val file = File(path)
        if (!isOurs(file)) return "wrong_app"
        if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) {
            activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")))
            return "permission"
        }
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", file)
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
        return "started"
    }

    /** Same app, same signing key. Android checks this too; asking first gives a clear message. */
    private fun isOurs(file: File): Boolean {
        val flag = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
            else @Suppress("DEPRECATION") PackageManager.GET_SIGNATURES
        val theirs = pm.getPackageArchiveInfo(file.absolutePath, flag) ?: return false
        if (theirs.packageName != activity.packageName) return false
        val a = signers(theirs)
        val b = signers(pm.getPackageInfo(activity.packageName, flag))
        return a.isEmpty() || a == b // some phones do not read signers from a file: then Android's own check decides
    }

    private fun signers(p: PackageInfo): Set<String> {
        val s = if (Build.VERSION.SDK_INT >= 28) p.signingInfo?.apkContentsSigners else @Suppress("DEPRECATION") p.signatures
        return s?.map { it.toCharsString() }?.toSet() ?: emptySet()
    }
}
