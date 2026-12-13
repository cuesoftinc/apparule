/// The one instant of the sample world: Saturday 5 Dec 2026, 09:41 Lagos
/// (the Figma status bar says 9:41). Every date in the module is an offset
/// from it; nothing is later than it except events, campaign end dates and
/// scheduled items. The fakes read `clockProvider`, goldens pin this value.
final DateTime sampleNow = DateTime(2026, 12, 5, 9, 41);

/// [sampleNow] minus [duration].
DateTime sampleAgo(Duration duration) => sampleNow.subtract(duration);

/// [sampleNow] plus [duration].
DateTime sampleIn(Duration duration) => sampleNow.add(duration);
