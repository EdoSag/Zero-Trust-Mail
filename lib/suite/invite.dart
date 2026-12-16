import 'package:flutter/foundation.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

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

  /// [time] as the message shows it: a time as the instant it is (in its
  /// zone when the time-zone database or the file itself describes it, a
  /// floating one on the phone's clock); else its own clock, named.
  static InviteTime? _of(IcsTime? time, Map<String, IcsZone> zones) {
    if (time == null) return null;
    if (time.isDate) return InviteTime(time.wall, allDay: true);
    final at = time.instant(zones);
    if (at != null) return InviteTime(at);
    return InviteTime(time.wall, zone: time.tzid);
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

  /// Reads the first event of [ics] (the core's calendar-file reader,
  /// IcsFile). Null when it has none.
  static Invite? parse(String ics) {
    final file = IcsFile.parse(ics);
    if (file.events.isEmpty) return null;
    final event = file.events.first;
    final zones = event.zones;
    IcsTime? time(String name) => switch (event.line(name)) {
      final l? => IcsTime.of(l),
      null => null,
    };
    InvitePerson person(IcsPerson p) =>
        InvitePerson(p.email ?? p.value, name: p.name, partstat: p.partstat);

    final start = InviteTime._of(time('DTSTART'), zones);
    var end = InviteTime._of(time('DTEND'), zones);
    final duration = event.duration;
    if (end == null && start != null && duration != null) {
      end = InviteTime(
        start.at.add(duration),
        allDay: start.allDay,
        zone: start.zone,
      );
    }
    final org = event.organizer;
    return Invite(
      method: switch (file.method) {
        'REQUEST' => InviteMethod.request,
        'CANCEL' => InviteMethod.cancel,
        'REPLY' => InviteMethod.reply,
        _ => InviteMethod.other,
      },
      uid: event.uid ?? '',
      summary: event.summary,
      start: start,
      end: end,
      location: event.location,
      description: event.description,
      organizer: org == null ? null : person(org),
      attendees: [
        for (final a in event.all('ATTENDEE')) person(IcsPerson.of(a)),
      ],
      sequence: event.sequence,
      startLine: event.line('DTSTART')?.raw,
      endLine: event.line('DTEND')?.raw,
      recurrenceIdLine: event.line('RECURRENCE-ID')?.raw,
      raw: ics,
    );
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
    return '${lines.map(icsFold).join('\r\n')}\r\n';
  }
}
