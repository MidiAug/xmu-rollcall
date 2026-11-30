class AcademicProgressModule {
  const AcademicProgressModule({
    required this.id,
    required this.parentId,
    required this.title,
    required this.requiredCredits,
    required this.completedCredits,
    required this.planIndex,
    this.satisfied,
    this.requiredCourses,
    this.completedCourses,
  });
  final String id, parentId, title;
  final int planIndex;
  final double requiredCredits, completedCredits;
  final bool? satisfied;
  final int? requiredCourses, completedCourses;
  double get remainingCredits =>
      (requiredCredits - completedCredits).clamp(0, double.infinity).toDouble();
  Map<String, dynamic> toJson() => {
    'id': id,
    'parent': parentId,
    'title': title,
    'required': requiredCredits,
    'completed': completedCredits,
    'plan': planIndex,
    'satisfied': satisfied,
    'requiredCourses': requiredCourses,
    'completedCourses': completedCourses,
  };
  factory AcademicProgressModule.fromJson(Map<String, dynamic> json) =>
      AcademicProgressModule(
        id: progressDetailName(json['id']),
        parentId: json['parent'] as String,
        title: progressDetailName(json['title']),
        requiredCredits: progressDetailCredits(json['required']),
        completedCredits: progressDetailCredits(json['completed']),
        planIndex: json['plan'] as int,
        satisfied: json['satisfied'] as bool?,
        requiredCourses: json['requiredCourses'] as int?,
        completedCourses: json['completedCourses'] as int?,
      );
}

class AcademicProgressCourse {
  const AcademicProgressCourse({
    required this.code,
    required this.title,
    required this.category,
    required this.credits,
    this.studyState = '',
    this.grade = '',
    this.semester = '',
    this.choiceRequirement = '',
  });
  final String code,
      title,
      category,
      studyState,
      grade,
      semester,
      choiceRequirement;
  final double credits;
  Map<String, dynamic> toJson() => {
    'code': code,
    'title': title,
    'category': category,
    'credits': credits,
    'state': studyState,
    'grade': grade,
    'semester': semester,
    'choice': choiceRequirement,
  };
  factory AcademicProgressCourse.fromJson(Map<String, dynamic> json) =>
      AcademicProgressCourse(
        code: json['code'] as String,
        title: progressDetailName(json['title']),
        category: json['category'] as String,
        credits: progressDetailCredits(json['credits']),
        studyState: json['state'] as String,
        grade: json['grade'] as String,
        semester: json['semester'] as String,
        choiceRequirement: json['choice'] as String,
      );
}

String progressDetailName(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    throw const FormatException('培养明细名称缺失');
  }
  return value.trim();
}

double progressDetailCredits(Object? value) {
  final number = double.tryParse('$value');
  if (number == null || !number.isFinite || number < 0) {
    throw const FormatException('培养明细学分异常');
  }
  return number;
}

List<AcademicProgressModule> parseAcademicProgressModules(
  List<Map<String, dynamic>> rows,
  String student,
  int planIndex,
) {
  final ids = <String>{};
  final result = rows.map((row) {
    if (row['XH'] != student) throw const FormatException('培养分类与所选账号不一致');
    final id = progressDetailName(row['KZH']);
    if (!ids.add(id)) throw const FormatException('培养分类重复');
    int? count(Object? value) {
      if (value == null || '$value'.isEmpty) return null;
      final number = num.tryParse('$value');
      if (number == null || number < 0 || number != number.roundToDouble()) {
        throw const FormatException('培养分类门数异常');
      }
      return number.toInt();
    }

    return AcademicProgressModule(
      id: id,
      parentId: row['FKZH']?.toString() ?? '',
      title: progressDetailName(row['KZM']),
      requiredCredits: progressDetailCredits(row['YQXF']),
      completedCredits: progressDetailCredits(row['WCXF']),
      planIndex: planIndex,
      satisfied: switch ('${row['SFTG']}') {
        '1' => true,
        '0' => false,
        _ => null,
      },
      requiredCourses: count(row['YQMS']),
      completedCourses: count(row['WCMS']),
    );
  }).toList();
  final parents = {for (final row in result) row.id: row.parentId};
  for (final row in result) {
    var cursor = row.id;
    final seen = <String>{};
    while (parents.containsKey(cursor)) {
      if (!seen.add(cursor)) throw const FormatException('培养分类层级异常');
      cursor = parents[cursor]!;
    }
  }
  return result;
}

List<AcademicProgressCourse> parseAcademicProgressCourses(
  Object? value,
  String student,
) {
  if (value is! List) throw const FormatException('培养课程明细缺失');
  return value.map((row) {
    if (row is! Map || row['XH'] != student) {
      throw const FormatException('培养课程与所选账号不一致');
    }
    String text(Object? value) => value?.toString().trim() ?? '';
    return AcademicProgressCourse(
      code: text(row['KCDM']),
      title: progressDetailName(row['KCMC']),
      category: text(row['KCLBDM_DISPLAY']),
      credits: progressDetailCredits(row['XF']),
      studyState: text(row['KCSFYX_DISPLAY']),
      grade: text(row['CJXSZ']),
      semester: text(row['CJXNXQDM_DISPLAY']),
      choiceRequirement: text(row['DXZYQ']),
    );
  }).toList();
}

class AcademicProgressModuleItem {
  const AcademicProgressModuleItem({
    required this.module,
    this.parentPath = const [],
  });
  final AcademicProgressModule module;
  final List<String> parentPath;
  String get pathLabel => parentPath.join(' / ');
}

class AcademicProgressModuleGroup {
  const AcademicProgressModuleGroup({
    required this.root,
    required this.items,
    required this.hasPending,
  });
  final AcademicProgressModule root;
  final List<AcademicProgressModuleItem> items;
  final bool hasPending;
}

