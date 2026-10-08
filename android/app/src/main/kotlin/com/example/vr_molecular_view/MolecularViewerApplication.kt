package com.example.vr_molecular_view

import android.app.Application
import com.example.vr_molecular_view.logging.DownloadsLog

/**
 * Starts the Download/log.log logger as soon as the process starts, so it
 * covers both the 2D app (MainActivity) and Room Mode (RoomActivity).
 */
class MolecularViewerApplication : Application() {
  override fun onCreate() {
    super.onCreate()
    DownloadsLog.start(this)
  }
}
