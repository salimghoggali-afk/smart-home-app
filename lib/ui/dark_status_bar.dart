import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// v1.10: in the light theme, paints a dark band behind the phone's status
/// bar (time, battery, network) and asks Android for white status icons, so
/// they stay readable on the light screens. The dark theme is left as it is.
///
/// The band is drawn above every screen (menus, sheets and dialogs included),
/// so its white-icon style is the one Android uses, whatever the screen's own
/// app bar asks for.
class DarkStatusBar extends StatelessWidget {
  const DarkStatusBar({super.key, required this.child});

  final Widget child;

  static const _lightIcons = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light, // Android: white icons
    statusBarBrightness: Brightness.dark, // iOS: white icons
  );

  @override
  Widget build(BuildContext context) {
    if (Theme.of(context).brightness != Brightness.light) return child;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: top,
          child: const AnnotatedRegion<SystemUiOverlayStyle>(
            value: _lightIcons,
            child: IgnorePointer(
              child: ColoredBox(color: AppColors.night),
            ),
          ),
        ),
      ],
    );
  }
}
