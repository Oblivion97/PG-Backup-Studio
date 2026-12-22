package io.github.oblivion97.pgbackupstudio

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException

/** Lets the app picked in the share sheet read the one exported file. Everything else stays private. */
class SharedFiles : ContentProvider() {
    override fun onCreate() = true

    private fun file(uri: Uri): File {
        val name = uri.lastPathSegment ?: throw FileNotFoundException()
        val dir = dir(context!!)
        val file = File(dir, name)
        if (file.canonicalFile.parentFile != dir.canonicalFile || !file.isFile) throw FileNotFoundException()
        return file
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("Read only")
        return ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun query(uri: Uri, projection: Array<String>?, selection: String?, args: Array<String>?, sort: String?): Cursor {
        val f = file(uri)
        val columns = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        return MatrixCursor(columns).apply {
            addRow(columns.map {
                when (it) {
                    OpenableColumns.DISPLAY_NAME -> f.name
                    OpenableColumns.SIZE -> f.length()
                    else -> null
                }
            })
        }
    }

    override fun getType(uri: Uri) = if (uri.path.orEmpty().endsWith(".json")) "application/json" else "text/csv"
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, args: Array<String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?) = 0

    companion object {
        private fun dir(context: Context) = File(context.cacheDir, "shared")

        /** Keeps only the newest export: query results should not pile up on the phone. */
        fun put(context: Context, name: String, content: String): Uri {
            val dir = dir(context)
            dir.deleteRecursively()
            check(dir.mkdirs()) { "There is no room to write the file." }
            val safe = name.replace(Regex("[^\\w.-]"), "_").trimStart('.')
            File(dir, safe).writeText(content)
            return Uri.Builder().scheme("content").authority("${context.packageName}.shared").appendPath(safe).build()
        }
    }
}
