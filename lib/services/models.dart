/// Best-effort protocol name extracted from a share link (`vless://…`,
/// `vmess://…`, `trojan://…`, `ss://…`). Returns a display label or null.
String? protocolFromShareLink(String? link) {
  final value = (link ?? '').trim().toLowerCase();
  if (value.startsWith('vless://')) return 'VLESS';
  if (value.startsWith('vmess://')) return 'VMess';
  if (value.startsWith('trojan://')) return 'Trojan';
  if (value.startsWith('ss://')) return 'Shadowsocks';
  return null;
}

class CityLocation {
  final String id;
  final String city;
  final String country;
  final String countryCode;

  /// Protocol label (VLESS / VMess / Trojan / Shadowsocks) reported by the
  /// backend candidate list, when known.
  final String? protocol;
  int? ping;
  bool unreachable;

  CityLocation({
    required this.id,
    required this.city,
    required this.country,
    required this.countryCode,
    this.protocol,
    this.ping,
    this.unreachable = false,
  });

  factory CityLocation.fromCandidate(Map<String, dynamic> json, {String country = 'Unknown', String countryCode = 'xx'}) {
    return CityLocation(
      id: json['id'] as String,
      city: (json['city'] as String?)?.trim() ?? 'Unknown City',
      country: (json['country'] as String?)?.trim() ?? country,
      countryCode: (json['country_code'] as String?)?.trim().toLowerCase() ?? countryCode,
      protocol: protocolFromShareLink(json['config'] as String?),
      ping: null,
      unreachable: false,
    );
  }

  factory CityLocation.fromJson(Map<String, dynamic> json) {
    return CityLocation(
      id: json['id'] as String,
      city: (json['city'] as String?)?.trim() ?? 'Unknown City',
      country: (json['country'] as String?)?.trim() ?? 'Unknown',
      countryCode:
          (json['countryCode'] as String?)?.trim().toLowerCase() ?? 'xx',
      protocol: json['protocol'] as String?,
      ping: null,
      unreachable: false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'city': city,
        'country': country,
        'countryCode': countryCode,
        if (protocol != null) 'protocol': protocol,
      };
}

class CountryGroup {
  final String countryName;
  final String countryCode;
  final List<CityLocation> locations;

  CountryGroup({
    required this.countryName,
    required this.countryCode,
    required this.locations,
  });
}

class SelectedLocationMeta {
  final String id;
  final String country;
  final String city;
  final String countryCode;

  /// Protocol label (VLESS / VMess / Trojan / Shadowsocks) when known. Kept
  /// alongside the selection so the home screen can show the active config
  /// type even before the candidate list is downloaded.
  final String? protocol;

  const SelectedLocationMeta({
    required this.id,
    required this.country,
    required this.city,
    required this.countryCode,
    this.protocol,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'country': country,
        'city': city,
        'countryCode': countryCode,
        if (protocol != null) 'protocol': protocol,
      };

  factory SelectedLocationMeta.fromJson(Map<String, dynamic> json) => SelectedLocationMeta(
        id: json['id'] as String,
        country: json['country'] as String,
        city: json['city'] as String,
        countryCode: json['countryCode'] as String,
        protocol: json['protocol'] as String?,
      );
}
