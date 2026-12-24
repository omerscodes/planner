# WorkManager (a transitive home_widget/Glance dependency) creates Room's
# generated database via reflection. R8 full mode retained the class but
# removed its no-argument constructor, causing a release-only startup crash.
# Preserve only the reflection entry point; keep normal release optimization.
-keepnames class androidx.work.impl.WorkDatabase
-keep class androidx.work.impl.WorkDatabase_Impl {
    public <init>();
}
