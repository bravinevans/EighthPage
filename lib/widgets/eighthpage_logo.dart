import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class EighthPageLogo extends StatelessWidget {
  const EighthPageLogo({
    super.key,
    this.size = 32,
    this.showTile = true,
  });

  final double size;
  final bool showTile;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular((size * 0.22).clamp(3.0, 10.0));
    final image = ClipRRect(
      borderRadius: radius,
      child: Image.asset(
        'assets/images/eighthpage_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      ),
    );

    if (!showTile) return image;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1B1D),
        borderRadius: radius,
        border: Border.all(color: EighthPageColors.border, width: 1),
      ),
      child: image,
    );
  }
}
