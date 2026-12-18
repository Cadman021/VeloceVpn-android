import 'package:material_ui/material_ui.dart';

/// A bundled, network-free country flag.
///
/// Flags are rendered as Unicode regional-indicator emoji. This avoids a
/// request to a third-party CDN for every row in the server list (privacy,
/// startup latency and reliability on filtered networks).
///
/// Veloce Carbon presents flags as 36×24 (3:2) chips with an 8px radius and a
/// hairline border, like the sticker sheet's SVG flags.
class CountryFlag extends StatelessWidget {
  final String countryCode;
  final double width;
  final double height;
  final bool framed;

  const CountryFlag({
    super.key,
    required this.countryCode,
    this.width = 36,
    this.height = 24,
    this.framed = true,
  });

  static const Map<String, String> _aliases = {
    'uk': 'gb',
    'el': 'gr',
  };

  String _normalized(String code) {
    final lower = code.trim().toLowerCase();
    return _aliases[lower] ?? lower;
  }

  String _toEmoji(String code) {
    if (code.length != 2 || !RegExp(r'^[a-z]{2}$').hasMatch(code)) {
      return '🌐';
    }
    final int first = code.toUpperCase().codeUnitAt(0) - 0x41 + 0x1F1E6;
    final int second = code.toUpperCase().codeUnitAt(1) - 0x41 + 0x1F1E6;
    return String.fromCharCode(first) + String.fromCharCode(second);
  }

  @override
  Widget build(BuildContext context) {
    final code = _normalized(countryCode);
    final scheme = Theme.of(context).colorScheme;
    final radius = (height / 3).clamp(4.0, 8.0).toDouble();

    if (code == 'xx' || code.isEmpty) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return Semantics(
      label: code.toUpperCase(),
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.outlineVariant.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(radius),
          border: framed ? Border.all(color: scheme.outlineVariant, width: 1) : null,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.contain,
            child: Text(
              _toEmoji(code),
              style: TextStyle(fontSize: height * 0.95, height: 1.0),
            ),
          ),
        ),
      ),
    );
  }
}
