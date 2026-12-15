import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class WgaPageBreakMarker extends StatelessWidget {
  const WgaPageBreakMarker({
    super.key,
    required this.nextPageNumber,
    required this.zoom,
    required this.nightPaperMode,
    this.nextPageLabel,
    this.revisionBanner,
    this.continuedCharacter,
  });

  final int nextPageNumber;
  final double zoom;
  final bool nightPaperMode;
  final String? nextPageLabel;
  final String? revisionBanner;
  final String? continuedCharacter;

  @override
  Widget build(BuildContext context) {
    final paperColor = nightPaperMode
        ? EighthPageColors.paperNight
        : EighthPageColors.paperLight;
    final textStyle = EighthPageTheme.screenplayTextStyle(
      nightMode: nightPaperMode,
      zoom: zoom,
    );
    final label = (nextPageLabel != null && nextPageLabel!.isNotEmpty)
        ? nextPageLabel!
        : '$nextPageNumber';
    final headerText = (revisionBanner != null && revisionBanner!.isNotEmpty)
        ? '$revisionBanner   $label.'
        : '$label.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (continuedCharacter != null)
          Padding(
            padding: EdgeInsets.only(top: 12.0 * zoom, bottom: 12.0 * zoom),
            child: Center(
              child: Text('(MORE)', style: textStyle),
            ),
          ),
        SizedBox(height: 60.0 * zoom),
        Container(
          height: 24.0 * zoom,
          decoration: const BoxDecoration(
            color: EighthPageColors.deskVoid,
            border: Border.symmetric(
              horizontal: BorderSide(color: EighthPageColors.border, width: 1),
            ),
          ),
        ),
        Container(
          color: paperColor,
          padding: EdgeInsets.only(
            top: 36.0 * zoom,
            right: 72.0 * zoom,
            bottom: 24.0 * zoom,
          ),
          alignment: Alignment.centerRight,
          child: Text(headerText, style: textStyle),
        ),
        if (continuedCharacter != null)
          Padding(
            padding: EdgeInsets.only(left: 266.4 * zoom, bottom: 6.0 * zoom),
            child: Text('$continuedCharacter (CONT\'D)', style: textStyle),
          ),
      ],
    );
  }
}
