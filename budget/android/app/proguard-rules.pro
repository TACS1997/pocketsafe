# flutter_local_notifications stores scheduled notifications with Gson; R8 strips the generic types it needs
-keepattributes Signature
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class com.dexterous.** { *; }
# PdfBox-Android (statement PDFs): optional JPEG2000 decoder isn't bundled; keep its classes (loaded by name)
-dontwarn com.gemalto.jp2.**
-keep class com.tom_roush.** { *; }
