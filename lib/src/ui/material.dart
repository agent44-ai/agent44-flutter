// Material moved to package:material_ui in Flutter 3.47, and `flutter create` uses it
// since 3.50. The SDK keeps importing package:flutter/material.dart, through this one
// file, for as long as it supports Flutter versions before 3.47 (material_ui needs
// 3.47 and changes the public types: ThemeData, FloatingActionButtonLocation).
//
// Apps built on material_ui work too: their Theme, MaterialLocalizations and Material
// are other types, which these widgets don't see, so MaterialFallback
// (material_fallback.dart) adds what they need, and the theme reads the platform's
// brightness (Agent44Theme.resolve). test_material_ui/ checks it.
//
// .github/workflows/flutter-channels.yml runs the SDK weekly on Flutter's beta and master
// channels: when it fails here, Flutter is about to remove this export, and the SDK
// must move to material_ui before that reaches stable.
// ignore: deprecated_member_use
export 'package:flutter/material.dart';
