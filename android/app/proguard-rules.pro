# Keep rules for R8 (release builds). Flutter adds its own rules for the engine and plugins' registrants.

# Razorpay checkout (official rules: it loads classes and calls callbacks by reflection)
-keepattributes *Annotation*
-dontwarn com.razorpay.**
-keep class com.razorpay.** { *; }
-optimizations !method/inlining/
-keepclasseswithmembers class * {
  public void onPayment*(...);
}
-keepattributes JavascriptInterface
-keepclassmembers class * {
  @android.webkit.JavascriptInterface <methods>;
}

# flutter_local_notifications: scheduled notifications are stored with Gson and restored by reflection
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

# Our own Kotlin code: the PDF FileProvider is named in AndroidManifest.xml
-keep class com.example.dairy.** { *; }

# Play Core classes referenced by Flutter's deferred components (not used by this app)
-dontwarn com.google.android.play.core.**

# Google sign-in (Credential Manager): the Play Services provider is loaded by reflection
-if class androidx.credentials.CredentialManager
-keep class androidx.credentials.playservices.** {
  *;
}
