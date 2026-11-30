import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xmu_rollcall/app/app_page_routes.dart';
import 'package:xmu_rollcall/app/chrome.dart';
import 'package:xmu_rollcall/core/cache/feature_session_cache.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';
import 'campus_card_providers.dart';
import 'campus_card_page_session.dart';

class CampusCardRecordsPage extends ConsumerStatefulWidget {
  const CampusCardRecordsPage({super.key, required this.kind});
  final CardRecordKind kind;
  @override
  ConsumerState<CampusCardRecordsPage> createState() =>
      _CampusCardRecordsPageState();
}

class _CampusCardRecordsPageState extends ConsumerState<CampusCardRecordsPage>
    with CampusCardPageSession<CampusCardRecordsPage> {
  static const _recordsTtl = Duration(minutes: 5);
  String get _cacheKey => 'card:records:${widget.kind.name}';

  final rows = <CardRecord>[];
  int? nextPage = 1;
  bool loaded = false;
  String get title => switch (widget.kind) {
    CardRecordKind.transactions => '使用记录',
    CardRecordKind.bills => '全部账单',
    CardRecordKind.rice => '免费米饭账单',
  };
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached =
        cache.get<({List<CardRecord> rows, int? nextPage})>(_cacheKey);
    if (cached != null) {
      rows.addAll(cached.data.rows);
      nextPage = cached.data.nextPage;
      loaded = true;
      if (!cache.isFresh(_cacheKey, _recordsTtl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    try {
      final result = await ref
          .read(campusCardInfoProvider.notifier)
          .run((client) => client.records(widget.kind, 1));
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_cacheKey, (
        rows: List<CardRecord>.of(result.rows),
        nextPage: result.nextPage,
      ));
      setState(() {
        rows
          ..clear()
          ..addAll(result.rows);
        nextPage = result.nextPage;
        loaded = true;
      });
    } catch (_) {
      // Keep cached records on background refresh failure.
    }
  }

  Future<void> load({bool more = false}) => perform(() async {
    final result = await ref
        .read(campusCardInfoProvider.notifier)
        .run((client) => client.records(widget.kind, more ? nextPage! : 1));
    if (!current) return;
    if (!more) rows.clear();
    rows.addAll(result.rows);
    nextPage = result.nextPage;
    loaded = true;
    ref.read(featureSessionCacheProvider).put(_cacheKey, (
      rows: List<CardRecord>.of(rows),
      nextPage: nextPage,
    ));
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    final groups = <String, List<CardRecord>>{};
    for (final row in rows) {
      groups.putIfAbsent(row.day, () => []).add(row);
    }
    return SubpageScaffold(
      title: title,
      actions: [AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: Text(error!),
              ),
            if (!loaded && busy)
              const Center(child: CircularProgressIndicator()),
            if (loaded && rows.isEmpty)
              const EmptyHint(icon: AppIcons.history, title: '暂无记录'),
            for (final group in groups.entries)
              SettingsSection(
                header: group.key,
                padTop: group.key != groups.keys.first,
                hasLeading: false,
                children: [
                  for (final row in group.value)
                    SettingsRow(
                      title: row.title.isEmpty ? row.kind : row.title,
                      truncateTitle: true,
                      subtitle: row.clock,
                      trailing: Text('¥${row.amount.toStringAsFixed(2)}'),
                      onTap: () => AppPageRoutes.push<void>(
                        context,
                        CampusCardRecordPage(record: row),
                      ),
                    ),
                ],
              ),
            if (loaded && nextPage != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: AppButton(
                  label: '加载更多',
                  kind: AppButtonKind.quiet,
                  busy: busy,
                  onPressed: () => load(more: true),
                ),
              ),
            if (!busy && error != null && rows.isEmpty)
              AppButton(label: '重试', onPressed: load),
          ],
        ),
      ),
    );
  }
}

class CampusCardRecordPage extends ConsumerStatefulWidget {
  const CampusCardRecordPage({super.key, required this.record});
  final CardRecord record;
  @override
  ConsumerState<CampusCardRecordPage> createState() =>
      _CampusCardRecordPageState();
}

