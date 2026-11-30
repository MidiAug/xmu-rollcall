import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xmu_rollcall/features/lifestyle/life_service_balance.dart';
import 'package:xmu_rollcall/features/lifestyle/life_service_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('数值按账号落盘并能读回', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final at = DateTime(2026, 11, 25, 1, 55);
    final snapshot = LifeServiceSnapshot(
      cardBalance: 128.5,
      cardUpdatedAt: at,
      electricity: '45.6 度',
      powerUpdatedAt: at,
    );

    await writeLifeServiceCache(7, snapshot);
    final restored = await readLifeServiceCache(7);

    expect(restored, isNotNull);
    expect(restored!.cardBalance, 128.5);
    expect(restored.cardUpdatedAt, at);
    expect(restored.electricity, '45.6 度');
    expect(restored.powerUpdatedAt, at);
  });

  test('不同账号互不覆盖', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await writeLifeServiceCache(1, const LifeServiceSnapshot(cardBalance: 1));
    await writeLifeServiceCache(2, const LifeServiceSnapshot(cardBalance: 2));
    expect((await readLifeServiceCache(1))!.cardBalance, 1);
    expect((await readLifeServiceCache(2))!.cardBalance, 2);
    expect(lifeServiceCacheKey(1), isNot(lifeServiceCacheKey(2)));
  });

  test('清除后读不到，坏数据也不抛错', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await writeLifeServiceCache(3, const LifeServiceSnapshot(cardBalance: 9));
    await clearLifeServiceCache(3);
    expect(await readLifeServiceCache(3), isNull);

    SharedPreferences.setMockInitialValues(<String, Object>{
      lifeServiceCacheKey(4): 'not json',
    });
    expect(await readLifeServiceCache(4), isNull);
  });
}
