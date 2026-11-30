package com.alsaba.almorabbi

import android.app.backup.BackupManager
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.enableEdgeToEdge
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // After an account deletion the app must really end, not hide: on
        // Android 12+ SystemNavigator.pop() / Back only moves a root task to
        // the back, so the engine — and the deleted account's state in the
        // Dart isolate — would survive and come back on the next open.
        // finishAndRemoveTask() destroys this activity, and with it the
        // engine it created (this activity never uses a cached engine), so
        // the next launch runs main() from nothing. lib/core/app_closer.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "finishAndRemoveTask" -> {
                        result.success(true)
                        finishAndRemoveTask()
                    }
                    // After an account deletion cleared the phone: the Auto
                    // Backup copy still holds the deleted account, and a
                    // restore would bring it back. Ask for a new backup of
                    // what is left (lib/core/app_closer.dart).
                    "backupDataChanged" -> {
                        BackupManager(this).dataChanged()
                        result.success(true)
                    }
                    "canPinKgHomeShortcut" -> {
                        result.success(ShortcutManagerCompat.isRequestPinShortcutSupported(this))
                    }
                    "pinKgHomeShortcut" -> {
                        val shortLabel = call.argument<String>("shortLabel")?.trim()
                            ?.takeIf { it.isNotEmpty() } ?: "روضة البيت"
                        val longLabel = call.argument<String>("longLabel")?.trim()
                            ?.takeIf { it.isNotEmpty() } ?: shortLabel
                        if (!ShortcutManagerCompat.isRequestPinShortcutSupported(this)) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val launchIntent = Intent(
                            Intent.ACTION_VIEW,
                            Uri.parse("https://tg-api.alsaba.cloud/kg"),
                            this,
                            MainActivity::class.java,
                        )
                        val shortcut = ShortcutInfoCompat.Builder(this, "kg_home")
                            .setShortLabel(shortLabel)
                            .setLongLabel(longLabel)
                            .setIcon(IconCompat.createWithResource(this, R.drawable.ic_shortcut_kg_home))
                            .setIntent(launchIntent)
                            .build()
                        val accepted = ShortcutManagerCompat.requestPinShortcut(this, shortcut, null)
                        result.success(accepted)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private companion object {
        const val APP_CHANNEL = "almorabbi/app"
    }
}
