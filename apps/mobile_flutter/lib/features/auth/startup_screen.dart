import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';

const startupTransitionDuration = Duration(milliseconds: 450);

/// Marks the first workspace navigation so ordinary pages keep their transitions.
const startupHandoff = 'bluetrace-startup-handoff';

Widget buildStartupTransition(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) => AnimatedBuilder(
  animation: animation,
  child: FadeTransition(
    key: const ValueKey('startup-destination-fade'),
    opacity: animation.drive(CurveTween(curve: Curves.easeInOut)),
    child: child,
  ),
  builder: (context, page) => Stack(
    fit: StackFit.expand,
    children: [
      Visibility(
        visible: !animation.isCompleted,
        child: const IgnorePointer(
          child: ExcludeSemantics(child: BlueTraceStartupScreen()),
        ),
      ),
      page!,
    ],
  ),
);

class BlueTraceStartupScreen extends StatelessWidget {
  const BlueTraceStartupScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: AquaColors.brand,
          systemNavigationBarIconBrightness: Brightness.light,
          systemNavigationBarDividerColor: AquaColors.brand,
        ),
        child: Scaffold(
          key: ValueKey('bluetrace-startup'),
          backgroundColor: AquaColors.brand,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: 28, vertical: 32),
                child: Text(
                  'Blue Trace',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w400,
                    height: 1.3,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
