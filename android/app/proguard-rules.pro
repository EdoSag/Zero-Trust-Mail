# Release builds are shrunk by R8. These classes are made by name at run
# time, so R8 can't see that they are used.

# WorkManager (the new-mail check) opens its own Room database when the app
# starts. Room builds WorkDatabase_Impl by reflection; without its
# constructor every launch crashed before the first screen (0.9.0).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }

# WorkManager makes each worker from its class name.
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
