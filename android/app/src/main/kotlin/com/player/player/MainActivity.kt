package com.player.player

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Display
import android.view.WindowManager
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Базовый AudioServiceActivity + явный запрос максимальной частоты
 * обновления у системы.
 *
 * По умолчанию Android (особенно на устройствах с переменной частотой
 * — Realme/OnePlus/Xiaomi) не даёт приложению 120 Hz, пока оно само
 * об этом не попросит. Без этого Flutter-приложение рендерится на
 * 60 Hz даже если телефон поддерживает 90/120 Hz.
 *
 * Здесь мы при старте находим максимальный режим экрана с тем же
 * физическим разрешением, что и текущий, и просим систему отдать
 * приложение в этом режиме. Если устройство не поддерживает выбор
 * режимов (старая прошивка / fallback) — мы остаёмся на дефолте,
 * никаких эксепшенов.
 */
class MainActivity : AudioServiceActivity() {
    companion object {
        private const val ACTION_SEARCH = "com.player.player.SEARCH"
        private const val EXTRA_QUERY = "query"

        /** Strict external deep-link paths: one 10-character playlist id. */
        private val ID_PATH = Regex("^/([0-9A-Za-z]{10})$")
        private val HTTPS_PATH = Regex("^/p/([0-9A-Za-z]{10})$")

        /** Открыть приложение с поиском [query] (уведомление о распознанной песне). */
        fun searchIntent(context: Context, query: String): Intent =
            Intent(context, MainActivity::class.java)
                .setAction(ACTION_SEARCH)
                .putExtra(EXTRA_QUERY, query)
                // Уже открытый экземпляр получает onNewIntent, а не дубль поверх.
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
    }

    private var updateChannel: MethodChannel? = null
    private var diagnosticsChannel: MethodChannel? = null
    private var localeChannel: MethodChannel? = null

    /** Поиск из уведомления (lib/ui/widgets/song_recognition_listener.dart). */
    private var recognitionChannel: MethodChannel? = null

    /**
     * Резервная доставка deep link в Dart. app_links обрабатывает холодный
     * старт и onNewIntent, но при уже запущенном приложении событие может
     * потеряться между Activity и Flutter. Канал гарантирует передачу.
     */
    private var deepLinkChannel: MethodChannel? = null

