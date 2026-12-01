import 'dart:convert';

Map<String, dynamic> studentAffairsMap(Object? raw) {
  final value = raw is String ? jsonDecode(raw) : raw;
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const FormatException('学工平台返回格式异常');
}

String? _optString(Object? raw) {
  if (raw == null) return null;
  final s = '$raw'.trim();
  return s.isEmpty ? null : s;
}

int _optInt(Object? raw, {int fallback = 0}) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

bool? _optBool(Object? raw) {
  if (raw is bool) return raw;
  if (raw is String) {
    final s = raw.trim().toLowerCase();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
  }
  return null;
}

class XmuxgProcessInstance {
  const XmuxgProcessInstance({
    required this.id,
    this.appId = '',
    this.businessId = '',
    this.appName = '',
    this.businessName = '',
    this.appIcon,
    this.currentNodeName,
    this.currentNodeCategory,
    this.currentNodeIsAgree,
    this.status = '',
    this.result,
    this.lastAction,
    this.lastMessage,
    this.createTime,
    this.updateTime,
  });

  final String id;
  final String appId;
  final String businessId;
  final String appName;
  final String businessName;
  final String? appIcon;
  final String? currentNodeName;
  final String? currentNodeCategory;
  final bool? currentNodeIsAgree;
  final String status;
  final String? result;
  final String? lastAction;
  final String? lastMessage;
  final String? createTime;
  final String? updateTime;

  String get displayTitle {
    if (appName.trim().isNotEmpty) return appName.trim();
    if (businessName.trim().isNotEmpty) return businessName.trim();
    return '未命名申请';
  }

  bool get isRunning {
    final normalized = status.trim().toUpperCase();
    if (normalized == 'RUNNING' ||
        normalized == 'PROCESSING' ||
        normalized == 'IN_PROGRESS' ||
        normalized == 'ACTIVE') {
      return true;
    }
    if (normalized == 'END' ||
        normalized == 'FINISHED' ||
        normalized == 'CANCEL' ||
        normalized == 'CANCELLED' ||
        normalized == 'TERMINATED' ||
        normalized == 'REJECT' ||
        normalized == 'REJECTED') {
      return false;
    }
    return (result ?? '').trim().isEmpty;
  }

  bool get isRejected {
    final r = (result ?? '').trim().toUpperCase();
    final s = status.trim().toUpperCase();
    return r == 'REJECT' ||
        r == 'REJECTED' ||
        r == 'REFUSE' ||
        r == 'DISAGREE' ||
        s == 'REJECT' ||
        s == 'REJECTED';
  }

  bool get isApproved {
    if (isRunning || isRejected) return false;
    final r = (result ?? '').trim().toUpperCase();
    return r == 'SUCCESS' ||
        r == 'PASS' ||
        r == 'PASSED' ||
        r == 'AGREE' ||
        r == 'APPROVED';
  }

  String get statusLabel {
    if (isRunning) return '办理中';
    if (isRejected) return '已驳回';
    if (isApproved) return '已通过';
    final r = (result ?? '').trim().toUpperCase();
    final s = status.trim().toUpperCase();
    if (r == 'CANCEL' ||
        r == 'CANCELLED' ||
        r == 'REVOKE' ||
        r == 'REVOKED' ||
        r == 'WITHDRAW' ||
        s == 'CANCEL' ||
        s == 'CANCELLED' ||
        s == 'TERMINATED') {
      return '已撤销';
    }
    if (s == 'END' || s == 'FINISHED') return '已办结';
    return status.trim().isNotEmpty ? status.trim() : '已办结';
  }

