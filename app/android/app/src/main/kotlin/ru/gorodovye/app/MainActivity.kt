package ru.gorodovye.app

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.OrientationEventListener
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.util.concurrent.Executors

// Свои снимки живут в приложении и привязаны к городовому: чистка галереи
// телефона не должна их стирать (автор, 11.09.2026). В галерею каждый
// снимок камеры уходит ещё и копией — «Картинки/Городовые»; удаление
// в приложении копию не трогает.
//
// Канал свой, а не пакет: несколько коротких действий.
class MainActivity : FlutterActivity() {
    /// Кодирование и запись — не на главном потоке Android. Иначе на время
    /// JPEG замирает всё, что рисует система, включая превью камеры.
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var cameraOrientationListener: OrientationEventListener? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "open") {
                    // Запуск чужого экрана — только с главного потока.
                    result.success(open(call.argument<String>("uri")))
                    return@setMethodCallHandler
                }
                worker.execute {
                    try {
                        val value: Any = when (call.method) {
                            "jpegRgba" -> jpegRgba(
                                call.argument<ByteArray>("rgba")!!,
                                call.argument<Int>("width")!!,
                                call.argument<Int>("height")!!,
                            )
                            "jpeg" -> jpeg(call.argument<ByteArray>("png")!!)
                            "save" -> save(call.argument<ByteArray>("image")!!, call.argument<String>("name")!!)
                            "share" -> share(
                                call.argument<List<String>>("paths")!!,
                                call.argument<String>("text"),
                                call.argument<String>("copiedHint"),
                            )
                            else -> {
                                main.post { result.notImplemented() }
                                return@execute
                            }
                        }
                        main.post { result.success(value) }
                    } catch (e: SecurityException) {
                        main.post { result.error("permission", e.message, null) }
                    } catch (e: Exception) {
                        main.post { result.error("failed", e.message, null) }
                    }
                }
            }
        listenNetwork(flutterEngine)
        listenCameraOrientation(flutterEngine)
    }

    private fun listenCameraOrientation(flutterEngine: FlutterEngine) {
        // CameraX сообщает ориентацию интерфейса, который у нас зафиксирован
        // в портрете. Для фигурки нужен физический поворот телефона.
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, CAMERA_ORIENTATION)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    cameraOrientationListener = object : OrientationEventListener(this@MainActivity) {
                        private var lastTurns: Int? = null

                        override fun onOrientationChanged(orientation: Int) {
                            // Оставляем запас у диагоналей, чтобы угол не дрожал.
                            val turns = when (orientation) {
                                in 0..40, in 320..359 -> 0
                                in 50..130 -> 3
                                in 140..220 -> 2
                                in 230..310 -> 1
                                else -> return
                            }
                            if (turns == lastTurns) return
                            lastTurns = turns
                            events.success(turns)
                        }
                    }.also { it.enable() }
                }

                override fun onCancel(arguments: Any?) {
                    stopCameraOrientation()
                }
            })
    }

    private fun stopCameraOrientation() {
        cameraOrientationListener?.disable()
        cameraOrientationListener = null
    }

    /// Есть ли сеть — для плашек «Нет сети» на карте и в альбоме. Первое
    /// значение уходит сразу при подписке, дальше — перемены сети по умолчанию.
    ///
    /// «Есть» — у сети есть выход в интернет. Проверку Android «интернет правда
    /// отвечает» не ждём: где она не проходит, а страницы открываются, красная
    /// плашка висела бы без причины.
    private fun listenNetwork(flutterEngine: FlutterEngine) {
        val connectivity = getSystemService(ConnectivityManager::class.java)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK)
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var callback: ConnectivityManager.NetworkCallback? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val now = connectivity.getNetworkCapabilities(connectivity.activeNetwork)
                    events.success(now.hasInternet())
                    val watch = object : ConnectivityManager.NetworkCallback() {
                        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
                            main.post { events.success(capabilities.hasInternet()) }
                        }

                        override fun onLost(network: Network) {
                            main.post { events.success(false) }
                        }
                    }
                    connectivity.registerDefaultNetworkCallback(watch)
                    callback = watch
                }

                override fun onCancel(arguments: Any?) {
                    callback?.let { connectivity.unregisterNetworkCallback(it) }
                    callback = null
                }
            })
    }

    private fun NetworkCapabilities?.hasInternet() =
        this?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true

    /// Сырые пиксели RGBA → JPEG. Так снимок не проходит через PNG: его
    /// кодирование во Flutter занимало 600–840 мс из секунды до меню
    /// «поделиться» (замер на телефоне 11.09.2026).
    private fun jpegRgba(rgba: ByteArray, width: Int, height: Int): ByteArray {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
        return compress(bitmap)
    }

    private fun jpeg(png: ByteArray): ByteArray {
        val bitmap = BitmapFactory.decodeByteArray(png, 0, png.size)
            ?: throw IllegalArgumentException("не картинка")
        return compress(bitmap)
    }

    private fun compress(bitmap: Bitmap): ByteArray = ByteArrayOutputStream().use {
        bitmap.compress(Bitmap.CompressFormat.JPEG, 92, it)
        it.toByteArray()
    }

    /// Копия снимка в «Картинки/Городовые». JPEG пишется как есть,
    /// остальное перекодируется.
    private fun save(image: ByteArray, name: String): String {
        val isJpeg = image.size > 2 && image[0] == 0xFF.toByte() && image[1] == 0xD8.toByte()
        val bytes = if (isJpeg) image else jpeg(image)
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$name.jpg")
            put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            // С Android 10 свои файлы в общую галерею пишутся без разрешения.
            values.put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/$ALBUM")
            values.put(MediaStore.Images.Media.IS_PENDING, 1)
            val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("галерея не приняла снимок")
            contentResolver.openOutputStream(uri)!!.use { it.write(bytes) }
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            return uri.toString()
        }
        // Android 8–9: файл в папку, потом запись в галерею. Нужно разрешение.
        if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("нужно разрешение на запись")
        }
        @Suppress("DEPRECATION")
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), ALBUM)
        dir.mkdirs()
        val file = File(dir, "$name.jpg")
        FileOutputStream(file).use { it.write(bytes) }
        @Suppress("DEPRECATION")
        values.put(MediaStore.Images.Media.DATA, file.absolutePath)
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw IllegalStateException("галерея не приняла снимок")
        return uri.toString()
    }

    /// Отправить снимки через системное меню — **отдельной задачей**.
    ///
    /// Не `share_plus`: он запускает меню из нашего окна, и выбранный
    /// мессенджер открывается внутри «Городовых» — в той же задаче, под нашей
    /// карточкой в недавних. Человек начинает писать и теряется, где он
    /// (автор, 11.09.2026). С `FLAG_ACTIVITY_NEW_TASK` мессенджер открывается
    /// своей задачей и своей карточкой, как при отправке из Google Фото.
    /// Известная проблема плагина: fluttercommunity/plus_plugins#2267.
    ///
    /// Снимок копируется в кэш: свои фото лежат вне папок, которые умеет
    /// раздавать `FileProvider`.
    ///
    /// `text` — подпись со ссылками (`PhoneGallery.shareText`). Мессенджеры
    /// ставят её подписью к снимку; кто текст рядом с картинкой не берёт,
    /// отправит одно фото, как раньше.
    ///
    /// Несколько снимков — подпись ещё и в буфер обмена, с тостом `copiedHint`.
    /// Телеграм у `ACTION_SEND_MULTIPLE` читает только картинки, `EXTRA_TEXT`
    /// не смотрит вовсе (`LaunchActivity.handleIntent`, сверено по исходнику
    /// 23.10.2026), и альбом уходил без подписи. Из буфера её вставляют в
    /// поле подписи Телеграма. `EXTRA_TEXT` остаётся — кто его берёт и у
    /// нескольких снимков, тому вставлять не придётся.
    private fun share(paths: List<String>, text: String?, copiedHint: String?): Boolean {
        val dir = File(cacheDir, "share").apply { mkdirs() }
        val uris = ArrayList<Uri>()
        for (path in paths) {
            val source = File(path)
            if (!source.exists()) continue
            val copy = File(dir, source.name)
            source.copyTo(copy, overwrite = true)
            uris.add(FileProvider.getUriForFile(this, "$packageName.photos", copy))
        }
        if (uris.isEmpty()) return false
        val send = if (uris.size == 1) {
            Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0])
        } else {
            Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        }
        send.type = "image/*"
        if (!text.isNullOrEmpty()) send.putExtra(Intent.EXTRA_TEXT, text)
        send.clipData = ClipData.newRawUri(null, uris[0]).apply {
            uris.drop(1).forEach { addItem(ClipData.Item(it)) }
        }
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (uris.size > 1 && !text.isNullOrEmpty()) {
            main.post {
                getSystemService(ClipboardManager::class.java)
                    ?.setPrimaryClip(ClipData.newPlainText("Городовые", text))
                if (!copiedHint.isNullOrEmpty()) {
                    Toast.makeText(this, copiedHint, Toast.LENGTH_LONG).show()
                }
            }
        }
        val chooser = Intent.createChooser(send, null).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        main.post { startActivity(chooser) }
        return true
    }

    /// Открыть снимок в системной галерее, а без снимка — саму галерею.
    private fun open(uri: String?): Boolean {
        val intent = if (uri != null) {
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(Uri.parse(uri), "image/*")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        } else {
            Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_GALLERY)
        }
        return try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    override fun onDestroy() {
        stopCameraOrientation()
        worker.shutdown()
        super.onDestroy()
    }

    companion object {
        const val CHANNEL = "ru.gorodovye.app/gallery"
        const val NETWORK = "ru.gorodovye.app/network"
        const val CAMERA_ORIENTATION = "ru.gorodovye.app/camera_orientation"
        const val ALBUM = "Городовые"
    }
}
