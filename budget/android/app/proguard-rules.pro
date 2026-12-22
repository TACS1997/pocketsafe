# flutter_local_notifications stores scheduled notifications with Gson; R8 strips the generic types it needs
-keepattributes Signature
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class com.dexterous.** { *; }
# PdfBox-Android (statement PDFs): optional JPEG2000 decoder isn't bundled; keep its classes (loaded by name)
-dontwarn com.gemalto.jp2.**
-keep class com.tom_roush.** { *; }
# ML Kit text recognition: only the Latin model is bundled; the other scripts are compileOnly
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
# ML Kit finds its components by name: R8 must not strip them
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_** { *; }
-keep class com.google.android.gms.vision.** { *; }
