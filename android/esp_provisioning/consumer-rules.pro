# EventBus finds @Subscribe methods by reflection.
-keepattributes *Annotation*
-keepclassmembers class * {
    @org.greenrobot.eventbus.Subscribe <methods>;
}
-keep enum org.greenrobot.eventbus.ThreadMode { *; }
# Protobuf lite messages use reflection on their fields.
-keep class * extends com.google.protobuf.GeneratedMessageLite { *; }
-keep class com.espressif.provisioning.** { *; }
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
