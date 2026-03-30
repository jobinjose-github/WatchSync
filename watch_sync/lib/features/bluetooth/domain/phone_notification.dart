class PhoneNotification {
  const PhoneNotification({
    required this.title,
    required this.body,
    required this.timestamp,
    this.subtitle,
    this.bundleId,
    this.iosAppName,
  });

  final String title;
  final String body;
  final DateTime timestamp;
  final String? subtitle;
  final String? bundleId;
  /// App display name provided directly by iOS (preferred over bundle-id mapping).
  final String? iosAppName;

  static const Map<String, String> _bundleAppNames = {
    'com.whatsapp': 'WhatsApp',
    'com.telegram.messenger': 'Telegram',
    'com.instagram.iphone': 'Instagram',
    'com.facebook.messenger': 'Messenger',
    'com.google.gmail': 'Gmail',
    'com.apple.mobilesms': 'Messages',
    'com.apple.mobilemail': 'Mail',
    'in.ipstox.app': 'Upstox',
  };
  static final Map<String, String> _runtimeOverrides = {};

  static Map<String, String> get appNameOverrides =>
      Map<String, String>.unmodifiable(_runtimeOverrides);

  static void setAppNameOverrides(Map<String, String> overrides) {
    _runtimeOverrides
      ..clear()
      ..addAll(overrides);
  }

  static String normalizeBundleId(String value) {
    return _normalizeIdentifier(_stripTechnicalPrefixes(value)).trim();
  }

  String get appName {
    final ios = (iosAppName ?? '').trim();
    if (ios.isNotEmpty) return ios;

    final raw = (bundleId ?? '').trim();
    if (raw.isEmpty) return 'Phone';

    final noPrefix = normalizeBundleId(raw);
    if (noPrefix.isEmpty) return 'Phone';

    final lowered = noPrefix.toLowerCase();
    final custom = _runtimeOverrides[lowered];
    if (custom != null && custom.trim().isNotEmpty) {
      return custom.trim();
    }

    final mapped = _bundleAppNames[lowered];
    if (mapped != null) return mapped;

    if (noPrefix.contains('.')) {
      final segments = noPrefix.split('.').where((s) => s.isNotEmpty).toList();
      final preferred = _pickBestAppSegment(segments);
      if (preferred.isNotEmpty) {
        return _titleCase(preferred.replaceAll('_', ' '));
      }
    }
    return _titleCase(noPrefix.replaceAll('_', ' '));
  }

  String get displayTitle {
    final cleaned = _stripTechnicalPrefixes(title).trim();
    if (cleaned.isNotEmpty) return cleaned;
    return 'Notification';
  }

  String get displayBody {
    final cleanedBody = _stripTechnicalPrefixes(body).trim();
    if (cleanedBody.isNotEmpty) return cleanedBody;

    final cleanedSubtitle = _stripTechnicalPrefixes(subtitle ?? '').trim();
    if (cleanedSubtitle.isNotEmpty) return cleanedSubtitle;

    return 'No message body';
  }

  String get timeLabel {
    final hh = timestamp.hour.toString().padLeft(2, '0');
    final mm = timestamp.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  /// Content fingerprint used for lightweight duplicate suppression.
  /// Timestamp is intentionally excluded because the iOS side may generate
  /// slightly different timestamps for the same logical notification event.
  String get fingerprint =>
      '${title.trim()}|${(subtitle ?? '').trim()}|${body.trim()}|${(bundleId ?? '').trim()}|${(iosAppName ?? '').trim()}';

  static PhoneNotification? fromJson(Map<String, dynamic> json) {
    final title = (json['title'] ?? '').toString();
    final body = (json['body'] ?? '').toString();
    final subtitle = (json['subtitle'] ?? '').toString();
    // 'bundleId' is the production field; iOS test payloads use 'source'.
    final bundleId =
        (json['bundleId'] ?? json['source'] ?? '').toString();
    final iosAppName = (json['appName'] ?? '').toString();

    if (title.isEmpty && body.isEmpty && subtitle.isEmpty) {
      return null;
    }

    final parsedTime = _parseTimestamp(json['timestamp']);

    return PhoneNotification(
      title: title,
      body: body,
      subtitle: subtitle.isEmpty ? null : subtitle,
      bundleId: bundleId.isEmpty ? null : bundleId,
      iosAppName: iosAppName.isEmpty ? null : iosAppName,
      timestamp: parsedTime,
    );
  }

  static DateTime _parseTimestamp(dynamic rawTimestamp) {
    if (rawTimestamp is String && rawTimestamp.isNotEmpty) {
      return DateTime.tryParse(rawTimestamp) ?? DateTime.now();
    }

    if (rawTimestamp is int) {
      // Accept either milliseconds or seconds epoch.
      final isMilliseconds = rawTimestamp > 1000000000000;
      return isMilliseconds
          ? DateTime.fromMillisecondsSinceEpoch(rawTimestamp)
          : DateTime.fromMillisecondsSinceEpoch(rawTimestamp * 1000);
    }

    if (rawTimestamp is double) {
      return _parseTimestamp(rawTimestamp.toInt());
    }

    return DateTime.now();
  }

  static String _stripTechnicalPrefixes(String value) {
    var output = value;
    final prefixes = <String>[
      'ANCS:',
      'FEE2:',
      'FEE3:',
      'title:',
      'body:',
      'subtitle:',
      'appId:',
      'bundleId:',
      'source:',
    ];

    var changed = true;
    while (changed) {
      changed = false;
      for (final prefix in prefixes) {
        if (output.toLowerCase().startsWith(prefix.toLowerCase())) {
          output = output.substring(prefix.length).trimLeft();
          changed = true;
        }
      }
    }

    return output;
  }

  static String _normalizeIdentifier(String value) {
    var out = value.trim();
    if (out.startsWith('[') && out.endsWith(']') && out.length > 2) {
      out = out.substring(1, out.length - 1).trim();
    }
    if ((out.startsWith('"') && out.endsWith('"')) ||
        (out.startsWith("'") && out.endsWith("'"))) {
      if (out.length > 1) {
        out = out.substring(1, out.length - 1).trim();
      }
    }
    return out;
  }

  static String _pickBestAppSegment(List<String> segments) {
    if (segments.isEmpty) return '';

    const ignored = {
      'com',
      'org',
      'net',
      'io',
      'in',
      'co',
      'app',
      'mobile',
      'android',
      'ios',
      'iphone',
    };

    for (var i = segments.length - 1; i >= 0; i--) {
      final lower = segments[i].toLowerCase();
      if (!ignored.contains(lower)) return segments[i];
    }

    return segments.last;
  }

  static String _titleCase(String input) {
    if (input.isEmpty) return input;
    final words = input
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    return words
        .map(
          (word) => word[0].toUpperCase() +
              (word.length > 1 ? word.substring(1).toLowerCase() : ''),
        )
        .join(' ');
  }
}
