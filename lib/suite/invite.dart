import 'package:flutter/foundation.dart';

/// What a calendar invite asks (iTIP, RFC 5546).
enum InviteMethod { request, cancel, reply, other }

/// An answer to an invite.
enum InviteAnswer {
  accepted('ACCEPTED'),
  tentative('TENTATIVE'),
  declined('DECLINED');

  const InviteAnswer(this.partstat);
  final String partstat;

  static InviteAnswer? of(String? partstat) {
    for (final a in values) {
      if (a.partstat == partstat?.toUpperCase()) return a;
    }
    return null;
  }
}

/// One person in an invite.
@immutable
class InvitePerson {
  const InvitePerson(this.email, {this.name = '', this.partstat});
  final String email;
  final String name;

  /// NEEDS-ACTION, ACCEPTED, TENTATIVE, DECLINED (attendees only).
  final String? partstat;

  String get label => name.isEmpty ? email : name;
}

/// One line of an iCalendar file: its name, parameters and value.
@immutable
class IcsLine {
  const IcsLine(this.name, this.params, this.value, this.raw);
  final String name;
  final Map<String, String> params;
  final String value;

  /// As it was in the file (unfolded).
  final String raw;
}

/// Splits [ics] into unfolded lines (RFC 5545 3.1).
List<IcsLine> icsLines(String ics) {
  final unfolded = ics
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll(RegExp(r'\n[ \t]'), '');
  final lines = <IcsLine>[];
  for (final raw in unfolded.split('\n')) {
    if (raw.trim().isEmpty) continue;
    // The value starts at the first colon outside quotes.
    var quoted = false;
    var colon = -1;
    for (var i = 0; i < raw.length; i++) {
      final c = raw[i];
      if (c == '"') quoted = !quoted;
      if (c == ':' && !quoted) {
        colon = i;
        break;
      }
    }
    if (colon < 0) continue;
    final head = raw.substring(0, colon);
    final parts = _splitParams(head);
    final params = <String, String>{};
    for (final p in parts.skip(1)) {
      final eq = p.indexOf('=');
      if (eq < 0) continue;
      var v = p.substring(eq + 1);
      if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
        v = v.substring(1, v.length - 1);
      }
      params[p.substring(0, eq).toUpperCase()] = v;
    }
    lines.add(
      IcsLine(parts.first.toUpperCase(), params, raw.substring(colon + 1), raw),
    );
  }
  return lines;
}

List<String> _splitParams(String head) {
  final out = <String>[];
  var quoted = false;
  var start = 0;
  for (var i = 0; i < head.length; i++) {
    if (head[i] == '"') quoted = !quoted;
    if (head[i] == ';' && !quoted) {
      out.add(head.substring(start, i));
      start = i + 1;
    }
  }
  out.add(head.substring(start));
  return out;
}

