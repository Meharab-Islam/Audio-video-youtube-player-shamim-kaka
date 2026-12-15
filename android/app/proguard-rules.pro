# NewPipe extractor (YouTube) and its dependencies.
-dontwarn java.beans.BeanDescriptor
-dontwarn java.beans.BeanInfo
-dontwarn java.beans.IntrospectionException
-dontwarn java.beans.Introspector
-dontwarn java.beans.PropertyDescriptor
-dontwarn javax.script.**
-dontwarn jdk.dynalink.**
-keep class org.schabi.newpipe.extractor.** { *; }
-keep class org.mozilla.javascript.** { *; }
-keep class org.mozilla.classfile.** { *; }
-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod
-dontwarn org.mozilla.javascript.tools.**

# media_kit / libmpv call these Java classes by name through JNI (opening
# local files, content:// URIs, global refs). Renaming or removing them
# breaks local audio and video playback.
-keep class com.alexmercerind.** { *; }
-keep class com.ryanheise.** { *; }
-keep class com.alexmercerind.mediakitandroidhelper.** { *; }
-keepclasseswithmembernames class * { native <methods>; }
# JNI helper used by the media_kit / jni packages.
-keep class com.github.dart_lang.jni.** { *; }
-keep class org.jni.** { *; }
