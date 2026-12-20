# PdfBox-Android loads its fonts/glyph lists by name and touches optional JPEG2000 classes.
-keep class com.tom_roush.** { *; }
-dontwarn com.gemalto.jp2.**
