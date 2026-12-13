/// The app's provider retry policy: none. A failed load shows its designed
/// error or not-found state at once, and the screen's own Retry button asks
/// again; Riverpod's default of ten backed-off retries would hold a skeleton
/// on screen for about half a minute before any state appeared.
Duration? appProviderRetry(int retryCount, Object error) => null;