    /** Запрос холодного старта: Dart забирает его, когда готов UI. */
    private var pendingSearch: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Регистрация SoulseekPlugin (MethodChannel "soulseek/methods",
        // EventChannel "soulseek/events"). Plugin сам управляет lifecycle
        // через FlutterPlugin.onAttachedToEngine / onDetachedFromEngine.
        flutterEngine.plugins.add(SoulseekPlugin())

        // Отчёт о состоянии secure storage (настройки Soulseek → Troubleshooting).
        diagnosticsChannel = SecureStorageDiagnostics.register(
            flutterEngine.dartExecutor.binaryMessenger,
            this
        )

        // Язык нативных уведомлений, плитки и Toast. Flutter присылает
        // явный выбор или "system"; значение переживает перезапуск.
        localeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "player/app_locale"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "setLanguage") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                AppLocale.set(this, call.argument<String>("language"))
                // Обновляем имена уже созданных каналов уведомлений.
                SoulseekNotification(this)
                SongRecognitionNotifications(this)
                result.success(null)
            }
        }

        recognitionChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "player/song_recognition"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "takePendingSearch") {
                    result.success(pendingSearch)
                    pendingSearch = null
                } else {
                    result.notImplemented()
                }
            }
        }

        deepLinkChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "player/deep_link"
        )

        updateChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "player/app_update"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "installApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("INVALID_PATH", "APK path is missing.", null)
                    return@setMethodCallHandler
                }

                try {
                    val status = installApk(path)
                    result.success(status)
                } catch (error: Throwable) {
                    result.error("INSTALL_FAILED", error.message, null)
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Пересоздание activity (поворот, смерть процесса) — запрос уже обработан.
        if (savedInstanceState == null) pendingSearch = searchQueryOf(intent)
        super.onCreate(savedInstanceState)
        applyHighRefreshRate()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Keep getIntent() in sync for plugins that read it on reattach.
        setIntent(intent)
        playlistLinkOf(intent)?.let { link ->
            deepLinkChannel?.invokeMethod("link", link)
        }
        val query = searchQueryOf(intent) ?: return
        val channel = recognitionChannel
        if (channel != null) {
            channel.invokeMethod("search", query)
        } else {
            pendingSearch = query
        }
    }

    /**
     * Строгий разбор внешнего deep link: `playerapp://p/<id>` или
     * `https://<host>/p/<id>`, ровно один 10-символьный id. Пустой путь
     * (`/p/`) и лишний сегмент (`/p/<id>/extra`) игнорируются, чтобы Android
     * не открывал приложение на путь, который шлюз всё равно отдаст как 404.
     */
    private fun playlistLinkOf(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_VIEW) return null
        val data = intent.data ?: return null
        if (!data.userInfo.isNullOrEmpty()) return null
        val scheme = data.scheme?.lowercase() ?: return null

        if (scheme == "playerapp") {
            if (!data.host.equals("p", ignoreCase = true)) return null
            if (data.port != -1) return null
            val id = ID_PATH.matchEntire(data.path ?: return null)
                ?.groupValues?.get(1) ?: return null
            return "playerapp://p/$id"
        }

        if (scheme == "https") {
            if (data.host.isNullOrEmpty()) return null
            if (data.port != -1 && data.port != 443) return null
            val id = HTTPS_PATH.matchEntire(data.path ?: return null)
                ?.groupValues?.get(1) ?: return null
            return "https://${data.host}/p/$id"
        }

        return null
    }

    private fun searchQueryOf(intent: Intent?): String? {
        if (intent?.action != ACTION_SEARCH) return null
        // Запуск из «Недавних» повторяет исходный intent — не ищем заново.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        return intent.getStringExtra(EXTRA_QUERY)?.takeIf { it.isNotBlank() }
    }

    /**
     * Возвращает "installStarted", если установщик открыт, или
     * "permissionRequired", если пользователя увели в настройки за
     * разрешением. Важно: во втором случае мы НЕ бросаем исключение —
     * скачанный APK остаётся на месте, и Dart-слой просто предложит
     * нажать «Установить» повторно, без нового скачивания.
     */
    private fun installApk(path: String): String {
        val apk = File(path)
        require(apk.exists() && apk.length() > 0L) { "Downloaded APK was not found." }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            return "permissionRequired"
        }

        val apkUri = FileProvider.getUriForFile(
            this,
            "$packageName.update_file_provider",
            apk
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return "installStarted"
    }

    private fun applyHighRefreshRate() {
        try {
            val display: Display = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                display ?: return
            } else {
                @Suppress("DEPRECATION")
                windowManager.defaultDisplay ?: return
            }

            val current = display.mode
            val modes = display.supportedModes
            if (modes.isEmpty()) return

            // Ищем режим с тем же физическим разрешением и максимальной
            // частотой обновления. Менять разрешение мы не хотим —
            // это вызывает перерисовку и хуже выглядит.
            val best = modes
                .filter {
                    it.physicalWidth == current.physicalWidth &&
                            it.physicalHeight == current.physicalHeight
                }
                .maxByOrNull { it.refreshRate }
                ?: return

            val params: WindowManager.LayoutParams = window.attributes
            params.preferredDisplayModeId = best.modeId
            // Подсказка для прошивок OPPO/Realme/OnePlus, которые
            // иногда игнорируют preferredDisplayModeId, но уважают
            // preferredRefreshRate.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                params.preferredRefreshRate = best.refreshRate
            }
            window.attributes = params
        } catch (_: Throwable) {
            // best-effort; на любой случай — молча остаёмся на дефолте.
        }
    }
}
