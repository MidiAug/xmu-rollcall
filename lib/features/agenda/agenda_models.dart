enum AgendaItemKind {
  classSession,
  homeworkDue,
  exam,
  lecture,
  alert;

  String get label => switch (this) {
    AgendaItemKind.classSession => '课程',
    AgendaItemKind.homeworkDue => '作业',
    AgendaItemKind.exam => '考试',
    AgendaItemKind.lecture => '讲座',
    AgendaItemKind.alert => '提醒',
  };
}

enum AgendaFilter {
  all,
  classes,
  homework,
  exams;

  String get label => switch (this) {
    AgendaFilter.all => '全部',
    AgendaFilter.classes => '课程',
    AgendaFilter.homework => '作业',
    AgendaFilter.exams => '考试',
  };

  bool matches(AgendaItemKind kind) => switch (this) {
    AgendaFilter.all => true,
    AgendaFilter.classes => kind == AgendaItemKind.classSession,
    AgendaFilter.homework => kind == AgendaItemKind.homeworkDue,
    AgendaFilter.exams => kind == AgendaItemKind.exam,
  };
}

class AgendaItem {
  const AgendaItem({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.location = '',
    required this.startAt,
    this.endAt,
    required this.kind,
    this.urgent = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final String location;
  final DateTime startAt;
  final DateTime? endAt;
  final AgendaItemKind kind;
  final bool urgent;

  DateTime get effectiveEndAt {
    final explicit = endAt;
    if (explicit != null && explicit.isAfter(startAt)) {
      return explicit;
    }
    return switch (kind) {
      AgendaItemKind.homeworkDue => startAt.add(const Duration(minutes: 30)),
      AgendaItemKind.exam => startAt.add(const Duration(hours: 2)),
      _ => startAt.add(const Duration(minutes: 45)),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is AgendaItem &&
      other.id == id &&
      other.title == title &&
      other.subtitle == subtitle &&
      other.location == location &&
      other.startAt == startAt &&
      other.endAt == endAt &&
      other.kind == kind &&
      other.urgent == urgent;

  @override
  int get hashCode =>
      Object.hash(id, title, subtitle, location, startAt, endAt, kind, urgent);
}

class AgendaNudge {
  const AgendaNudge({
    required this.id,
    required this.title,
    this.detail = '',
    required this.kind,
    this.urgent = false,
    this.dueAt,
  });

  final String id;
  final String title;
  final String detail;
  final AgendaItemKind kind;
  final bool urgent;
  final DateTime? dueAt;

  @override
  bool operator ==(Object other) =>
      other is AgendaNudge &&
      other.id == id &&
      other.title == title &&
      other.detail == detail &&
      other.kind == kind &&
      other.urgent == urgent &&
      other.dueAt == dueAt;

  @override
  int get hashCode => Object.hash(id, title, detail, kind, urgent, dueAt);
}
