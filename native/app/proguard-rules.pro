# kotlinx.serialization
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.**
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.cloudmail.app.**$$serializer { *; }
-keepclassmembers class com.cloudmail.app.** {
    *** Companion;
}
-keepclasseswithmembers class com.cloudmail.app.** {
    kotlinx.serialization.KSerializer serializer(...);
}

# OkHttp
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# WebView JS interface（暂未使用，保留以防后续）
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
