import 'dart:convert';

import 'share_link_parser.dart';

/// A user-supplied server. Only the share link is stored; host, port and the
/// Xray outbound are always re-derived so an edited/imported link cannot
/// smuggle stale or inconsistent fields into the tunnel.
class CustomServer {
  CustomServer._({
    required this.id,
    required this.link,
    required this.parsed,
  });

  static const String idPrefix = 'custom-';

  final String id;
  final String link;
  final ParsedShareLink parsed;

  String get name => parsed.name;
  String get host => parsed.host;
  int get port => parsed.port;
  ShareProtocol get protocol => parsed.protocol;

  factory CustomServer.fromLink(String link) {
    final parsed = ShareLinkParser.parse(link);
    return CustomServer._(
      id: '${CustomServer.idPrefix}${_fnv1a32(parsed.canonicalLink)}',
      link: parsed.canonicalLink,
      parsed: parsed,
    );
  }

  /// Restores a persisted server, dropping entries that no longer parse.
  static CustomServer? fromJson(Object? value) {
    if (value is! Map) return null;
    final link = value['link'];
    if (link is! String) return null;
    try {
      return CustomServer.fromLink(link);
    } catch (_) {
      // A corrupt or obsolete entry must never block the rest of the list.
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'id': id,
        'link': link,
        'name': name,
        'protocol': protocol.id,
        'host': host,
        'port': port,
      };

  Map<String, dynamic> buildConfig() => parsed.buildConfig();

  static String _fnv1a32(String value) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

/// Outcome of importing one or more share links / a subscription.
class CustomServerImportResult {
  const CustomServerImportResult({
    this.added = 0,
    this.duplicates = 0,
    this.failed = 0,
    this.firstError,
  });

  final int added;
  final int duplicates;
  final int failed;
  final String? firstError;

  bool get hasFailures => failed > 0;
  int get total => added + duplicates + failed;
}