class _CampusCardRecordPageState extends ConsumerState<CampusCardRecordPage>
    with CampusCardPageSession<CampusCardRecordPage> {
  @override
  Widget build(BuildContext context) {
    watchSession();
    final row = widget.record;
    return SubpageScaffold(
      title: '交易详情',
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.title.isEmpty ? row.kind : row.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpace.md),
                  Text(
                    '¥${row.amount.toStringAsFixed(2)}',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    row.time,
                    style: TextStyle(color: AppPalette.of(context).muted),
                  ),
                ],
              ),
            ),
            SettingsSection(
              hasLeading: false,
              children: [
                if (row.kind.isNotEmpty)
                  SettingsRow(title: '交易类型', subtitle: row.kind),
                if (row.balance != null)
                  SettingsRow(
                    title: '交易后余额',
                    trailing: Text('¥${row.balance!.toStringAsFixed(2)}'),
                  ),
                if (row.note.isNotEmpty &&
                    row.note != row.title &&
                    row.note != row.kind)
                  SettingsRow(title: '备注', subtitle: row.note),
                if (row.number.isNotEmpty)
                  AppDisclosure(
                    title: '交易编号',
                    children: [SelectableText(row.number)],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class CampusCardBillsPage extends ConsumerStatefulWidget {
  const CampusCardBillsPage({super.key});
  @override
  ConsumerState<CampusCardBillsPage> createState() =>
      _CampusCardBillsPageState();
}

class _CampusCardBillsPageState extends ConsumerState<CampusCardBillsPage>
    with CampusCardPageSession<CampusCardBillsPage> {
  late final months = List.generate(24, (i) {
    final d = DateTime(DateTime.now().year, DateTime.now().month - i);
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  });
  late String month = months.first;
  List<CardBillCategory>? categories;
  String _billsKey(String m) => 'card:bills:$m';
  Duration _billsTtl(String m) =>
      m == months.first ? const Duration(minutes: 5) : const Duration(hours: 24);

  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final key = _billsKey(month);
    final cached = cache.get<List<CardBillCategory>>(key);
    if (cached != null) {
      categories = cached.data;
      if (!cache.isFresh(key, _billsTtl(month))) {
        unawaited(_revalidate(month));
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate(String selected) async {
    try {
      final result = await ref
          .read(campusCardInfoProvider.notifier)
          .run((c) => c.billCategories(selected));
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_billsKey(selected), result);
      if (month == selected) setState(() => categories = result);
    } catch (_) {
      // Keep cached monthly bills on background refresh failure.
    }
  }

  Future<void> load() => perform(() async {
    final selected = month;
    final result = await ref
        .read(campusCardInfoProvider.notifier)
        .run((c) => c.billCategories(selected));
    if (!current) return;
    ref.read(featureSessionCacheProvider).put(_billsKey(selected), result);
    if (month == selected) categories = result;
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    return SubpageScaffold(
      title: '我的账单',
      actions: [AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: AppShellSelect<String>(
                value: month,
                items: months,
                labelOf: (v) => v,
                onChanged: busy
                    ? null
                    : (v) {
                        final cache = ref.read(featureSessionCacheProvider);
                        final key = _billsKey(v);
                        final cached = cache.get<List<CardBillCategory>>(key);
                        if (cached != null) {
                          setState(() {
                            month = v;
                            categories = cached.data;
                            error = null;
                          });
                          if (!cache.isFresh(key, _billsTtl(v))) {
                            unawaited(_revalidate(v));
                          }
                        } else {
                          setState(() {
                            month = v;
                            categories = null;
                          });
                          unawaited(load());
                        }
                      },
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            if (busy && categories == null)
              const Center(child: CircularProgressIndicator()),
            if (error != null) Text(error!),
            if (categories != null && categories!.isEmpty)
              const EmptyHint(icon: AppIcons.document, title: '本月暂无账单'),
            if (categories?.isNotEmpty == true) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '本月合计',
                      style: TextStyle(color: AppPalette.of(context).muted),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Text(
                      '¥${categories!.fold<double>(0, (sum, r) => sum + r.amount).toStringAsFixed(2)}',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    if (categories!.length > 1) ...[
                      const SizedBox(height: AppSpace.md),
                      Builder(
                        builder: (context) {
                          final p = AppPalette.of(context);
                          final colors = [
                            p.dataAccent,
                            p.success,
                            p.warning,
                            p.primary,
                            p.muted,
                          ];
                          return AppStackedBar(
                            segments: [
                              for (final (i, c) in categories!.indexed)
                                AppStackedSegment(
                                  label: c.name,
                                  value: c.amount,
                                  color: colors[i % colors.length],
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              SettingsSection(
                header: '分类',
                hasLeading: false,
                children: [
                  for (final category in categories!)
                    SettingsRow(
                      title: category.name,
                      trailing: Text('¥${category.amount.toStringAsFixed(2)}'),
                      onTap: () => AppPageRoutes.push<void>(
                        context,
                        CampusCardCategoryPage(
                          month: month,
                          category: category,
                        ),
                      ),
                    ),
                ],
              ),
            ],
            SettingsSection(
              hasLeading: false,
              children: [
                SettingsRow(
                  title: '全部账单',
                  trailing: const Icon(AppIcons.right, size: 14),
                  onTap: () => AppPageRoutes.push<void>(
                    context,
                    const CampusCardRecordsPage(kind: CardRecordKind.bills),
                  ),
                ),
              ],
            ),
            if (error != null && !busy) AppButton(label: '重试', onPressed: load),
          ],
        ),
      ),
    );
  }
}

class CampusCardCategoryPage extends ConsumerStatefulWidget {
  const CampusCardCategoryPage({
    super.key,
    required this.month,
    required this.category,
  });
  final String month;
  final CardBillCategory category;
  @override
  ConsumerState<CampusCardCategoryPage> createState() =>
      _CampusCardCategoryPageState();
}

class _CampusCardCategoryPageState extends ConsumerState<CampusCardCategoryPage>
    with CampusCardPageSession<CampusCardCategoryPage> {
  String get _cacheKey => 'card:category:${widget.month}:${widget.category.code}';
  Duration get _ttl {
    final now = DateTime.now();
    final currentMonth =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    return widget.month == currentMonth
        ? const Duration(minutes: 5)
        : const Duration(hours: 24);
  }

  List<CardRecord>? rows;
  @override
  void initState() {
    super.initState();
    final cache = ref.read(featureSessionCacheProvider);
    final cached = cache.get<List<CardRecord>>(_cacheKey);
    if (cached != null) {
      rows = cached.data;
      if (!cache.isFresh(_cacheKey, _ttl)) {
        unawaited(_revalidate());
      }
    } else {
      unawaited(load());
    }
  }

  Future<void> _revalidate() async {
    try {
      final result = await ref
          .read(campusCardInfoProvider.notifier)
          .run((c) => c.categoryRecords(widget.month, widget.category.code));
      if (!current) return;
      ref.read(featureSessionCacheProvider).put(_cacheKey, result);
      setState(() => rows = result);
    } catch (_) {
      // Keep cached category records on background refresh failure.
    }
  }

  Future<void> load() => perform(() async {
    final result = await ref
        .read(campusCardInfoProvider.notifier)
        .run((c) => c.categoryRecords(widget.month, widget.category.code));
    if (!current) return;
    ref.read(featureSessionCacheProvider).put(_cacheKey, result);
    rows = result;
  });
  @override
  Widget build(BuildContext context) {
    watchSession();
    return SubpageScaffold(
      title: widget.category.name,
      actions: [AppRefreshButton(busy: busy, onRefresh: load)],
      body: AppPageViewport(
        maxWidth: AppLayout.readingMaxWidth,
        builder: (context, insets) => ListView(
          padding: insets + EdgeInsets.all(AppSpace.pageXOf(context)),
          children: [
            Text(
              widget.month,
              style: TextStyle(color: AppPalette.of(context).muted),
            ),
            const SizedBox(height: AppSpace.md),
            if (busy && rows == null)
              const Center(child: CircularProgressIndicator()),
            if (error != null) Text(error!),
            if (rows?.isEmpty == true)
              const EmptyHint(icon: AppIcons.document, title: '暂无记录'),
            if (rows?.isNotEmpty == true)
              SettingsSection(
                padTop: false,
                hasLeading: false,
                children: [
                  for (final row in rows!)
                    SettingsRow(
                      title: row.title.isEmpty ? row.kind : row.title,
                      subtitle: row.time,
                      trailing: Text('¥${row.amount.toStringAsFixed(2)}'),
                      onTap: () => AppPageRoutes.push<void>(
                        context,
                        CampusCardRecordPage(record: row),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
