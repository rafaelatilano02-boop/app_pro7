plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.quipu.qpos_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.quipu.qpos_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Una variante por dominio. Cada una tiene su propio applicationId y
    // nombre, así se pueden instalar las tres en el mismo celular.
    // Compilar siempre con el BASE_DOMAIN que corresponde, por ejemplo:
    //   flutter build apk --release --flavor erpfcs --dart-define=BASE_DOMAIN=erpfcs.com
    flavorDimensions += "domain"
    productFlavors {
        create("tufact") {
            dimension = "domain"
            applicationIdSuffix = ".tufact"
            manifestPlaceholders["appName"] = "Quipu Tufact"
        }
        create("tufactnet") {
            dimension = "domain"
            applicationIdSuffix = ".tufactnet"
            manifestPlaceholders["appName"] = "Quipu TufactNet"
        }
        create("erpfcs") {
            dimension = "domain"
            applicationIdSuffix = ".erpfcs"
            manifestPlaceholders["appName"] = "Quipu ERPFCS"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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
