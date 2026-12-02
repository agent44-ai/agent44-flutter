import 'material.dart';

/// [child] with [data] as its whole theme, cut off from the app's.
///
/// [Theme] alone replaces the app's [ThemeData], but an app can also theme
/// components with widgets above its navigator (a `ListTileTheme` or `FilledButtonTheme`
/// in `MaterialApp.builder`, say), which win over any [ThemeData]. Those are reset here
/// to [data]'s, and the default text style to [data]'s body text.
class SdkTheme extends StatelessWidget {
  const SdkTheme({super.key, required this.data, required this.child});

  final ThemeData data;
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: data,
    child: ListTileTheme(
      data: data.listTileTheme,
      child: IconButtonTheme(
        data: data.iconButtonTheme,
        child: TextButtonTheme(
          data: data.textButtonTheme,
          child: FilledButtonTheme(
            data: data.filledButtonTheme,
            child: ElevatedButtonTheme(
              data: data.elevatedButtonTheme,
              child: OutlinedButtonTheme(
                data: data.outlinedButtonTheme,
                child: BadgeTheme(
                  data: data.badgeTheme,
                  child: ChipTheme(
                    data: data.chipTheme,
                    child: DividerTheme(
                      data: data.dividerTheme,
                      child: TooltipTheme(
                        data: data.tooltipTheme,
                        child: ProgressIndicatorTheme(
                          data: data.progressIndicatorTheme,
                          child: ScrollbarTheme(
                            data: data.scrollbarTheme,
                            child: TextSelectionTheme(
                              data: data.textSelectionTheme,
                              // Theme.of gives the text theme with its sizes for the locale.
                              child: Builder(
                                builder: (context) => DefaultTextStyle(style: Theme.of(context).textTheme.bodyMedium!, child: child),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
