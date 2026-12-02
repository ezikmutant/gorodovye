allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Догнать плагины до той же версии Android API, что и приложение.
//
// Зачем. `yandex_maps_mapkit` собран под API 35, а `flutter_plugin_android_lifecycle`
// требует от всех, кто рядом, минимум 36 — сборка встаёт с требованием
// поднять `compileSdk`. Свой `build.gradle` у чужого плагина мы править
// не можем: он лежит в кэше пакетов и перезаписывается при каждой установке.
// Поэтому поднимаем здесь, снаружи, всем библиотечным модулям разом.
//
// `compileSdk` — это только «какими API можно пользоваться при сборке».
// Ни `minSdk`, ни `targetSdk` он не трогает: список поддержанных телефонов
// и поведение в системе от него не зависят.
//
// **Порядок блоков важен.** Свой `compileSdk` плагин выставляет внутри
// собственного `android { }`, то есть при чтении модуля, — значит
// поправить его можно только в `afterEvaluate`. А записаться туда надо
// **до** соседнего `evaluationDependsOn(":app")`: тот читает модули
// немедленно, и после него Gradle отказывается принимать `afterEvaluate`
// вовсе — «project is already evaluated».
subprojects {
    afterEvaluate {
        val ext = project.extensions.findByName("android")
        if (ext is com.android.build.gradle.LibraryExtension &&
            ext.compileSdk != null && ext.compileSdk!! < 37) {
            ext.compileSdk = 37
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

// Догнать плагины до той же версии Android API, что и приложение.
//
// Зачем. `yandex_maps_mapkit` собран под API 35, а `flutter_plugin_android_lifecycle`
// требует от всех, кто рядом, минимум 36 — сборка встаёт с требованием
// поднять `compileSdk`. Своего `build.gradle` у чужого плагина мы править
// не можем: он лежит в кэше пакетов и перезаписывается при каждой установке.
// Поэтому поднимаем здесь, снаружи, всем библиотечным модулям разом.
//
// `compileSdk` — это только «какими API можно пользоваться при сборке».
// Ни `minSdk`, ни `targetSdk` он не трогает, то есть на список поддержанных
// телефонов и на поведение в системе не влияет.
tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
