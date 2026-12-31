# Preserve Locked In native Android entrypoints, MethodChannels, Accessibility, Device Admin, VPN, and Watchdog
-keep class com.dayaura.lock.** { *; }

# Preserve Shizuku AIDL / binder / provider classes for wireless Device Owner setup
-keep class rikka.shizuku.** { *; }
-keep class moe.shizuku.** { *; }
-keep class org.conscrypt.** { *; }
-keep class io.github.muntashirakon.adb.** { *; }
-keep interface * extends android.os.IInterface { *; }

# Preserve Flutter embedding and plugin registries
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.embedding.** { *; }

# Preserve Dart JNI bridge classes
-keep class com.github.dart_lang.jni.** { *; }
-keep class org.jni_zero.** { *; }

-keepattributes *Annotation*
-keepattributes Signature,InnerClasses,EnclosingMethod
-dontwarn javax.annotation.**
-dontwarn org.jni_zero.**
-dontwarn com.google.android.play.core.**
-dontwarn com.android.org.conscrypt.**
-dontwarn org.apache.harmony.xnet.provider.jsse.**
-dontwarn org.conscrypt.**
