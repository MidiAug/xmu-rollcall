import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xmu_rollcall/features/agenda/agenda_ics_exporter.dart';
import 'package:xmu_rollcall/features/agenda/agenda_models.dart';
import 'package:xmu_rollcall/features/agenda/agenda_providers.dart';
import 'package:xmu_rollcall/features/campus_card/campus_card_models.dart';
import 'package:xmu_rollcall/features/campus_card/electricity_provider.dart';
import 'package:xmu_rollcall/features/exams/exam_models.dart';
import 'package:xmu_rollcall/features/homework/homework_models.dart';
import 'package:xmu_rollcall/features/schedule/academic_schedule.dart';

void main() {
  group('Agenda ICS exporter (RFC 5545)', () {
    test('generates valid VCALENDAR with VEVENT fields and CRLF endings', () {
      final now = DateTime.utc(2026, 11, 30, 12, 0, 0);
      final items = [
        AgendaItem(
          id: 'exam:2026-math',
          title: '高等数学期末考试',
          subtitle: '闭卷考试',
          location: '海韵教学楼 101 12号座',
          startAt: DateTime.utc(2026, 12, 2, 1, 0, 0),
          endAt: DateTime.utc(2026, 12, 2, 3, 0, 0),
          kind: AgendaItemKind.exam,
          urgent: true,
        ),
        AgendaItem(
          id: 'class:cs101:20261201:480',
          title: '数据结构',
          subtitle: '第1-2节 张教授',
          location: '信息学院 205',
          startAt: DateTime.utc(2026, 12, 1, 0, 0, 0),
          endAt: DateTime.utc(2026, 12, 1, 1, 40, 0),
          kind: AgendaItemKind.classSession,
        ),
      ];

      final ics = buildAgendaIcs(items, now: now);

      expect(ics, contains('BEGIN:VCALENDAR\r\n'));
      expect(ics, contains('VERSION:2.0\r\n'));
      expect(ics, contains('PRODID:-//XMU RollCall//Agenda Hub//ZH\r\n'));
      expect(ics, endsWith('END:VCALENDAR\r\n'));
      expect(ics, contains('DTSTAMP:20261130T120000Z\r\n'));
      expect(ics, contains('UID:class-cs101-20261201-480@xmu-rollcall.local\r\n'));
      expect(ics, contains('DTSTART:20261201T000000Z\r\n'));
      expect(ics, contains('DTEND:20261201T014000Z\r\n'));
      expect(ics, contains('SUMMARY:数据结构\r\n'));
      expect(ics, contains('LOCATION:信息学院 205\r\n'));
      expect(ics, contains(r'DESCRIPTION:课程\n第1-2节 张教授'));

      // Sorted chronologically: class (Dec 1) appears before exam (Dec 2).
      expect(ics.indexOf('SUMMARY:数据结构'), lessThan(ics.indexOf('SUMMARY:高等数学期末考试')));
    });

    test('escapes backslashes, commas, semicolons, and newlines per RFC 5545', () {
      expect(
        escapeIcsText('A, B; C\\D\nLine 2\r\nLine 3'),
        r'A\, B\; C\\D\nLine 2\nLine 3',
      );

      final ics = buildAgendaIcs(
        [
          AgendaItem(
            id: 'hw:42',
            title: '实验报告, 第1次; 必交',
            subtitle: '提交PDF\n含源码\\说明',
            location: '线上, 畅课; 平台',
            startAt: DateTime.utc(2026, 12, 1, 15, 59, 0),
            kind: AgendaItemKind.homeworkDue,
          ),
        ],
        now: DateTime.utc(2026, 11, 30, 8, 0, 0),
      );

      expect(ics, contains(r'SUMMARY:实验报告\, 第1次\; 必交'));
      expect(ics, contains(r'LOCATION:线上\, 畅课\; 平台'));
      expect(ics, contains(r'DESCRIPTION:作业\n提交PDF\n含源码\\说明'));
    });
  });

  group('Agenda aggregation and dynamic nudges', () {
    test('aggregates classes, pending homework, and exams in ascending order and drops old items', () {
      final now = DateTime(2026, 11, 30, 10, 0);
      final monday = DateTime(2026, 11, 30);

      final schedule = AcademicSchedule(
        term: '20261',
        monday: monday,
        fetchedAt: now,
        rows: const [
          AcademicCourseRow(
            courseId: 'CS101',
            courseName: '操作系统',
            teachingClassId: '01',
            instructor: '李老师',
            room: '海韵 201',
            weekday: 1,
            firstPeriod: 5,
            lastPeriod: 6,
            startMinute: 14 * 60 + 30,
            endMinute: 16 * 60 + 10,
            weeks: {1},
          ),
        ],
      );

      final homework = [
        HomeworkItem(
          id: 1,
          title: 'OS 实验二',
          courseName: '操作系统',
          dueAt: DateTime(2026, 11, 30, 22, 0),
        ),
        HomeworkItem(
          id: 2,
          title: '已提交作业',
          courseName: '操作系统',
          status: 'submitted',
          dueAt: DateTime(2026, 11, 30, 18, 0),
        ),
        HomeworkItem(
          id: 3,
          title: '很久以前过期作业',
          courseName: '操作系统',
          dueAt: DateTime(2026, 11, 20, 18, 0),
        ),
      ];

      final exams = ExamSnapshot(
        term: '20261',
        at: now,
        exams: [
          AcademicExam(
            id: 'ex-1',
            course: '计算机网络',
            date: DateTime(2026, 12, 2),
            start: DateTime(2026, 12, 2, 9, 0),
            end: DateTime(2026, 12, 2, 11, 0),
            room: '联兴楼 102',
            seat: '18',
            mode: '闭卷',
          ),
        ],
      );

      final items = buildAgendaItems(
        now: now,
        schedule: schedule,
        homework: homework,
        exams: exams,
      );

      expect(items.map((e) => e.title).toList(), ['操作系统', 'OS 实验二', '计算机网络']);
      expect(items[0].kind, AgendaItemKind.classSession);
      expect(items[1].kind, AgendaItemKind.homeworkDue);
      expect(items[1].urgent, isTrue);
      expect(items[2].kind, AgendaItemKind.exam);
      expect(items[2].urgent, isTrue);
      expect(items[2].location, '联兴楼 102 18号座');
    });

    test('merges consecutive periods of the same course on the same day', () {
      final now = DateTime(2026, 11, 30, 8, 0);
      final monday = DateTime(2026, 11, 30);

      final schedule = AcademicSchedule(
        term: '20261',
        monday: monday,
        fetchedAt: now,
        rows: const [
          AcademicCourseRow(
            courseId: 'CS201',
            courseName: '科技论文写作',
            teachingClassId: '01',
            instructor: '王茵子,郑清萍,李晓东',
            room: '西部片区2号楼109',
            weekday: 1,
            firstPeriod: 5,
            lastPeriod: 5,
            startMinute: 14 * 60 + 30,
            endMinute: 15 * 60 + 15,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS201',
            courseName: '科技论文写作',
            teachingClassId: '01',
            instructor: '王茵子,郑清萍,李晓东',
            room: '西部片区2号楼109',
            weekday: 1,
            firstPeriod: 6,
            lastPeriod: 6,
            startMinute: 15 * 60 + 25,
            endMinute: 16 * 60 + 10,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS301',
            courseName: '机器学习',
            teachingClassId: '01',
            instructor: '王程,臧彧',
            room: '西部片区2号楼205',
            weekday: 1,
            firstPeriod: 2,
            lastPeriod: 2,
            startMinute: 8 * 60 + 55,
            endMinute: 9 * 60 + 40,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS301',
            courseName: '机器学习',
            teachingClassId: '01',
            instructor: '王程,臧彧',
            room: '西部片区2号楼205',
            weekday: 1,
            firstPeriod: 3,
            lastPeriod: 3,
            startMinute: 10 * 60 + 10,
            endMinute: 10 * 60 + 55,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS301',
            courseName: '机器学习',
            teachingClassId: '01',
            instructor: '王程,臧彧',
            room: '西部片区2号楼205',
            weekday: 1,
            firstPeriod: 4,
            lastPeriod: 4,
            startMinute: 11 * 60 + 5,
            endMinute: 11 * 60 + 50,
            weeks: {1},
          ),
        ],
      );

      final items = buildAgendaItems(now: now, schedule: schedule);
      expect(items, hasLength(2));

      expect(items[0].title, '机器学习');
      expect(items[0].subtitle, '第2-4节 王程、臧彧');
      expect(items[0].startAt, DateTime(2026, 11, 30, 8, 55));
      expect(items[0].endAt, DateTime(2026, 11, 30, 11, 50));

      expect(items[1].title, '科技论文写作');
      expect(items[1].subtitle, '第5-6节 王茵子、郑清萍、李晓东');
      expect(items[1].startAt, DateTime(2026, 11, 30, 14, 30));
      expect(items[1].endAt, DateTime(2026, 11, 30, 16, 10));

      final ics = buildAgendaIcs(items, now: now);
      expect('BEGIN:VEVENT'.allMatches(ics).length, 2);
    });

    test('does not merge courses across noon/evening breaks or different rooms', () {
      final now = DateTime(2026, 11, 30, 8, 0);
      final monday = DateTime(2026, 11, 30);

      final schedule = AcademicSchedule(
        term: '20261',
        monday: monday,
        fetchedAt: now,
        rows: const [
          AcademicCourseRow(
            courseId: 'CS401',
            courseName: '编译原理',
            teachingClassId: '01',
            instructor: '张老师',
            room: '海韵 101',
            weekday: 1,
            firstPeriod: 4,
            lastPeriod: 4,
            startMinute: 11 * 60 + 5,
            endMinute: 11 * 60 + 50,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS401',
            courseName: '编译原理',
            teachingClassId: '01',
            instructor: '张老师',
            room: '海韵 101',
            weekday: 1,
            firstPeriod: 5,
            lastPeriod: 5,
            startMinute: 14 * 60 + 30,
            endMinute: 15 * 60 + 15,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS401',
            courseName: '编译原理',
            teachingClassId: '01',
            instructor: '张老师',
            room: '海韵 101',
            weekday: 1,
            firstPeriod: 8,
            lastPeriod: 8,
            startMinute: 17 * 60 + 20,
            endMinute: 18 * 60 + 5,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS401',
            courseName: '编译原理',
            teachingClassId: '01',
            instructor: '张老师',
            room: '海韵 101',
            weekday: 1,
            firstPeriod: 9,
            lastPeriod: 9,
            startMinute: 19 * 60 + 10,
            endMinute: 19 * 60 + 55,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS402',
            courseName: '数据结构',
            teachingClassId: '01',
            instructor: '李老师',
            room: '海韵 201',
            weekday: 1,
            firstPeriod: 1,
            lastPeriod: 1,
            startMinute: 8 * 60,
            endMinute: 8 * 60 + 45,
            weeks: {1},
          ),
          AcademicCourseRow(
            courseId: 'CS402',
            courseName: '数据结构',
            teachingClassId: '01',
            instructor: '李老师',
            room: '海韵 202',
            weekday: 1,
            firstPeriod: 2,
            lastPeriod: 2,
            startMinute: 8 * 60 + 55,
            endMinute: 9 * 60 + 40,
            weeks: {1},
          ),
        ],
      );

      final items = buildAgendaItems(now: now, schedule: schedule);
      expect(items, hasLength(6));
    });

    test('returns empty nudges when nothing is urgent (zero disturbance)', () {
      final now = DateTime(2026, 11, 30, 10, 0);
      final items = [
        AgendaItem(
          id: 'hw:far',
          title: '下周作业',
          startAt: now.add(const Duration(days: 5)),
          kind: AgendaItemKind.homeworkDue,
        ),
        AgendaItem(
          id: 'exam:far',
          title: '下月考试',
          startAt: now.add(const Duration(days: 10)),
          kind: AgendaItemKind.exam,
        ),
      ];

      final nudges = buildAgendaNudges(now: now, items: items);
      expect(nudges, isEmpty);
    });

    test('generates nudges for homework <=24h, exam <=3d, and low electricity', () async {
      final now = DateTime(2026, 11, 30, 10, 0);
      final items = [
        AgendaItem(
          id: 'hw:soon',
          title: '编译原理作业',
          startAt: now.add(const Duration(hours: 6)),
          kind: AgendaItemKind.homeworkDue,
          urgent: true,
        ),
        AgendaItem(
          id: 'exam:soon',
          title: '概率论',
          startAt: now.add(const Duration(days: 2)),
          kind: AgendaItemKind.exam,
          urgent: true,
        ),
      ];

      const room = CardElectricRoom(
        application: CardChoice('0', '宿舍购电'),
        area: CardChoice('1', '思明校区'),
        building: CardChoice('2', '芙蓉十'),
        id: '305',
        name: '305',
      );
      final electricity = {
        CardElectricRoomKind.personal: ElectricReading(
          room: room,
          balance: 8.5,
          kwh: 12.0,
          checkedAt: now,
        ),
      };

      final container = ProviderContainer(
        overrides: [
          agendaNowProvider.overrideWithValue(() => now),
          agendaItemsProvider.overrideWith((ref) async => items),
          cachedElectricityProvider.overrideWith((ref) async => electricity),
        ],
      );
      addTearDown(container.dispose);

      await container.read(agendaItemsProvider.future);
      await container.read(cachedElectricityProvider.future);

      final nudges = container.read(agendaNudgesProvider);
      expect(nudges, hasLength(3));
      expect(nudges[0].kind, AgendaItemKind.homeworkDue);
      expect(nudges[0].title, '编译原理作业');
      expect(nudges[1].kind, AgendaItemKind.exam);
      expect(nudges[1].title, contains('概率论'));
      expect(nudges[2].kind, AgendaItemKind.alert);
      expect(nudges[2].title, contains('电费偏低'));
    });
  });
}
