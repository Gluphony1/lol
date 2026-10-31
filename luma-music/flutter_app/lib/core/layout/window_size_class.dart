enum WindowSizeClass { compact, medium, expanded, large, extraLarge }

WindowSizeClass windowSizeClassFor(double width) => switch (width) {
  < 600 => WindowSizeClass.compact,
  < 840 => WindowSizeClass.medium,
  < 1200 => WindowSizeClass.expanded,
  < 1600 => WindowSizeClass.large,
  _ => WindowSizeClass.extraLarge,
};

extension WindowSizeClassLayout on WindowSizeClass {
  bool get isCompact => this == WindowSizeClass.compact;

  bool get isLarge => index >= WindowSizeClass.large.index;

  bool get canShowTwoPanes => index >= WindowSizeClass.expanded.index;
}
