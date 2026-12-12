// Light or dark look: the person's choice, kept on this phone. "Follow the
// phone" uses the phone's own setting and changes with it.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui.dart';

const _key = 'look_v1';
const lookLabels = {'system': 'ตามเครื่อง', 'light': 'สว่าง', 'dark': 'มืด'};

class Looks extends ChangeNotifier with WidgetsBindingObserver {
  Looks._();
  static final instance = Looks._();

  /// system, light or dark.
  String choice = 'system';

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      choice = prefs.getString(_key) ?? 'system';
    } catch (_) {}
    WidgetsBinding.instance.addObserver(this);
    _apply();
  }

  Future<void> choose(String c) async {
    choice = c;
    _apply();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, c);
    } catch (_) {}
  }

  @override
  void didChangePlatformBrightness() {
    if (choice != 'system') return;
    _apply();
    notifyListeners();
  }

  void _apply() {
    final dark = choice == 'dark' ||
        (choice == 'system' &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark);
    pal = dark ? Palette.dark : Palette.light;
    final icons = dark ? Brightness.light : Brightness.dark;
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: paper,
        statusBarIconBrightness: icons,
        systemNavigationBarColor: paper,
        systemNavigationBarIconBrightness: icons,
      ),
    );
  }
}

/// Redraws every screen with the new colours. Screens read the colours
/// while drawing, so each one is asked to draw again; nothing they hold is lost.
void redrawAll(BuildContext context) {
  void visit(Element e) {
    e.markNeedsBuild();
    e.visitChildren(visit);
  }

  (context as Element).visitChildren(visit);
}