/// A TEXT value without its escapes.
String icsText(String value) => value
    .replaceAll(RegExp(r'\\[nN]'), '\n')
    .replaceAll(r'\,', ',')
    .replaceAll(r'\;', ';')
    .replaceAll(r'\\', r'\');

/// A TEXT value with the escapes iCalendar needs.
String icsEscape(String value) => value
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll('\n', r'\n');

String _mailto(String value) =>
    value.replaceFirst(RegExp('^mailto:', caseSensitive: false), '').trim();

/// One time zone of the file (VTIMEZONE): its standard and summer offsets
/// and the yearly rules that switch between them.
class IcsZone {
  final rules =
      <({Duration offset, int month, int week, int weekday, int hour})>[];
  Duration? fixed;

  /// The offset from UTC at [local] (a wall-clock time in this zone).
  Duration? offsetAt(DateTime local) {
    if (rules.isEmpty) return fixed;
    // The rule that switched last before [local], this year or the year
    // before.
    DateTime? best;
    Duration? offset;
    for (final r in rules) {
      for (final year in [local.year - 1, local.year]) {
        final at = _nthWeekday(year, r.month, r.week, r.weekday, r.hour);
        if (!at.isAfter(local) && (best == null || at.isAfter(best))) {
          best = at;
          offset = r.offset;
        }
      }
    }
    return offset ?? fixed;
  }

  static DateTime _nthWeekday(
    int year,
    int month,
    int week,
    int weekday,
    int hour,
  ) {
    if (week > 0) {
      final first = DateTime.utc(year, month);
      final shift = (weekday - first.weekday + 7) % 7;
      return DateTime.utc(year, month, 1 + shift + 7 * (week - 1), hour);
    }
    final last = DateTime.utc(year, month + 1, 0);
    final shift = (last.weekday - weekday + 7) % 7;
    return DateTime.utc(year, month, last.day - shift - 7 * (-week - 1), hour);
  }
}

Duration? _offset(String s) {
  final m = RegExp(r'^([+-])(\d{2})(\d{2})').firstMatch(s.trim());
  if (m == null) return null;
  final d = Duration(hours: int.parse(m[2]!), minutes: int.parse(m[3]!));
  return m[1] == '-' ? -d : d;
}

const _days = {'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4, 'FR': 5, 'SA': 6, 'SU': 7};

Map<String, IcsZone> _zones(List<IcsLine> lines) {
  final zones = <String, IcsZone>{};
  String? id;
  Duration? to;
  String? rrule;
  String? start;
  for (final l in lines) {
    switch (l.name) {
      case 'BEGIN' when l.value.toUpperCase() == 'VTIMEZONE':
        id = null;
      case 'TZID' when id == null:
        id = l.value;
        zones[id] = IcsZone();
      case 'BEGIN'
          when l.value.toUpperCase() == 'STANDARD' ||
              l.value.toUpperCase() == 'DAYLIGHT':
        to = null;
        rrule = null;
        start = null;
      case 'TZOFFSETTO':
        to = _offset(l.value);
      case 'RRULE':
        rrule = l.value;
      case 'DTSTART':
        start = l.value;
      case 'END'
          when l.value.toUpperCase() == 'STANDARD' ||
              l.value.toUpperCase() == 'DAYLIGHT':
        final zone = id == null ? null : zones[id];
        if (zone == null || to == null) break;
        final parts = {
          for (final p in (rrule ?? '').split(';'))
            if (p.contains('=')) p.split('=')[0]: p.split('=')[1],
        };
        final month = int.tryParse(parts['BYMONTH'] ?? '');
        final byDay = RegExp(
          r'^([+-]?\d)?([A-Z]{2})$',
        ).firstMatch(parts['BYDAY'] ?? '');
        final hour =
            int.tryParse(
              (start ?? '').length >= 11 ? start!.substring(9, 11) : '',
            ) ??
            2;
        if (month != null && byDay != null && _days[byDay[2]] != null) {
          zone.rules.add((
            offset: to,
            month: month,
            week: int.tryParse(byDay[1] ?? '1') ?? 1,
            weekday: _days[byDay[2]]!,
            hour: hour,
          ));
        } else {
          zone.fixed ??= to;
        }
      case 'END' when l.value.toUpperCase() == 'VTIMEZONE':
        id = null;
    }
  }
  return zones;
}

/// When an event starts or ends.
@immutable
class InviteTime {
  const InviteTime(this.at, {this.allDay = false, this.zone});

  /// UTC for a time; the day (at midnight, UTC) for an all-day event, or a
  /// wall-clock time in [zone] when the file doesn't say its offset.
  final DateTime at;
  final bool allDay;

  /// Set when [at] is a wall-clock time in a zone the file didn't
  /// describe.
  final String? zone;

  static InviteTime? _parse(IcsLine? l, Map<String, IcsZone> zones) {
    if (l == null) return null;
    final v = l.value.trim();
    final date = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(v);
    if (date != null || l.params['VALUE']?.toUpperCase() == 'DATE') {
      if (date == null) return null;
      return InviteTime(
        DateTime.utc(
          int.parse(date[1]!),
          int.parse(date[2]!),
          int.parse(date[3]!),
        ),
        allDay: true,
      );
    }
    final m = RegExp(
      r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z?)$',
    ).firstMatch(v);
    if (m == null) return null;
    final wall = DateTime.utc(
      int.parse(m[1]!),
      int.parse(m[2]!),
      int.parse(m[3]!),
      int.parse(m[4]!),
      int.parse(m[5]!),
      int.parse(m[6]!),
    );
    if (m[7] == 'Z') return InviteTime(wall);
    final tzid = l.params['TZID'];
    if (tzid == null) {
      // Floating: the same wall-clock time wherever the reader is.
      return InviteTime(
        DateTime(
          wall.year,
          wall.month,
          wall.day,
          wall.hour,
          wall.minute,
        ).toUtc(),
      );
    }
    final offset = zones[tzid]?.offsetAt(wall);
    if (offset == null) return InviteTime(wall, zone: tzid);
    return InviteTime(wall.subtract(offset));
  }
}

/// A calendar invite as the message shows it.
@immutable
class Invite {
  const Invite({
    required this.method,
    required this.uid,
    required this.summary,
    this.start,
    this.end,
    this.location = '',
    this.description = '',
    this.organizer,
    this.attendees = const [],
    this.sequence = 0,
    this.startLine,
    this.endLine,
    this.recurrenceIdLine,
    required this.raw,
  });

  final InviteMethod method;
  final String uid;
  final String summary;
  final InviteTime? start;
  final InviteTime? end;
  final String location;
  final String description;
  final InvitePerson? organizer;
  final List<InvitePerson> attendees;
  final int sequence;

  /// The file's own DTSTART, DTEND and RECURRENCE-ID lines, copied into a
  /// reply so the organizer's calendar finds the event.
  final String? startLine;
  final String? endLine;
  final String? recurrenceIdLine;

  /// The whole file, to open in ZT Calendar.
  final String raw;

  /// The attendee who is [email], when invited by that address.
  InvitePerson? attendee(String email) {
    final e = email.toLowerCase();
    for (final a in attendees) {
      if (a.email.toLowerCase() == e) return a;
    }
    return null;
  }

  /// Reads the first event of [ics]. Null when it has none.
  static Invite? parse(String ics) {
    final lines = icsLines(ics);
    final zones = _zones(lines);
    var method = InviteMethod.other;
    var inEvent = false;
    var depth = 0;
    final event = <IcsLine>[];
    for (final l in lines) {
      if (l.name == 'METHOD' && !inEvent) {
        method = switch (l.value.trim().toUpperCase()) {
          'REQUEST' => InviteMethod.request,
          'CANCEL' => InviteMethod.cancel,
          'REPLY' => InviteMethod.reply,
          _ => InviteMethod.other,
        };
      }
      if (l.name == 'BEGIN' && l.value.trim().toUpperCase() == 'VEVENT') {
        if (inEvent) break;
        inEvent = true;
        continue;
      }
      if (!inEvent) continue;
      // Alarms inside the event have lines of their own.
      if (l.name == 'BEGIN') depth++;
      if (l.name == 'END') {
        if (depth == 0) break;
        depth--;
        continue;
      }
      if (depth == 0) event.add(l);
    }
    if (!inEvent) return null;
    IcsLine? first(String name) {
      for (final l in event) {
        if (l.name == name) return l;
      }
      return null;
    }

    final org = first('ORGANIZER');
    final start = InviteTime._parse(first('DTSTART'), zones);
    var end = InviteTime._parse(first('DTEND'), zones);
    final duration = first('DURATION')?.value;
    if (end == null && start != null && duration != null) {
      final d = _duration(duration);
      if (d != null) {
        end = InviteTime(
          start.at.add(d),
          allDay: start.allDay,
          zone: start.zone,
        );
      }
    }
    return Invite(
      method: method,
      uid: first('UID')?.value.trim() ?? '',
      summary: icsText(first('SUMMARY')?.value ?? '').trim(),
      start: start,
      end: end,
      location: icsText(first('LOCATION')?.value ?? '').trim(),
      description: icsText(first('DESCRIPTION')?.value ?? '').trim(),
      organizer: org == null
          ? null
          : InvitePerson(_mailto(org.value), name: org.params['CN'] ?? ''),
      attendees: [
        for (final a in event.where((l) => l.name == 'ATTENDEE'))
          InvitePerson(
            _mailto(a.value),
            name: a.params['CN'] ?? '',
            partstat: a.params['PARTSTAT'],
          ),
      ],
      sequence: int.tryParse(first('SEQUENCE')?.value.trim() ?? '') ?? 0,
      startLine: first('DTSTART')?.raw,
      endLine: first('DTEND')?.raw,
      recurrenceIdLine: first('RECURRENCE-ID')?.raw,
      raw: ics,
    );
  }

  static Duration? _duration(String v) {
    final m = RegExp(
      r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
    ).firstMatch(v.trim());
    if (m == null) return null;
    int n(int i) => int.tryParse(m[i] ?? '') ?? 0;
    final d = Duration(
      days: n(2) * 7 + n(3),
      hours: n(4),
      minutes: n(5),
      seconds: n(6),
    );
    return m[1] == '-' ? -d : d;
  }

  /// The iTIP REPLY that answers this invite as [me].
  String reply({
    required String me,
    String myName = '',
    required InviteAnswer answer,
    required DateTime now,
  }) {
    String stamp(DateTime t) {
      final u = t.toUtc();
      String two(int v) => v.toString().padLeft(2, '0');
      return '${u.year}${two(u.month)}${two(u.day)}T'
          '${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
    }

    final org = organizer;
    final cn = myName.trim().isEmpty
        ? ''
        : ';CN="${myName.replaceAll('"', "'")}"';
    final lines = [
      'BEGIN:VCALENDAR',
      'PRODID:-//Zero-Trust//ZT Mail//EN',
      'VERSION:2.0',
      'METHOD:REPLY',
      'BEGIN:VEVENT',
      'UID:$uid',
      ?recurrenceIdLine,
      'SEQUENCE:$sequence',
      'DTSTAMP:${stamp(now)}',
      ?startLine,
      ?endLine,
      if (summary.isNotEmpty) 'SUMMARY:${icsEscape(summary)}',
      if (org != null)
        'ORGANIZER${org.name.isEmpty ? '' : ';CN="${org.name.replaceAll('"', "'")}"'}:mailto:${org.email}',
      'ATTENDEE;PARTSTAT=${answer.partstat}$cn:mailto:$me',
      'END:VEVENT',
      'END:VCALENDAR',
    ];
    return '${lines.map(_fold).join('\r\n')}\r\n';
  }

  /// Lines longer than 75 bytes go on as continuation lines.
  static String _fold(String line) {
    if (line.length <= 74) return line;
    final out = StringBuffer();
    var rest = line;
    var first = true;
    while (rest.isNotEmpty) {
      final take = rest.length > (first ? 74 : 73)
          ? (first ? 74 : 73)
          : rest.length;
      out.write(
        first ? rest.substring(0, take) : '\r\n ${rest.substring(0, take)}',
      );
      rest = rest.substring(take);
      first = false;
    }
    return out.toString();
  }
}
