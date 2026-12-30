# Ai Enhancer — Safe R8 / ProGuard Rules

# ONNX Runtime native bindings & Java API
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**

# App native Kotlin classes & MethodChannel / ForegroundService
-keep class com.ai.enhancer.** { *; }

# Flutter embedding & plugins
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn com.google.android.play.core.**

# Coroutines & Kotlin metadata
-keepnames class kotlinx.coroutines.internal.MainDispatcherFactory {}
-keepnames class kotlinx.coroutines.CoroutineExceptionHandler {}
-keepclassmembers class kotlinx.coroutines.** { volatile <fields>; }
-dontwarn kotlinx.coroutines.**

# OkHttp (if transitively pulled) & JSON
-dontwarn okhttp3.**
-dontwarn okio.**
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,Exceptions

# AndroidX core / FileProvider / ActivityResult APIs
-keep class androidx.core.content.FileProvider { *; }
-keep class androidx.core.app.ServiceCompat { *; }
-dontwarn androidx.annotation.**
-dontwarn javax.annotation.**