class AcademicProgressModuleOverview {
  const AcademicProgressModuleOverview({
    required this.groups,
    required this.pendingItems,
  });
  final List<AcademicProgressModuleGroup> groups;
  final List<AcademicProgressModuleItem> pendingItems;
  bool get isEmpty => groups.isEmpty;
  bool get isNotEmpty => groups.isNotEmpty;
  int get pendingGroupCount => groups.where((e) => e.hasPending).length;
}

int academicProgressRemainingCourses(AcademicProgressModule module) {
  final required = module.requiredCourses;
  if (required == null || required <= 0) return 0;
  final completed = module.completedCourses ?? 0;
  final gap = required - completed;
  return gap > 0 ? gap : 0;
}

bool _sameModuleStats(AcademicProgressModule a, AcademicProgressModule b) =>
    a.requiredCredits == b.requiredCredits &&
    a.completedCredits == b.completedCredits &&
    a.requiredCourses == b.requiredCourses &&
    a.completedCourses == b.completedCourses &&
    a.satisfied == b.satisfied;

typedef _RawModuleKey = (int, String);

class _CollapsedModuleNode {
  const _CollapsedModuleNode({required this.module, required this.children});
  final AcademicProgressModule module;
  final List<_CollapsedModuleNode> children;
  bool get hasPending =>
      module.satisfied == false || children.any((e) => e.hasPending);
}

AcademicProgressModuleOverview buildAcademicProgressModuleOverview(
  List<AcademicProgressModule> modules,
) {
  if (modules.isEmpty) {
    return const AcademicProgressModuleOverview(groups: [], pendingItems: []);
  }
  final ids = {for (final m in modules) (m.planIndex, m.id)};
  final childrenByParent = <_RawModuleKey, List<AcademicProgressModule>>{};
  final roots = <AcademicProgressModule>[];
  for (final m in modules) {
    final parentKey = (m.planIndex, m.parentId);
    if (ids.contains(parentKey)) {
      childrenByParent.putIfAbsent(parentKey, () => []).add(m);
    } else {
      roots.add(m);
    }
  }

  _CollapsedModuleNode collapse(AcademicProgressModule node) {
    var cursor = node;
    while (true) {
      final rawChildren =
          childrenByParent[(cursor.planIndex, cursor.id)] ??
          const <AcademicProgressModule>[];
      if (rawChildren.length == 1 && _sameModuleStats(cursor, rawChildren[0])) {
        cursor = rawChildren[0];
        continue;
      }
      return _CollapsedModuleNode(
        // Keep the top-most title when collapsing redundant single-child wrappers.
        module: AcademicProgressModule(
          id: node.id,
          parentId: node.parentId,
          title: node.title,
          requiredCredits: cursor.requiredCredits,
          completedCredits: cursor.completedCredits,
          planIndex: node.planIndex,
          satisfied: cursor.satisfied,
          requiredCourses: cursor.requiredCourses,
          completedCourses: cursor.completedCourses,
        ),
        children: [for (final child in rawChildren) collapse(child)],
      );
    }
  }

  final collapsedRoots = [for (final root in roots) collapse(root)]
    ..sort((a, b) {
      final status = (a.hasPending ? 0 : 1).compareTo(b.hasPending ? 0 : 1);
      if (status != 0) return status;
      final gap = b.module.remainingCredits.compareTo(
        a.module.remainingCredits,
      );
      if (gap != 0) return gap;
      return b.module.requiredCredits.compareTo(a.module.requiredCredits);
    });

  final groups = <AcademicProgressModuleGroup>[];
  final pendingItems = <AcademicProgressModuleItem>[];

  for (final root in collapsedRoots) {
    final flatItems = <AcademicProgressModuleItem>[];
    void collectFlat(
      _CollapsedModuleNode node,
      List<String> pathWithinGroup,
    ) {
      flatItems.add(
        AcademicProgressModuleItem(
          module: node.module,
          parentPath: pathWithinGroup,
        ),
      );
      final nextPath = [...pathWithinGroup, node.module.title];
      for (final child in node.children) {
        collectFlat(child, nextPath);
      }
    }

    for (final child in root.children) {
      collectFlat(child, const []);
    }
    flatItems.sort((a, b) {
      final status = (a.module.satisfied == false ? 0 : 1).compareTo(
        b.module.satisfied == false ? 0 : 1,
      );
      return status;
    });
    groups.add(
      AcademicProgressModuleGroup(
        root: root.module,
        items: flatItems,
        hasPending: root.hasPending,
      ),
    );

    void collectPendingLeaves(
      _CollapsedModuleNode node,
      List<String> ancestorPath,
    ) {
      final pendingChildren = node.children
          .where((e) => e.hasPending)
          .toList(growable: false);
      if (pendingChildren.isNotEmpty) {
        final nextPath = [...ancestorPath, node.module.title];
        for (final child in pendingChildren) {
          collectPendingLeaves(child, nextPath);
        }
      } else if (node.module.satisfied == false) {
        pendingItems.add(
          AcademicProgressModuleItem(
            module: node.module,
            parentPath: ancestorPath,
          ),
        );
      }
    }

    collectPendingLeaves(root, const []);
  }

  pendingItems.sort((a, b) {
    final creditGap = b.module.remainingCredits.compareTo(
      a.module.remainingCredits,
    );
    if (creditGap != 0) return creditGap;
    final courseGap = academicProgressRemainingCourses(b.module).compareTo(
      academicProgressRemainingCourses(a.module),
    );
    if (courseGap != 0) return courseGap;
    return b.module.requiredCredits.compareTo(a.module.requiredCredits);
  });

  return AcademicProgressModuleOverview(
    groups: groups,
    pendingItems: pendingItems,
  );
}
