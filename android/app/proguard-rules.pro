# Flutter & App Entrypoint
-keep class com.notegenius.note_genius_ai.MainActivity { *; }

# RevenueCat Purchases SDK
-keep class com.revenuecat.** { *; }
-dontwarn com.revenuecat.**

# Google Sign-In, Credential Manager & Play Services
-keep class com.google.android.gms.** { *; }
-keep class androidx.credentials.** { *; }
-keep class com.google.android.libraries.identity.** { *; }
-dontwarn com.google.errorprone.annotations.**

# Foreground Task Service
-keep class com.pravera.flutter_foreground_task.** { *; }

# Audio Playback (just_audio / Media3 / ExoPlayer)
-keep class com.ryanheise.just_audio.** { *; }
-keep class androidx.media3.** { *; }
-dontwarn androidx.media3.**

# Audio Recording (record)
-keep class com.llfbandit.record.** { *; }

# Secure Storage & AndroidX Security Crypto
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class androidx.security.crypto.** { *; }
-keep class com.google.crypto.tink.** { *; }
-dontwarn com.google.crypto.tink.**
