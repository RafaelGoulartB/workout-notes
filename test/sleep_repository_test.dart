import 'package:flutter_test/flutter_test.dart';
import 'package:workout_notes/models/sleep_entry.dart';
import 'package:workout_notes/repositories/sleep_repository.dart';
import 'package:workout_notes/utils/sleep_stats.dart';

import 'support/test_db.dart';

SleepEntry _night(int day, {int? actual, int? bedtime, int? wake}) {
  final date = DateTime(2026, 7, day);
  return SleepEntry(
    id: 'entry-$day',
    date: date,
    sleepMinutes: 480,
    actualSleepMinutes: actual,
    bedtimeMinutes: bedtime,
    wakeTimeMinutes: wake,
    createdAt: date,
  );
}

void main() {
  test('reads records in date order and deletes by id', () async {
    final database = await installTestDb();
    addTearDown(uninstallTestDb);
    final repository = SleepRepository();
    final first = _night(24);
    final latest = _night(25, actual: 420);
    for (final entry in [first, latest]) {
      await database.insert('sleep_entries', entry.toMap());
    }

    expect(await repository.recordedDates(), [first.date, latest.date]);
    final entries = await repository.getEntries();
    expect(entries.map((e) => e.id), [latest.id, first.id]);
    expect((await repository.getByDate(first.date))?.id, first.id);
    expect((await repository.getById(latest.id))?.efficiency, 87.5);

    await repository.delete(first.id);
    expect(await repository.recordedDates(), [latest.date]);
    expect(await repository.getByDate(first.date), isNull);
  });

  test('weekly metrics omit missing times and use effective sleep', () {
    final stats = SleepStats([
      _night(25, actual: 420, bedtime: 1380, wake: 420),
      _night(26, bedtime: 1370),
    ]);
    expect(stats.averageMinutes, 450);
    expect(stats.efficiency, 87.5);
    expect(stats.timedNights, hasLength(1));
    expect(stats.regularity, isNull);
  });

  test('regularity wraps around midnight and bottoms out at three hours', () {
    final close = SleepStats([
      _night(25, bedtime: 1430, wake: 430),
      _night(26, bedtime: 10, wake: 450),
    ]);
    expect(close.regularity, closeTo(94.44, 0.01));
    final far = SleepStats([
      _night(25, bedtime: 1080, wake: 300),
      _night(26, bedtime: 0, wake: 660),
    ]);
    expect(far.regularity, 0);
    expect(far.efficiency, isNull);
  });
}