  factory XmuxgProcessInstance.fromJson(Map<String, dynamic> json) {
    final nodeRaw = json['currentNode'];
    final node = nodeRaw is Map ? Map<String, dynamic>.from(nodeRaw) : null;
    return XmuxgProcessInstance(
      id: _optString(json['id']) ?? '',
      appId: _optString(json['appId']) ?? '',
      businessId: _optString(json['businessId']) ?? '',
      appName: _optString(json['appName']) ?? '',
      businessName: _optString(json['businessName']) ?? '',
      appIcon: _optString(json['appIcon']),
      currentNodeName:
          _optString(json['currentNodeName']) ?? _optString(node?['name']),
      currentNodeCategory:
          _optString(json['currentNodeCategory']) ??
          _optString(node?['category']),
      currentNodeIsAgree:
          _optBool(json['currentNodeIsAgree']) ?? _optBool(node?['isAgree']),
      status: _optString(json['status']) ?? '',
      result: _optString(json['result']),
      lastAction: _optString(json['lastAction']),
      lastMessage: _optString(json['lastMessage']),
      createTime: _optString(json['createTime']),
      updateTime: _optString(json['updateTime']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'appId': appId,
    'businessId': businessId,
    'appName': appName,
    'businessName': businessName,
    'appIcon': appIcon,
    'currentNodeName': currentNodeName,
    'currentNodeCategory': currentNodeCategory,
    'currentNodeIsAgree': currentNodeIsAgree,
    'status': status,
    'result': result,
    'lastAction': lastAction,
    'lastMessage': lastMessage,
    'createTime': createTime,
    'updateTime': updateTime,
  };
}

class XmuxgTodoTask {
  const XmuxgTodoTask({
    required this.id,
    this.appId = '',
    this.appName = '',
    this.businessName = '',
    this.taskName,
    this.nodeName,
    this.applicantName,
    this.status,
    this.createTime,
    this.url,
  });

  final String id;
  final String appId;
  final String appName;
  final String businessName;
  final String? taskName;
  final String? nodeName;
  final String? applicantName;
  final String? status;
  final String? createTime;
  final String? url;

  String get displayTitle {
    if (appName.trim().isNotEmpty) return appName.trim();
    if (businessName.trim().isNotEmpty) return businessName.trim();
    if ((taskName ?? '').trim().isNotEmpty) return taskName!.trim();
    return '待办事项';
  }

  factory XmuxgTodoTask.fromJson(Map<String, dynamic> json) => XmuxgTodoTask(
    id: _optString(json['id']) ?? _optString(json['taskId']) ?? '',
    appId: _optString(json['appId']) ?? '',
    appName: _optString(json['appName']) ?? _optString(json['title']) ?? '',
    businessName:
        _optString(json['businessName']) ?? _optString(json['name']) ?? '',
    taskName: _optString(json['taskName']) ?? _optString(json['stepName']),
    nodeName: _optString(json['nodeName']),
    applicantName:
        _optString(json['applicantName']) ??
        _optString(json['ownerName']) ??
        _optString(json['createUserName']),
    status: _optString(json['status']),
    createTime:
        _optString(json['createTime']) ?? _optString(json['updateTime']),
    url: _optString(json['url']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'appId': appId,
    'appName': appName,
    'businessName': businessName,
    'taskName': taskName,
    'nodeName': nodeName,
    'applicantName': applicantName,
    'status': status,
    'createTime': createTime,
    'url': url,
  };
}

class XmuxgMenuItem {
  const XmuxgMenuItem({
    required this.id,
    this.code = '',
    required this.name,
    this.url,
    this.level = 1,
    this.sort = 0,
    this.subMenus = const [],
  });

  final String id;
  final String code;
  final String name;
  final String? url;
  final int level;
  final int sort;
  final List<XmuxgMenuItem> subMenus;

  bool get isOpenable => url != null && url!.trim().isNotEmpty;

  Uri? resolveUri(Uri origin) {
    final raw = url?.trim();
    if (raw == null || raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    final resolved = parsed.hasScheme ? parsed : origin.resolve(raw);
    if (resolved.scheme != 'https' && resolved.scheme != 'http') return null;
    return resolved;
  }

  List<XmuxgMenuItem> flattenOpenable() {
    if (subMenus.isEmpty) {
      return isOpenable ? [this] : const [];
    }
    final nested = <XmuxgMenuItem>[
      for (final child in subMenus) ...child.flattenOpenable(),
    ];
    if (nested.isNotEmpty) return nested;
    return isOpenable ? [this] : const [];
  }

  factory XmuxgMenuItem.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['subMenus'];
    final children = rawChildren is List
        ? [
            for (final item in rawChildren)
              if (item is Map)
                XmuxgMenuItem.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const <XmuxgMenuItem>[];
    children.sort((a, b) => a.sort.compareTo(b.sort));
    return XmuxgMenuItem(
      id: _optString(json['id']) ?? '',
      code: _optString(json['code']) ?? '',
      name: _optString(json['name']) ?? '',
      url: _optString(json['url']),
      level: _optInt(json['level'], fallback: 1),
      sort: _optInt(json['sort']),
      subMenus: children,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'url': url,
    'level': level,
    'sort': sort,
    'subMenus': [for (final child in subMenus) child.toJson()],
  };
}

class StudentAffairsSnapshot {
  const StudentAffairsSnapshot({
    this.processes = const [],
    this.processTotal = 0,
    this.todos = const [],
    this.todoTotal = 0,
    this.menus = const [],
    this.partialWarnings = const [],
  });

  final List<XmuxgProcessInstance> processes;
  final int processTotal;
  final List<XmuxgTodoTask> todos;
  final int todoTotal;
  final List<XmuxgMenuItem> menus;
  final List<String> partialWarnings;

  int get runningProcessCount => processes.where((p) => p.isRunning).length;

  bool get hasActiveItems =>
      todoTotal > 0 || todos.isNotEmpty || processes.any((p) => p.isRunning);

  XmuxgMenuItem? findMenuByCode(String code) {
    final target = code.trim().toUpperCase();
    XmuxgMenuItem? walk(List<XmuxgMenuItem> items) {
      for (final item in items) {
        if (item.code.trim().toUpperCase() == target) return item;
        final nested = walk(item.subMenus);
        if (nested != null) return nested;
      }
      return null;
    }

    return walk(menus);
  }

  factory StudentAffairsSnapshot.fromJson(Map<String, dynamic> json) {
    final rawProcesses = json['processes'];
    final rawTodos = json['todos'];
    final rawMenus = json['menus'];
    final rawWarnings = json['partialWarnings'];
    final processes = rawProcesses is List
        ? [
            for (final item in rawProcesses)
              if (item is Map)
                XmuxgProcessInstance.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const <XmuxgProcessInstance>[];
    final todos = rawTodos is List
        ? [
            for (final item in rawTodos)
              if (item is Map)
                XmuxgTodoTask.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const <XmuxgTodoTask>[];
    final menus = rawMenus is List
        ? [
            for (final item in rawMenus)
              if (item is Map)
                XmuxgMenuItem.fromJson(Map<String, dynamic>.from(item)),
          ]
        : const <XmuxgMenuItem>[];
    final warnings = rawWarnings is List
        ? [
            for (final item in rawWarnings)
              if (_optString(item) != null) _optString(item)!,
          ]
        : const <String>[];
    return StudentAffairsSnapshot(
      processes: processes,
      processTotal: _optInt(json['processTotal'], fallback: processes.length),
      todos: todos,
      todoTotal: _optInt(json['todoTotal'], fallback: todos.length),
      menus: menus,
      partialWarnings: warnings,
    );
  }

  Map<String, dynamic> toJson() => {
    'processes': [for (final item in processes) item.toJson()],
    'processTotal': processTotal,
    'todos': [for (final item in todos) item.toJson()],
    'todoTotal': todoTotal,
    'menus': [for (final item in menus) item.toJson()],
    'partialWarnings': partialWarnings,
  };
}
