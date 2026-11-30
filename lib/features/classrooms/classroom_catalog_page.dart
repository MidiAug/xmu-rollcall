import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/cache/feature_session_cache.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'classroom_providers.dart';
import 'classroom_page_session.dart';
import 'classroom_booking_pages.dart';

enum ClassroomFeature {
  seats('座位预约'),
  seminars('研讨室预约'),
  study('自习教室'),
  lectures('讲座活动'),
  rooms('教室介绍'),
  floors('楼层索引'),
  lost('失物招领');

  const ClassroomFeature(this.title);
  final String title;
}

class ClassroomCatalogPage extends ConsumerStatefulWidget {
  const ClassroomCatalogPage({super.key, required this.feature});
  final ClassroomFeature feature;
  @override
  ConsumerState<ClassroomCatalogPage> createState() => _CatalogState();
}

class _CatalogState extends ConsumerState<ClassroomCatalogPage>
    with ClassroomPageSession<ClassroomCatalogPage> {
  static const _staticTtl = Duration(minutes: 30);
  static const _dynamicTtl = Duration(minutes: 5);
  static const _floorBuildingsKey = 'classroom:floor_buildings';

  late ClassroomFeature activeFeature = widget.feature;
  ClassroomHome? home;
  ClassroomPlace? campus, building;
  List<ClassroomPlace>? floorOptions;
  List<ClassroomInfo> rooms = [];
  List<SeatRoom> seats = [];
  List<ClassroomSeminar> seminars = [];
  List<ClassroomLecture> lectures = [];
  List<ClassroomLostItem> lost = [];
  bool loaded = false;
  int? nextPage;
  String query = '', date = classroomDate(DateTime.now());
  bool get _isBookingMode =>
      activeFeature == ClassroomFeature.study ||
      activeFeature == ClassroomFeature.seats ||
      activeFeature == ClassroomFeature.seminars;
  bool get needsBuilding =>
      activeFeature == ClassroomFeature.study ||
      activeFeature == ClassroomFeature.floors;
  Duration get _catalogTtl => switch (activeFeature) {
    ClassroomFeature.rooms || ClassroomFeature.floors => _staticTtl,
    _ => _dynamicTtl,
  };

  String _catalogKey() =>
      'classroom:catalog:${activeFeature.name}:${campus?.id ?? ''}:${needsBuilding ? (building?.id ?? '') : ''}:${activeFeature == ClassroomFeature.study ? date : ''}';

  void _applyCached(_CatalogCacheData data) {
    rooms = List<ClassroomInfo>.of(data.rooms);
    seats = List<SeatRoom>.of(data.seats);
    seminars = List<ClassroomSeminar>.of(data.seminars);
    lectures = List<ClassroomLecture>.of(data.lectures);
    lost = List<ClassroomLostItem>.of(data.lost);
    nextPage = data.nextPage;
    loaded = true;
  }

  _CatalogCacheData _snapshotData() => _CatalogCacheData(
    rooms: List<ClassroomInfo>.of(rooms),
    seats: List<SeatRoom>.of(seats),
    seminars: List<ClassroomSeminar>.of(seminars),
    lectures: List<ClassroomLecture>.of(lectures),
    lost: List<ClassroomLostItem>.of(lost),
    nextPage: nextPage,
  );

  void _resolveDefaults() {
    if (home == null) return;
    final prefs = ref.read(classroomPrefsProvider);
    campus ??=
        (prefs.campusId == null
            ? null
            : home!.campuses
                  .where((v) => v.id == prefs.campusId)
                  .firstOrNull) ??
        home!.campuses
            .where((v) => home!.user.campusIds.contains(v.id))
            .firstOrNull ??
        home!.campuses.firstOrNull;
    if (activeFeature == ClassroomFeature.floors) {
      if (floorOptions != null) {
        building ??=
            (prefs.buildingId == null
                ? null
                : floorOptions!
                      .where(
                        (v) =>
                            v.id == prefs.buildingId && v.campusId == campus?.id,
                      )
                      .firstOrNull) ??
            floorOptions!.where((v) => v.campusId == campus?.id).firstOrNull ??
            floorOptions!.firstOrNull;
        if (building != null) {
          campus =
              home!.campuses
                  .where((v) => v.id == building!.campusId)
                  .firstOrNull ??
              campus;
        }
      }
    } else {
      building ??=
          (prefs.buildingId == null
              ? null
              : home!.buildings
                    .where(
                      (v) =>
                          v.id == prefs.buildingId && v.campusId == campus?.id,
                    )
                    .firstOrNull) ??
          home!.buildings.where((v) => v.campusId == campus?.id).firstOrNull;
    }
  }

  void _rememberSelection({bool clearBuilding = false}) {
    final isBookingOrStudy = _isBookingMode;
    unawaited(
      ref
          .read(classroomPrefsProvider.notifier)
          .rememberPlace(
            campusId: campus?.id,
            campusName: campus?.name,
            buildingId: building?.id,
            buildingName: building?.name,
            lastFeatureName: isBookingOrStudy ? activeFeature.name : null,
            clearBuilding: clearBuilding,
          ),
    );
  }

  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    home = ref.read(classroomProvider).valueOrNull;
    if (activeFeature == ClassroomFeature.floors) {
      final cachedFloors = cache.get<List<ClassroomPlace>>(_floorBuildingsKey);
      if (cachedFloors != null) {
        floorOptions = cachedFloors.data;
        if (!cache.isFresh(_floorBuildingsKey, _staticTtl)) {
          unawaited(_revalidateFloorBuildings());
        }
      }
    }
    _resolveDefaults();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _rememberSelection();
    });
    final readyForCache =
        home != null &&
        (activeFeature != ClassroomFeature.floors || floorOptions != null);
    if (readyForCache) {
      final key = _catalogKey();
      final cached = cache.get<_CatalogCacheData>(key);
      if (cached != null) {
        _applyCached(cached.data);
        if (!cache.isFresh(key, _catalogTtl)) {
          unawaited(_revalidateCatalog(key));
        }
        return;
      }
    }
    unawaited(load());
  }

  Future<void> _revalidateFloorBuildings() async {
    try {
      final fresh = await ref
          .read(classroomProvider.notifier)
          .run((c) => c.floorBuildings());
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_floorBuildingsKey, fresh);
      setState(() => floorOptions = fresh);
    } catch (_) {
      // Keep cached floor buildings on background refresh failure.
    }
  }

  Future<void> _fetchFeature(ClassroomClient c, {required bool more}) async {
    final page = more ? nextPage! : 1;
    switch (activeFeature) {
      case ClassroomFeature.seats:
        final v = await c.seatRooms(campus: campus?.id, page: page);
        if (!current) return;
        if (!more) seats.clear();
        seats.addAll(v);
        nextPage = v.length >= 20 ? page + 1 : null;
      case ClassroomFeature.seminars:
        final v = await c.seminars(page, campus: campus?.id);
        if (!current) return;
        if (!more) seminars.clear();
        seminars.addAll(v.items);
        nextPage = v.nextPage;
      case ClassroomFeature.rooms:
        final v = await c.rooms(campus: campus?.id);
        if (current) rooms = v;
        nextPage = null;
      case ClassroomFeature.study:
        if (building != null) {
          final v = await c.selfStudy(building!.id, date);
          if (current) rooms = v;
        }
        nextPage = null;
      case ClassroomFeature.floors:
        if (building != null) {
          final v = await c.floors(building!.id);
          if (current) rooms = v;
        }
        nextPage = null;
      case ClassroomFeature.lectures:
        final v = await c.lectures(page);
        if (!current) return;
        if (!more) lectures.clear();
        lectures.addAll(v.items);
        nextPage = v.nextPage;
      case ClassroomFeature.lost:
        final v = await c.lostItems(page);
        if (!current) return;
        if (!more) lost.clear();
        lost.addAll(v.items);
        nextPage = v.nextPage;
    }
  }

  Future<void> _revalidateCatalog(String expectedKey) async {
    try {
      await ref.read(classroomProvider.notifier).run((c) async {
        if (!current || _catalogKey() != expectedKey) return;
        await _fetchFeature(c, more: false);
      });
      if (!current || _catalogKey() != expectedKey) return;
      ref.read(featureSessionCacheProvider).put(expectedKey, _snapshotData());
      setState(() => loaded = true);
    } catch (_) {
      // Keep cached catalog on background refresh failure.
    }
  }

  void _onFilterChanged() {
    _resolveDefaults();
    final key = _catalogKey();
    final cache = ref.read(featureSessionCacheProvider);
    final cached = cache.get<_CatalogCacheData>(key);
    if (cached != null) {
      setState(() {
        _applyCached(cached.data);
        error = null;
      });
      if (!cache.isFresh(key, _catalogTtl)) {
        unawaited(_revalidateCatalog(key));
      }
      return;
    }
    setState(() => loaded = false);
    unawaited(load());
  }

  Future<void> load({bool more = false, bool force = false}) => perform(() async {
    home ??= await ref.read(classroomProvider.future);
    if (!current) return;
    if (activeFeature == ClassroomFeature.floors) {
      final cache = ref.read(featureSessionCacheProvider);
      if (floorOptions == null || force) {
        final cachedFloors = force
            ? null
            : cache.get<List<ClassroomPlace>>(_floorBuildingsKey);
        if (cachedFloors != null) {
          floorOptions = cachedFloors.data;
          if (!cache.isFresh(_floorBuildingsKey, _staticTtl)) {
            unawaited(_revalidateFloorBuildings());
          }
        } else {
          floorOptions = await ref
              .read(classroomProvider.notifier)
              .run((c) => c.floorBuildings());
          if (!current) return;
          cache.put(_floorBuildingsKey, floorOptions!);
        }
      }
    }
    _resolveDefaults();
    final key = _catalogKey();
    if (!more && !force) {
      final cache = ref.read(featureSessionCacheProvider);
      final cached = cache.get<_CatalogCacheData>(key);
      if (cached != null) {
        _applyCached(cached.data);
        if (!cache.isFresh(key, _catalogTtl)) {
          unawaited(_revalidateCatalog(key));
        }
        return;
      }
    }
    await ref
        .read(classroomProvider.notifier)
        .run((c) => _fetchFeature(c, more: more));
    if (!current) return;
    loaded = true;
    ref.read(featureSessionCacheProvider).put(key, _snapshotData());
  });
  void open(Widget page) => AppPageRoutes.push<void>(context, page);
  bool match(String v) =>
      query.trim().isEmpty ||
      v.toLowerCase().contains(query.trim().toLowerCase());
  @override
  Widget build(BuildContext context) {
    watchSession();
    final bs =
        (activeFeature == ClassroomFeature.floors
                ? floorOptions
                : home?.buildings)
            ?.where((v) => v.campusId == campus?.id)
            .toList() ??
        <ClassroomPlace>[];
    final p = AppPalette.of(context);
    final children = <Widget>[];
    if (activeFeature == ClassroomFeature.seats) {
      for (final room in seats.where((v) => match(v.name))) {
        children.add(
          SettingsRow(
            title: room.name,
            subtitle: '当前使用 ${room.occupied}/${room.total}',
            trailing: const Icon(AppIcons.right, size: 14),
            onTap: () => open(ClassroomSeatBookingPage(room: room)),
          ),
        );
      }
    } else if (activeFeature == ClassroomFeature.seminars) {
      for (final room in seminars.where(
        (v) => match('${v.name} ${v.location}'),
      )) {
        children.add(
          SettingsRow(
            title: room.name,
            subtitle: '${room.location}\n${room.capacity} 人',
            trailing: const Icon(AppIcons.right, size: 14),
            onTap: () => open(ClassroomSeminarBookingPage(room: room)),
          ),
        );
      }
    } else if (activeFeature == ClassroomFeature.study ||
        activeFeature == ClassroomFeature.rooms ||
        activeFeature == ClassroomFeature.floors) {
      for (final room in rooms.where(
        (v) => match('${v.name} ${v.building} ${v.category}'),
      )) {
        final study = activeFeature == ClassroomFeature.study;
        if (study) {
          final openSlots = room.periods
              .where((slot) => slot.status == 1 && !slot.expired)
              .toList(growable: false);
          final summary = openSlots.isEmpty
              ? '今日暂无可自习节次'
              : '可自习：${openSlots.map((slot) => '${slot.index}节').join('、')}';
          children.add(
            AppDisclosure(
              title: room.name,
              subtitle: summary,
              children: [
                for (final slot in room.periods)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            '${slot.index}节',
                            style: AppTypography.caption.copyWith(
                              color: p.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${slot.start}—${slot.end}',
                            style: AppTypography.caption.copyWith(
                              color: p.muted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        AppStatusBadge(
                          slot.expired
                              ? '已结束'
                              : slot.status == 1
                              ? '可自习'
                              : slot.status == 2
                              ? '已预约'
                              : '未开放',
                          tone: !slot.expired && slot.status == 1
                              ? AppStatusTone.success
                              : AppStatusTone.neutral,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        } else {
          final summary = activeFeature == ClassroomFeature.floors
              ? '${room.floor} 层  ${room.category}  ${room.occupied ? '使用中' : '当前空闲'}'
              : '${room.building}  ${room.category}  ${room.capacity} 座';
          children.add(
            SettingsRow(
              title: room.name,
              subtitle: summary,
              trailing: const Icon(AppIcons.right, size: 14),
              onTap: () => open(ClassroomDetailPage(id: room.id)),
            ),
          );
        }
      }
    } else if (activeFeature == ClassroomFeature.lectures) {
      for (final v in lectures.where((v) => match('${v.title} ${v.speaker}'))) {
        children.add(
          AppDisclosure(
            title: v.title,
            subtitle: '${v.date} ${v.time}\n${v.position}  ${v.speaker}',
            children: [
              Text(
                v.content.isEmpty ? '暂无更多介绍' : v.content,
                style: AppTypography.body.copyWith(
                  fontSize: 13.5,
                  color: p.inkBody,
                  height: 1.55,
                ),
              ),
            ],
          ),
        );
      }
    } else if (activeFeature == ClassroomFeature.lost) {
      for (final v in lost.where((v) => match('${v.title} ${v.content}'))) {
        children.add(
          AppDisclosure(
            title: v.title,
            subtitle: '${v.position}  ${v.time}',
            children: [
              Text(
                v.content.isEmpty ? '暂无详细描述' : v.content,
                style: AppTypography.body.copyWith(
                  fontSize: 13.5,
                  color: p.inkBody,
                  height: 1.55,
                ),
              ),
            ],
          ),
        );
      }
    }
    return SubpageScaffold(
      title: _isBookingMode ? '预约与自习' : activeFeature.title,
      actions: [
        AppRefreshButton(busy: busy, onRefresh: () => load(force: true)),
      ],
      body: AppPageViewport(
        maxWidth: AppLayout.workspaceMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (_isBookingMode) ...[
              LayoutBuilder(
                builder: (context, bounds) => SizedBox(
                  width: bounds.maxWidth.clamp(0.0, 420.0),
                  child: AppSegmentedControl<ClassroomFeature>(
                    value: activeFeature,
                    expanded: true,
                    compact: true,
                    trackOnTouch: true,
                    segments: const [
                      AppSegment(
                        value: ClassroomFeature.study,
                        label: '自习教室',
                      ),
                      AppSegment(
                        value: ClassroomFeature.seats,
                        label: '座位预约',
                      ),
                      AppSegment(
                        value: ClassroomFeature.seminars,
                        label: '研讨室',
                      ),
                    ],
                    onChanged: busy
                        ? (_) {}
                        : (next) {
                            if (next == activeFeature) return;
                            setState(() {
                              activeFeature = next;
                              rooms = [];
                              seats = [];
                              seminars = [];
                              nextPage = null;
                              query = '';
                              loaded = false;
                            });
                            _rememberSelection();
                            _onFilterChanged();
                          },
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.md),
            ],
            if (home != null &&
                activeFeature != ClassroomFeature.lost &&
                activeFeature != ClassroomFeature.lectures)
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: [
                  if (campus != null)
                    AppShellSelect<ClassroomPlace>(
                      value: campus!,
                      items: home!.campuses,
                      labelOf: (v) => v.name,
                      onChanged: busy
                          ? null
                          : (v) {
                              campus = v;
                              building = null;
                              _resolveDefaults();
                              _rememberSelection(clearBuilding: true);
                              _onFilterChanged();
                            },
                    ),
                  if (needsBuilding && building != null && bs.isNotEmpty)
                    AppShellSelect<ClassroomPlace>(
                      value: building!,
                      items: bs,
                      labelOf: (v) => v.name,
                      onChanged: busy
                          ? null
                          : (v) {
                              building = v;
                              _rememberSelection();
                              _onFilterChanged();
                            },
                    ),
                  if (activeFeature == ClassroomFeature.study)
                    AppShellSelect<String>(
                      value: date,
                      items: [
                        for (var i = 0; i < 7; i++)
                          classroomDate(DateTime.now().add(Duration(days: i))),
                      ],
                      labelOf: (v) =>
                          formatRelativeDateOption(v, DateTime.now()),
                      onChanged: busy
                          ? null
                          : (v) {
                              date = v;
                              _onFilterChanged();
                            },
                    ),
                ],
              ),
            const SizedBox(height: AppSpace.md),
            TextField(
              decoration: const InputDecoration(
                hintText: '搜索',
                prefixIcon: Icon(AppIcons.search),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: AppSpace.lg),
            if (error != null) Text(error!),
            if (busy && !loaded)
              const Center(child: CircularProgressIndicator()),
            if (loaded && children.isEmpty)
              const EmptyHint(icon: AppIcons.search, title: '暂无相关信息'),
            if (children.isNotEmpty)
              SettingsSection(
                padTop: false,
                hasLeading: false,
                children: children,
              ),
            if (nextPage != null)
              AppButton(
                label: '加载更多',
                busy: busy,
                kind: AppButtonKind.secondary,
                onPressed: () => load(more: true),
              ),
          ],
        ),
      ),
    );
  }
}

class ClassroomTextDetailPage extends StatelessWidget {
  const ClassroomTextDetailPage({
    super.key,
    required this.title,
    required this.body,
  });
  final String title, body;
  @override
  Widget build(BuildContext context) => SubpageScaffold(
    title: title,
    body: AppPageViewport(
      maxWidth: AppLayout.readingMaxWidth,
      builder: (context, insets) => ListView(
        padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
        children: [Panel(child: SelectableText(body))],
      ),
    ),
  );
}

class ClassroomDetailPage extends ConsumerStatefulWidget {
  const ClassroomDetailPage({super.key, required this.id});
  final String id;
  @override
  ConsumerState<ClassroomDetailPage> createState() => _DetailState();
}

class _DetailState extends ConsumerState<ClassroomDetailPage>
    with ClassroomPageSession<ClassroomDetailPage> {
  static const _roomTtl = Duration(minutes: 30);
  String get _cacheKey => 'classroom:room:${widget.id}';

  ClassroomInfo? room;
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached = cache.get<ClassroomInfo>(_cacheKey);
    if (cached != null) {
      room = cached.data;
      if (!cache.isFresh(_cacheKey, _roomTtl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    try {
      final v = await ref
          .read(classroomProvider.notifier)
          .run((c) => c.room(widget.id));
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_cacheKey, v);
      setState(() => room = v);
    } catch (_) {
      // Keep cached room details on background refresh failure.
    }
  }

  Future<void> load() => perform(() async {
    final v = await ref
        .read(classroomProvider.notifier)
        .run((c) => c.room(widget.id));
    if (!current) return;
    ref.read(featureSessionCacheProvider).put(_cacheKey, v);
    room = v;
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    final v = room;
    return SubpageScaffold(
      title: v?.name ?? '教室详情',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (busy && v == null)
              const Center(child: CircularProgressIndicator()),
            if (error != null) ...[
              Text(error!),
              AppButton(label: '重试', onPressed: load),
            ],
            if (v != null) ...[
              SettingsSection(
                padTop: false,
                hasLeading: false,
                children: [
                  SettingsRow(title: '楼栋', subtitle: v.building),
                  SettingsRow(title: '类别', subtitle: v.category),
                  SettingsRow(title: '座位', subtitle: v.capacity),
                ],
              ),
              if (v.introduction.isNotEmpty)
                Panel(child: SelectableText(v.introduction)),
              for (final image in v.images)
                if (Uri.tryParse(image) case final Uri u
                    when u.scheme == 'https' && u.host == 'eclass.xmu.edu.cn')
                  Image.network(
                    image,
                    errorBuilder: (_, e, s) => const Text('照片暂未加载'),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CatalogCacheData {
  const _CatalogCacheData({
    this.rooms = const [],
    this.seats = const [],
    this.seminars = const [],
    this.lectures = const [],
    this.lost = const [],
    this.nextPage,
  });

  final List<ClassroomInfo> rooms;
  final List<SeatRoom> seats;
  final List<ClassroomSeminar> seminars;
  final List<ClassroomLecture> lectures;
  final List<ClassroomLostItem> lost;
  final int? nextPage;
}
