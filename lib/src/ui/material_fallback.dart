import 'package:flutter/foundation.dart' show SynchronousFuture;

import 'material.dart';

/// Whether [context] has `package:flutter/material`'s [MaterialLocalizations]: true
/// under its `MaterialApp`, false under `package:material_ui`'s (whose types are its
/// own), a `CupertinoApp` or a `WidgetsApp`.
bool hasMaterialLocalizations(BuildContext context) => Localizations.of<MaterialLocalizations>(context, MaterialLocalizations) != null;

/// Gives [child] what the SDK's `package:flutter/material` widgets need from above when
/// the app doesn't provide it: an app built on `package:material_ui` has its own
/// `MaterialLocalizations`, `ScaffoldMessenger` and `Material`, which these widgets
/// don't see ("No MaterialLocalizations found").
///
/// Under `package:flutter/material`'s `MaterialApp` it returns [child] as it is. Otherwise
/// it adds US English [MaterialLocalizations], in the app's locale and text direction,
/// and with [material] a [ScaffoldMessenger] (when there's none) and a transparent
/// [Material] for ink effects.
///
/// Routes and overlays are built under the app's navigator, outside it, so each one the
/// SDK opens brings its own: `Agent44Scope.wrap`, [showSdkDialog],
/// [showSdkModalBottomSheet] and the text fields' context menus.
class MaterialFallback extends StatelessWidget {
  const MaterialFallback({super.key, this.material = false, required this.child});

  /// Also add a [ScaffoldMessenger] and a transparent [Material], for SDK screens and
  /// for SDK widgets placed in the app's own tree.
  final bool material;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (hasMaterialLocalizations(context)) return child;
    var result = child;
    if (material) {
      result = Material(type: MaterialType.transparency, child: result);
      if (ScaffoldMessenger.maybeOf(context) == null) result = ScaffoldMessenger(child: result);
    }
    // Localizations sets the text direction from the locale: keep the app's own.
    final direction = Directionality.maybeOf(context);
    if (direction != null) result = Directionality(textDirection: direction, child: result);
    return Localizations.override(context: context, delegates: const [_FallbackMaterialLocalizationsDelegate()], child: result);
  }
}

/// [DefaultMaterialLocalizations] for every locale ([DefaultMaterialLocalizations.delegate]
/// only loads for English, so a French app would still have none).
class _FallbackMaterialLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _FallbackMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) => SynchronousFuture<MaterialLocalizations>(const DefaultMaterialLocalizations());

  @override
  bool shouldReload(_FallbackMaterialLocalizationsDelegate old) => false;
}

/// The [MaterialLocalizations] at [context], else US English.
MaterialLocalizations materialLocalizationsOf(BuildContext context) =>
    Localizations.of<MaterialLocalizations>(context, MaterialLocalizations) ?? const DefaultMaterialLocalizations();

/// [showDialog], from a context that may have no [MaterialLocalizations] (the app's
/// navigator, in an app built on `package:material_ui`). [builder]'s widget must bring
/// its own (wrap it with `Agent44Scope.wrap`).
Future<T?> showSdkDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
}) {
  if (hasMaterialLocalizations(context)) {
    return showDialog<T>(context: context, barrierDismissible: barrierDismissible, barrierColor: barrierColor, builder: builder);
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  return navigator.push<T>(
    DialogRoute<T>(
      context: context,
      builder: builder,
      barrierColor: barrierColor ?? DialogTheme.of(context).barrierColor ?? Theme.of(context).dialogTheme.barrierColor ?? Colors.black54,
      barrierDismissible: barrierDismissible,
      barrierLabel: materialLocalizationsOf(context).modalBarrierDismissLabel,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
    ),
  );
}

/// [showModalBottomSheet], from a context whose navigator may have no
/// [MaterialLocalizations] (an app built on `package:material_ui`): the sheet's own
/// frame (its drag handle and labels) needs them as well as [builder]'s widget.
Future<T?> showSdkModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  Color? backgroundColor,
  double? elevation,
  BoxConstraints? constraints,
  Color? barrierColor,
}) {
  final navigator = Navigator.of(context);
  if (hasMaterialLocalizations(navigator.context)) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      backgroundColor: backgroundColor,
      elevation: elevation,
      constraints: constraints,
      barrierColor: barrierColor,
    );
  }
  final localizations = materialLocalizationsOf(context);
  return navigator.push<T>(
    _FallbackBottomSheetRoute<T>(
      builder: builder,
      capturedThemes: InheritedTheme.capture(from: context, to: navigator.context),
      isScrollControlled: isScrollControlled,
      barrierLabel: localizations.scrimLabel,
      barrierOnTapHint: localizations.scrimOnTapHint(localizations.bottomSheetLabel),
      modalBarrierColor: barrierColor ?? Theme.of(context).bottomSheetTheme.modalBarrierColor,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      useSafeArea: useSafeArea,
      backgroundColor: backgroundColor,
      elevation: elevation,
      constraints: constraints,
    ),
  );
}

/// The text fields' context menu (Copy, Paste…): the framework's default, with
/// [MaterialFallback], because it's built in the app's root overlay.
Widget sdkTextFieldContextMenu(BuildContext context, EditableTextState state) => MaterialFallback(
  child: SystemContextMenu.isSupportedByField(state)
      ? SystemContextMenu.editableText(editableTextState: state)
      : AdaptiveTextSelectionToolbar.editableText(editableTextState: state),
);

/// [SelectableText]'s context menu, as [sdkTextFieldContextMenu].
Widget sdkSelectableTextContextMenu(BuildContext context, EditableTextState state) =>
    MaterialFallback(child: AdaptiveTextSelectionToolbar.editableText(editableTextState: state));

/// [SelectionArea]'s context menu, as [sdkTextFieldContextMenu].
Widget sdkSelectionAreaContextMenu(BuildContext context, SelectableRegionState state) =>
    MaterialFallback(child: AdaptiveTextSelectionToolbar.selectableRegion(selectableRegionState: state));

class _FallbackBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _FallbackBottomSheetRoute({
    required super.builder,
    super.capturedThemes,
    required super.isScrollControlled,
    super.barrierLabel,
    super.barrierOnTapHint,
    super.modalBarrierColor,
    super.isDismissible,
    super.enableDrag,
    super.showDragHandle,
    super.useSafeArea,
    super.backgroundColor,
    super.elevation,
    super.constraints,
  });

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) =>
      MaterialFallback(child: super.buildPage(context, animation, secondaryAnimation));
}
