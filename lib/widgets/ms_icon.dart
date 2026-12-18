import 'package:material_ui/material_ui.dart';

/// Material Symbols Outlined glyphs used by the Veloce Carbon design.
///
/// The font is bundled in `assets/fonts/MaterialSymbolsOutlined-*.ttf` as
/// static instances (wght 400/500/600). The glyphs are addressed through the
/// Private Use Area in the same order as [names] — the font subset is generated
/// with that exact mapping — if you add a name, regenerate the subset (see
/// `tool/build_icon_font.py`).
class Ms {
  static const String fontFamily = 'MaterialSymbolsOutlined';

  static const int _base = 0xE000;
  static const List<String> names = [
    'power_settings_new', // 0
    'settings',
    'tune',
    'dns',
    'shield',
    'alt_route',
    'bolt',
    'public',
    'close',
    'arrow_back',
    'arrow_forward',
    'chevron_right',
    'chevron_left',
    'expand_more',
    'expand_less',
    'star',
    'speed',
    'delete',
    'add',
    'search',
    'dark_mode',
    'light_mode',
    'arrow_downward',
    'arrow_upward',
    'east',
    'lan',
    'wifi_tethering',
    'android',
    'download',
    'picture_as_pdf',
    'content_paste',
    'refresh',
    'cloud_off',
    'info',
    'open_in_new',
    'system_update_alt',
    'check_circle',
    'language',
    'call_split',
    'flash_on',
    'wifi',
    'power',
    'check',
    'link',
    'electric_bolt',
    'content_copy',
    'error',
    'public_off',
    'keyboard_arrow_down',
    'keyboard_arrow_up',
    'close_small',
  ];


  static const IconData powerSettingsNew = IconData(_base + 0, fontFamily: fontFamily);
  static const IconData settings = IconData(_base + 1, fontFamily: fontFamily);
  static const IconData tune = IconData(_base + 2, fontFamily: fontFamily);
  static const IconData dns = IconData(_base + 3, fontFamily: fontFamily);
  static const IconData shield = IconData(_base + 4, fontFamily: fontFamily);
  static const IconData altRoute = IconData(_base + 5, fontFamily: fontFamily);
  static const IconData bolt = IconData(_base + 6, fontFamily: fontFamily);
  static const IconData public = IconData(_base + 7, fontFamily: fontFamily);
  static const IconData close = IconData(_base + 8, fontFamily: fontFamily);
  static const IconData arrowBack = IconData(_base + 9, fontFamily: fontFamily);
  static const IconData arrowForward = IconData(_base + 10, fontFamily: fontFamily);
  static const IconData chevronRight = IconData(_base + 11, fontFamily: fontFamily);
  static const IconData chevronLeft = IconData(_base + 12, fontFamily: fontFamily);
  static const IconData expandMore = IconData(_base + 13, fontFamily: fontFamily);
  static const IconData expandLess = IconData(_base + 14, fontFamily: fontFamily);
  static const IconData star = IconData(_base + 15, fontFamily: fontFamily);
  static const IconData speed = IconData(_base + 16, fontFamily: fontFamily);
  static const IconData delete = IconData(_base + 17, fontFamily: fontFamily);
  static const IconData add = IconData(_base + 18, fontFamily: fontFamily);
  static const IconData search = IconData(_base + 19, fontFamily: fontFamily);
  static const IconData darkMode = IconData(_base + 20, fontFamily: fontFamily);
  static const IconData lightMode = IconData(_base + 21, fontFamily: fontFamily);
  static const IconData arrowDownward = IconData(_base + 22, fontFamily: fontFamily);
  static const IconData arrowUpward = IconData(_base + 23, fontFamily: fontFamily);
  static const IconData east = IconData(_base + 24, fontFamily: fontFamily);
  static const IconData lan = IconData(_base + 25, fontFamily: fontFamily);
  static const IconData wifiTethering = IconData(_base + 26, fontFamily: fontFamily);
  static const IconData android = IconData(_base + 27, fontFamily: fontFamily);
  static const IconData download = IconData(_base + 28, fontFamily: fontFamily);
  static const IconData pictureAsPdf = IconData(_base + 29, fontFamily: fontFamily);
  static const IconData contentPaste = IconData(_base + 30, fontFamily: fontFamily);
  static const IconData refresh = IconData(_base + 31, fontFamily: fontFamily);
  static const IconData cloudOff = IconData(_base + 32, fontFamily: fontFamily);
  static const IconData info = IconData(_base + 33, fontFamily: fontFamily);
  static const IconData openInNew = IconData(_base + 34, fontFamily: fontFamily);
  static const IconData systemUpdateAlt = IconData(_base + 35, fontFamily: fontFamily);
  static const IconData checkCircle = IconData(_base + 36, fontFamily: fontFamily);
  static const IconData language = IconData(_base + 37, fontFamily: fontFamily);
  static const IconData callSplit = IconData(_base + 38, fontFamily: fontFamily);
  static const IconData flashOn = IconData(_base + 39, fontFamily: fontFamily);
  static const IconData wifi = IconData(_base + 40, fontFamily: fontFamily);
  static const IconData power = IconData(_base + 41, fontFamily: fontFamily);
  static const IconData check = IconData(_base + 42, fontFamily: fontFamily);
  static const IconData link = IconData(_base + 43, fontFamily: fontFamily);
  static const IconData electricBolt = IconData(_base + 44, fontFamily: fontFamily);
  static const IconData contentCopy = IconData(_base + 45, fontFamily: fontFamily);
  static const IconData error = IconData(_base + 46, fontFamily: fontFamily);
  static const IconData publicOff = IconData(_base + 47, fontFamily: fontFamily);
  static const IconData keyboardArrowDown = IconData(_base + 48, fontFamily: fontFamily);
  static const IconData keyboardArrowUp = IconData(_base + 49, fontFamily: fontFamily);
  static const IconData closeSmall = IconData(_base + 50, fontFamily: fontFamily);
}

/// Base text style for the bundled Material Symbols font.
TextStyle msStyle({double? size, Color? color, double weight = 400}) {
  return TextStyle(
    fontFamily: Ms.fontFamily,
    fontSize: size,
    color: color,
    fontWeight: weight >= 600
        ? FontWeight.w600
        : weight >= 500
            ? FontWeight.w500
            : FontWeight.w400,
    height: 1,
  );
}

/// A Material Symbol rendered from the bundled outlined font as a single
/// Private-Use-Area glyph. Widget tests find icons with
/// `find.byWidgetPredicate((w) => w is MsIcon && w.data == Ms.dns)`.
class MsIcon extends StatelessWidget {
  final IconData data;
  final double size;
  final Color? color;

  /// Kept for API parity with the design (`'FILL' 1` in the sticker sheet); the
  /// bundled font subset ships the outlined style only.
  final bool fill;

  const MsIcon(this.data, {super.key, this.size = 20, this.color, this.fill = false});

  IconData get icon => data;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? const Color(0xFFE3E2E4);
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          String.fromCharCode(data.codePoint),
          style: msStyle(size: size, color: c),
          textDirection: TextDirection.ltr,
          softWrap: false,
          overflow: TextOverflow.clip,
        ),
      ),
    );
  }
}
