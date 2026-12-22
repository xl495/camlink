import 'package:material_ui/material_ui.dart';

import '../../models/protocol_message.dart';

/// Floating high-contrast direction prompt capsule displayed prominently on the
/// Host phone's viewfinder when the Viewer sends a framing instruction (e.g.,
/// "⬇️ 蹲低一点仰拍", "⬅️ 往左移一点").
class NudgeBanner extends StatelessWidget {
  const NudgeBanner({
    super.key,
    required this.nudge,
  });

  final DirectionNudge? nudge;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      transitionBuilder: (Widget child, Animation<double> anim) {
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1.0).animate(anim),
            child: child,
          ),
        );
      },
      child: nudge == null
          ? const SizedBox.shrink()
          : Container(
              key: ValueKey<String>(nudge!.name),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFD60A),
                borderRadius: BorderRadius.circular(28),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.assistant_navigation,
                    color: Colors.black,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    nudge!.label,
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
