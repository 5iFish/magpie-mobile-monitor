# WorkManager creates the Room database behind its queue by reflection while
# the process starts. Room's own rule keeps the generated class name, but R8
# still removes the constructor nothing calls, and the app then dies before
# its first frame with NoSuchMethodException on WorkDatabase_Impl.<init>.
-keep class * extends androidx.room.RoomDatabase { <init>(...); }
-keep class * extends android.appwidget.AppWidgetProvider { <init>(); }
-keep class * extends android.app.Service { <init>(); }
