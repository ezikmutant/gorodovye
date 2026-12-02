import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ru.gorodovye.app"
    // 37, а не флаттеровские 36: `permission_handler_android` 14 требует
    // собирать с API 37. Это только «какими API можно пользоваться при
    // сборке» — на то, какие телефоны поддержаны, влияет `minSdk`, а он 26.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ru.gorodovye.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // Android 8.0 и выше, а не флаттеровский минимум.
        //
        // Планку поднял MapKit: ниже 26 он не собирается. Цена решения —
        // телефоны на Android 5–7 останутся без приложения; это модели
        // 2014–2017 годов, и живой доли у них почти нет. Выбора всё равно
        // не было: без карты продукт не существует.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Ключ загрузки Google Play лежит в `_private!` (02.10.2026) и в проект
    // не попадает никогда. Включается только для сборки в магазин —
    // `app/tool/build.sh --store` ставит GORODOVYE_STORE_SIGNING=1.
    //
    // Почему не всегда: на телефоне на столе стоит сборка с отладочной
    // подписью. Поставить поверх неё сборку с другим ключом Android
    // не даст, а удалить приложение — значит стереть находки.
    //
    // 23.10.2026 на телефоне на столе (S25 Ultra) уже стоит версия из
    // RuStore — с ключом магазина. Тестовую сборку на него ставить так:
    // `GORODOVYE_STORE_SIGNING=1 app/tool/build.sh --stand`. Отладочная
    // подпись поверх не встанет. Проверить ключ на телефоне:
    // `apksigner verify --print-certs` по снятому `adb pull` APK.
    val storeKey = rootProject.file("../../_private!/android-upload.properties")
    val storeSigning = System.getenv("GORODOVYE_STORE_SIGNING") == "1"
    if (storeSigning) {
        check(storeKey.exists()) { "Нет _private!/android-upload.properties — ключа магазина" }
        val props = Properties().apply { load(FileInputStream(storeKey)) }
        signingConfigs {
            create("store") {
                keyAlias = props.getProperty("keyAlias")
                keyPassword = props.getProperty("keyPassword")
                storeFile = File(storeKey.parentFile, props.getProperty("storeFile"))
                storePassword = props.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (storeSigning) "store" else "debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Модули AppMetrica, которые считают доход от рекламных сетей, — вон из сборки
// (04.10.2026). AppMetrica 8.5 тянет их сама, рекламы в «Городовых» нет, и они
// бездействуют. Но модуль AdMob ссылается на классы Google Mobile Ads, сканер
// RuStore находит эти ссылки и пишет в карточке «рекламная интеграция AdMob» —
// удалить её в консоли нельзя. Общий `analytics-ad-revenue` оставлен: на него
// ссылается ядро AppMetrica.
configurations.all {
    listOf(
        "analytics-ad-revenue-admob-v23",
        "analytics-ad-revenue-applovin-v12",
        "analytics-ad-revenue-applovin-v12-auto",
        "analytics-ad-revenue-fyber-v3",
        "analytics-ad-revenue-ironsource-v7",
        "analytics-ad-revenue-ironsource-v9",
    ).forEach { exclude(group = "io.appmetrica.analytics", module = it) }
}
