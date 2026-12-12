# 9.16 Android smoke verification

User-reported smoke results for the repository-only milestone at implementation checkpoint `ec8e7cdfb3877b62d07288ca7d247e434554dc4f`. The run covered the existing app and SQLite data. Transaction behaviour was exercised through the host SQLite and authenticated-session suites.

| Case | Check | Device outcome |
|---|---|---|
| TC-01 | APK checksum | Pending / unverified |
| TC-02 | APK installation | PASS |
| TC-03 | Offline startup | PASS |
| TC-04 | Task persistence | PASS |
| TC-05 | Finance account persistence | PASS |
| TC-06 | Category persistence | PASS |
| TC-07 | Force-stop and relaunch | PASS |

**Total 7 · Passed 6 · Failed 0 · Skipped 0 · Pending 1.**

The host-built release APK has SHA-256 `8d83ba23a5bbf7a1a081eb3b4f1e8ab22d9b8c2da84d3d117b754f8c54886788` and a verified v2 signature using the existing Android Debug QA key. These are host results. The checksum of the APK used for the reported device run remains unverified. See the [host release record](DEVELOPMENT_LOG.md#91605--session-integration-and-parent-verification).

The [9.15 Android results](QA_ANDROID_9_15.md#reported-android-results) and the [deferred startup and memory measurements](ROADMAP.md#future-application-performance-audit) retain their existing status.
