plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "dev.local.style_transfer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.local.style_transfer"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // 本机自用打包：仍用 debug 签名。正式发布前要换成 key.properties
            // 注入的独立签名，否则无法平滑升级、也无法上架。
            signingConfig = signingConfigs.getByName("debug")
            // R8 未做验证：开启前需为 tflite_flutter 补 keep 规则并实测推理，
            // 因此当前连资源压缩一起关闭。
            isMinifyEnabled = false
            isShrinkResources = false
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

// 注意：tflite_flutter 0.11.0 的 Java/Kotlin JVM target 不一致问题
// 是通过给 pub-cache 里该插件的 android/build.gradle 打本地补丁解决的
// （详见 docs/05 工具与资源清单）。若执行 flutter pub upgrade/repair，
// 需要重新打补丁。
