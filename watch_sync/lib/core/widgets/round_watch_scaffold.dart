import 'package:flutter/material.dart';

class RoundWatchScaffold extends StatelessWidget {
  const RoundWatchScaffold({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final shortestSide = constraints.maxWidth < constraints.maxHeight
                ? constraints.maxWidth
                : constraints.maxHeight;
            final inset = (shortestSide * 0.15).clamp(12.0, 48.0);
            final minHeight = (constraints.maxHeight - (inset * 2)).clamp(
              0.0,
              double.infinity,
            );

            return Padding(
              padding: EdgeInsets.all(inset),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHeight),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
