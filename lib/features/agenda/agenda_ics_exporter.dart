import 'dart:convert';

import 'agenda_models.dart';

/// Escapes text values according to RFC 5545 Section 3.3.11.
String escapeIcsText(String value) {
  return value
      .replaceAll('\\', r'\\')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\n', r'\n')
      .replaceAll(';', r'\;')
      .replaceAll(',', r'\,');
}

/// Formats a [DateTime] as an RFC 5545 UTC timestamp (`YYYYMMDDTHHMMSSZ`).
String formatIcsUtc(DateTime value) {
  final utc = value.toUtc();
  final y = utc.year.toString().padLeft(4, '0');
  final m = utc.month.toString().padLeft(2, '0');
  final d = utc.day.toString().padLeft(2, '0');
  final hh = utc.hour.toString().padLeft(2, '0');
  final mm = utc.minute.toString().padLeft(2, '0');
  final ss = utc.second.toString().padLeft(2, '0');
  return '$y$m${d}T$hh$mm${ss}Z';
}

String _sanitizeUid(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9._@-]'), '-');
  return cleaned.isEmpty ? 'agenda-item' : cleaned;
}

/// Folds a single content line to at most 75 UTF-8 octets per RFC 5545 §3.1.
String _foldIcsLine(String line) {
  if (utf8.encode(line).length <= 75) return line;
  final out = StringBuffer();
  var currentBytes = 0;
  var limit = 75;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final charBytes = utf8.encode(char).length;
    if (currentBytes + charBytes > limit && currentBytes > 0) {
      out.write('\r\n ');
      currentBytes = 1;
      limit = 75;
    }
    out.write(char);
    currentBytes += charBytes;
  }
  return out.toString();
}

/// Builds an RFC 5545 `.ics` calendar document from [items].
String buildAgendaIcs(List<AgendaItem> items, {DateTime? now}) {
  final stamp = formatIcsUtc(now ?? DateTime.now());
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//XMU RollCall//Agenda Hub//ZH',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    'X-WR-CALNAME:厦大日程',
  ];

  final sorted = List<AgendaItem>.of(items)
    ..sort((a, b) {
      final cmp = a.startAt.compareTo(b.startAt);
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });

  for (final item in sorted) {
    final descriptionParts = <String>[
      item.kind.label,
      if (item.subtitle.trim().isNotEmpty) item.subtitle.trim(),
    ];
    lines.add('BEGIN:VEVENT');
    lines.add('UID:${_sanitizeUid(item.id)}@xmu-rollcall.local');
    lines.add('DTSTAMP:$stamp');
    lines.add('DTSTART:${formatIcsUtc(item.startAt)}');
    lines.add('DTEND:${formatIcsUtc(item.effectiveEndAt)}');
    lines.add('SUMMARY:${escapeIcsText(item.title.trim())}');
    if (item.location.trim().isNotEmpty) {
      lines.add('LOCATION:${escapeIcsText(item.location.trim())}');
    }
    if (descriptionParts.isNotEmpty) {
      lines.add('DESCRIPTION:${escapeIcsText(descriptionParts.join('\n'))}');
    }
    lines.add('END:VEVENT');
  }

  lines.add('END:VCALENDAR');
  return '${lines.map(_foldIcsLine).join('\r\n')}\r\n';
}
