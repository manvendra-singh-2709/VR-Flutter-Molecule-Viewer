package com.example.vr_molecular_view.logging

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Process
import android.provider.MediaStore
import android.util.Log
import android.webkit.MimeTypeMap
import java.io.OutputStream
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * Keeps a running log of this app in the headset's shared Downloads folder
 * (`Download/log.log`), readable from the Quest's Files app or with
 * `adb pull /sdcard/Download/log.log`:
 *
 * - everything this process writes to logcat (Flutter `debugPrint`, Kotlin
 *   `Log`, Spatial SDK and camera messages, native "Fatal signal" lines),
 *   streamed live;
 * - the full stack trace of any uncaught Java/Kotlin crash, written before
 *   the process dies.
 *
 * Uses MediaStore, so no storage permission is needed (Android 10+). The file
 * is restarted once it grows past [MAX_LOG_BYTES].
 */
object DownloadsLog {
  private const val TAG = "DownloadsLog"
  private const val LOG_FILE_NAME = "log.log"
  private const val MAX_LOG_BYTES = 5L * 1024 * 1024

  private val writeLock = Any()
  private var logStream: OutputStream? = null
  private var isStarted = false

  fun start(context: Context) {
    synchronized(writeLock) {
      if (isStarted) return
      isStarted = true
    }
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
      Log.w(TAG, "Downloads log needs Android 10+; skipping")
      return
    }
    try {
      logStream = openLogFile(context)
    } catch (error: Exception) {
      Log.e(TAG, "Could not open Download/$LOG_FILE_NAME", error)
      return
    }
    writeLine("")
    writeLine("===== Molecular Viewer started ${timestamp()} =====")
    writeLine(
        "Device: ${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE} " +
            "(API ${Build.VERSION.SDK_INT}) · build ${Build.DISPLAY} · pid ${Process.myPid()}"
    )
    installCrashHandler()
    streamOwnLogcat()
  }

  /** Appends one line (thread-safe, flushed immediately so nothing is lost on a crash). */
  fun writeLine(line: String) {
    synchronized(writeLock) {
      val stream = logStream ?: return
      try {
        stream.write((line + "\n").toByteArray())
        stream.flush()
      } catch (error: Exception) {
        Log.e(TAG, "Writing the log failed; stopping", error)
        logStream = null
      }
    }
  }

  private fun installCrashHandler() {
    val previousHandler = Thread.getDefaultUncaughtExceptionHandler()
    Thread.setDefaultUncaughtExceptionHandler { crashedThread, throwable ->
      val stackTrace = StringWriter().also { throwable.printStackTrace(PrintWriter(it)) }
      writeLine("")
      writeLine("!!!!! CRASH ${timestamp()} on thread \"${crashedThread.name}\" !!!!!")
      writeLine(stackTrace.toString().trimEnd())
      writeLine("!!!!! END CRASH !!!!!")
      previousHandler?.uncaughtException(crashedThread, throwable)
    }
  }

  /**
   * Apps may read their own process's logcat without any permission. This
   * copies it line by line into the file until the process exits.
   */
  private fun streamOwnLogcat() {
    thread(name = "DownloadsLogcat", isDaemon = true) {
      try {
        val logcat =
            Runtime.getRuntime()
                .exec(arrayOf("logcat", "-v", "threadtime", "--pid=${Process.myPid()}"))
        logcat.inputStream.bufferedReader().useLines { lines ->
          lines.forEach { line -> if (!line.contains(TAG)) writeLine(line) }
        }
      } catch (error: Exception) {
        writeLine("[DownloadsLog] logcat stream stopped: ${error.message}")
      }
    }
  }

  /** Finds this app's existing Download/log.log, or creates it. */
  private fun openLogFile(context: Context): OutputStream {
    val resolver = context.contentResolver
    val downloads = MediaStore.Downloads.EXTERNAL_CONTENT_URI
    var logUri: Uri? = null
    var existingSize = 0L
    resolver
        .query(
            downloads,
            arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.SIZE),
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
            arrayOf(LOG_FILE_NAME, Environment.DIRECTORY_DOWNLOADS + "/"),
            null,
        )
        ?.use { cursor ->
          if (cursor.moveToFirst()) {
            logUri = ContentUris.withAppendedId(downloads, cursor.getLong(0))
            existingSize = cursor.getLong(1)
          }
        }
    val uri =
        logUri
            ?: resolver.insert(
                downloads,
                ContentValues().apply {
                  put(MediaStore.MediaColumns.DISPLAY_NAME, LOG_FILE_NAME)
                  // Match the extension so MediaStore keeps the name "log.log".
                  put(
                      MediaStore.MediaColumns.MIME_TYPE,
                      MimeTypeMap.getSingleton().getMimeTypeFromExtension("log")
                          ?: "application/octet-stream",
                  )
                  put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                },
            )
            ?: throw IllegalStateException("MediaStore refused to create $LOG_FILE_NAME")
    val writeMode = if (existingSize > MAX_LOG_BYTES) "wt" else "wa" // restart when too big
    return resolver.openOutputStream(uri, writeMode)
        ?: throw IllegalStateException("Could not open $LOG_FILE_NAME for writing")
  }

  private fun timestamp(): String =
      SimpleDateFormat("yyyy-MM-dd HH:mm:ss.SSS", Locale.US).format(Date())
}
