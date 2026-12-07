import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/common/json_cache.dart';
import 'package:valo_companion/stats/archive.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/model.dart';

import '../support/temp_dir.dart';

MatchLine _line(
  String id, {
  DateTime? start,
  MatchOutcome outcome = MatchOutcome.win,
  int kills = 18,
}) =>
    MatchLine(
      matchId: id,
      start: start ?? DateTime.utc(2026, 11, 20),
      queueId: 'competitive',
      seasonId: 'act-1',
      mapId: '/Game/Maps/Ascent/Ascent',
      agentId: 'jett',
      outcome: outcome,
      roundsPlayed: 20,
      roundsWon: 13,
      roundsLost: 7,
      kills: kills,
      deaths: 12,
      assists: 4,
      score: 4000,
      damage: 2500,
      headshots: 10,
      bodyshots: 20,
      legshots: 2,
      firstKills: 2,
      firstDeaths: 1,
      kastRounds: 15,
      plants: 1,
      defuses: 1,
    );

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('archive_test'));
  tearDown(() => deleteTempDir(dir));

  test('load returns empty maps when missing or corrupt', () async {
    final archive = MatchArchive(dir.path, 'puuid-1');
    var loaded = await archive.load();
    expect(loaded.$1, isEmpty);
    expect(loaded.$2, isEmpty);

    await archive.indexFile.parent.create(recursive: true);
    await archive.indexFile.writeAsString('{not valid json');
    loaded = await archive.load();
    expect(loaded.$1, isEmpty);
    expect(loaded.$2, isEmpty);

    await archive.indexFile.writeAsString('[1, 2, 3]');
    loaded = await archive.load();
    expect(loaded.$1, isEmpty);
    expect(loaded.$2, isEmpty);
  });

  test('save writes index.json without owner wrapper and round-trips lines and history', () async {
    final archive = MatchArchive(dir.path, 'puuid-1');
    final t = DateTime.utc(2026, 11, 24, 10);
    final line = _line('m-1', start: t);
    final hist = QueueHistory(fetchedAt: t, ids: ['m-1'], starts: [t.millisecondsSinceEpoch]);

    await archive.save({'m-1': line}, {'competitive': hist});

    expect(archive.indexFile.path, endsWith('/match_archive/puuid-1/index.json'));
    final raw = jsonDecode(await archive.indexFile.readAsString()) as Map<String, dynamic>;
    expect(raw.keys, unorderedEquals(['lines', 'history']));
    expect(raw.containsKey('owner'), isFalse);

    final (loadedLines, loadedHistory) = await archive.load();
    expect(loadedLines, {'m-1': line});
    expect(loadedHistory['competitive']!.fetchedAt, t);
    expect(loadedHistory['competitive']!.ids, ['m-1']);
    expect(loadedHistory['competitive']!.starts, [t.millisecondsSinceEpoch]);
  });

  test('save merges with existing disk data and concurrent saves do not lose writes', () async {
    final archive = MatchArchive(dir.path, 'puuid-1');
    final t1 = DateTime.utc(2026, 11, 20);
    final t2 = DateTime.utc(2026, 11, 21);

    await archive.save(
      {'m-1': _line('m-1', kills: 10)},
      {'competitive': QueueHistory(fetchedAt: t2, ids: ['m-1'], starts: [t2.millisecondsSinceEpoch])},
    );

    // Concurrent saves: one adds unrated, one adds m-2 and attempts to save an older competitive history.
    await Future.wait([
      archive.save(
        {'m-2': _line('m-2', kills: 20)},
        {'competitive': QueueHistory(fetchedAt: t1, ids: ['old'], starts: [t1.millisecondsSinceEpoch])},
      ),
      archive.save(
        {'m-3': _line('m-3', kills: 30)},
        {'unrated': QueueHistory(fetchedAt: t2, ids: ['m-3'], starts: [t2.millisecondsSinceEpoch])},
      ),
    ]);

    final (lines, history) = await archive.load();
    expect(lines.keys, unorderedEquals(['m-1', 'm-2', 'm-3']));
    expect(history['competitive']!.fetchedAt, t2);
    expect(history['competitive']!.ids, ['m-1']);
    expect(history['unrated']!.ids, ['m-3']);
  });

  test('clear deletes only the current account folder including nested files', () async {
    final a = MatchArchive(dir.path, 'puuid-a');
    final b = MatchArchive(dir.path, 'puuid-b');
    await a.save({'m-a': _line('m-a')}, const {});
    await b.save({'m-b': _line('m-b')}, const {});

    // Simulate a cached match detail file under puuid-a/details/.
    final detail = File('${a.dir.path}/details/m-a.json');
    await detail.parent.create(recursive: true);
    await detail.writeAsString('{"v":1}');

    await a.clear();

    expect(a.dir.existsSync(), isFalse);
    expect(detail.existsSync(), isFalse);
    expect(b.dir.existsSync(), isTrue);
    final (bLines, _) = await b.load();
    expect(bLines.keys, ['m-b']);

    // Clearing a non-existent folder is a safe no-op.
    await a.clear();
  });

  group('migrateLegacy', () {
    test('merges v0.3.2 matches.json into owner index, deletes legacy file, and is idempotent', () async {
      final t = DateTime.utc(2026, 11, 20);
      final legacyLineJson = _line('m-legacy', start: t, outcome: MatchOutcome.draw).toJson()
        ..remove('outcome')
        ..['won'] = false
        ..['roundsWon'] = 13
        ..['roundsLost'] = 13;

      final legacyFile = File('${dir.path}/matches.json');
      await JsonCache(legacyFile).write(CacheEntry(
        owner: 'puuid-a',
        fetchedAt: t,
        expiresAt: null,
        data: {
          'lines': {'m-legacy': legacyLineJson},
          'history': {
            'competitive': {
              'fetchedAt': t.toIso8601String(),
              'ids': ['m-legacy'],
              'starts': [t.millisecondsSinceEpoch],
            },
          },
        },
      ));

      await MatchArchive.migrateLegacy(dir.path);

      expect(legacyFile.existsSync(), isFalse);
      final archive = MatchArchive(dir.path, 'puuid-a');
      final (lines, history) = await archive.load();
      expect(lines.keys, ['m-legacy']);
      expect(lines['m-legacy']!.outcome, MatchOutcome.draw);
      expect(history['competitive']!.ids, ['m-legacy']);

      final bytesAfterFirstRun = await archive.indexFile.readAsString();

      // Second run changes nothing.
      await MatchArchive.migrateLegacy(dir.path);
      expect(await archive.indexFile.readAsString(), bytesAfterFirstRun);
    });

    test('recovers cleanly after a crash between merge and delete', () async {
      final tOld = DateTime.utc(2026, 11, 19);
      final tNew = DateTime.utc(2026, 11, 20);
      final archive = MatchArchive(dir.path, 'puuid-a');
      final existingUpdatedLine = _line('m-1', start: tNew, outcome: MatchOutcome.loss, kills: 25);

      // Simulate index.json already having m-1 (updated) and newer history, while matches.json still exists.
      await archive.save(
        {'m-1': existingUpdatedLine},
        {'competitive': QueueHistory(fetchedAt: tNew, ids: ['m-1'], starts: [tNew.millisecondsSinceEpoch])},
      );

      final legacyFile = File('${dir.path}/matches.json');
      await JsonCache(legacyFile).write(CacheEntry(
        owner: 'puuid-a',
        fetchedAt: tOld,
        expiresAt: null,
        data: {
          'lines': {
            'm-1': _line('m-1', start: tOld, outcome: MatchOutcome.win, kills: 10).toJson(),
            'm-2': _line('m-2', start: tOld, outcome: MatchOutcome.win, kills: 15).toJson(),
          },
          'history': {
            'competitive': {
              'fetchedAt': tOld.toIso8601String(),
              'ids': ['m-1', 'm-2'],
              'starts': [tOld.millisecondsSinceEpoch, tOld.millisecondsSinceEpoch],
            },
          },
        },
      ));

      await MatchArchive.migrateLegacy(dir.path);

      expect(legacyFile.existsSync(), isFalse);
      final (lines, history) = await archive.load();
      expect(lines.keys, unorderedEquals(['m-1', 'm-2']));
      // Existing archive entry was preserved (putIfAbsent for legacy lines).
      expect(lines['m-1']!.kills, 25);
      expect(lines['m-2']!.kills, 15);
      // Newer fetchedAt history was preserved.
      expect(history['competitive']!.fetchedAt, tNew);
      expect(history['competitive']!.ids, ['m-1']);

      final bytesAfterRecovery = await archive.indexFile.readAsString();
      await MatchArchive.migrateLegacy(dir.path);
      expect(await archive.indexFile.readAsString(), bytesAfterRecovery);
    });

    test('deletes unreadable or corrupt matches.json', () async {
      final legacyFile = File('${dir.path}/matches.json');
      await legacyFile.writeAsString('{corrupt');
      await MatchArchive.migrateLegacy(dir.path);
      expect(legacyFile.existsSync(), isFalse);

      await legacyFile.writeAsString(jsonEncode({'owner': '', 'fetchedAt': DateTime.utc(2026).toIso8601String(), 'data': <String, Object?>{}}));
      await MatchArchive.migrateLegacy(dir.path);
      expect(legacyFile.existsSync(), isFalse);
    });
  });

  group('detail storage', () {
    test('saveDetail writes atomically and round-trips through loadDetail and hasDetail', () async {
      final archive = MatchArchive(dir.path, 'puuid-1');
      final raw = jsonDecode(File('test/fixtures/riot/match_details_regulation.json').readAsStringSync())
          as Map<String, dynamic>;
      final detail = parseMatchDetail(raw)!;

      expect(await archive.hasDetail(detail.matchId), isFalse);
      expect(await archive.loadDetail(detail.matchId), isNull);

      await archive.saveDetail(detail);

      expect(await archive.hasDetail(detail.matchId), isTrue);
      expect(archive.detailFile(detail.matchId).path, endsWith('/match_archive/puuid-1/details/${detail.matchId}.json'));
      expect(await archive.loadDetail(detail.matchId), equals(detail));
    });

    test('loadDetail returns null for corrupt JSON or a different schema version', () async {
      final archive = MatchArchive(dir.path, 'puuid-1');
      final file = archive.detailFile('m-bad');
      await file.parent.create(recursive: true);

      await file.writeAsString('{corrupt');
      expect(await archive.hasDetail('m-bad'), isTrue);
      expect(await archive.loadDetail('m-bad'), isNull);

      final raw = jsonDecode(File('test/fixtures/riot/match_details_surrender.json').readAsStringSync())
          as Map<String, dynamic>;
      final json = parseMatchDetail(raw)!.toJson()..['v'] = 2;
      await file.writeAsString(jsonEncode(json));
      expect(await archive.loadDetail('m-bad'), isNull);
    });

    test('concurrent save with DetailState.none does not overwrite saved or gone detail state on disk', () async {
      final archive = MatchArchive(dir.path, 'puuid-1');
      await archive.save({'m-1': _line('m-1').withDetailState(DetailState.saved)}, const {});
      await archive.save({'m-1': _line('m-1'), 'm-2': _line('m-2')}, const {});

      final (lines, _) = await archive.load();
      expect(lines['m-1']!.detail, DetailState.saved);
      expect(lines['m-2']!.detail, DetailState.none);
    });

    test('rejects path traversal segments in puuid and matchId', () async {
      final archive = MatchArchive(dir.path, 'puuid-1');
      expect(await archive.hasDetail('../escape'), isFalse);
      expect(await archive.loadDetail('a/b'), isNull);

      final raw = jsonDecode(File('test/fixtures/riot/match_details_regulation.json').readAsStringSync())
          as Map<String, dynamic>;
      final bad = MatchDetail.fromJson(parseMatchDetail(raw)!.toJson()..['id'] = '../escape')!;
      expect(() => archive.saveDetail(bad), throwsArgumentError);

      final outside = File('${dir.path}/keep.txt')..writeAsStringSync('keep');
      await MatchArchive(dir.path, '..').clear();
      expect(outside.existsSync(), isTrue);
    });

    test('load skips corrupt index entries without dropping valid matches', () async {
      final archive = MatchArchive(dir.path, 'puuid-1');
      await archive.indexFile.parent.create(recursive: true);
      await archive.indexFile.writeAsString(jsonEncode({
        'lines': {
          'ok': _line('ok').toJson(),
          'bad': {'matchId': 123},
        },
        'history': {
          'competitive': {
            'fetchedAt': DateTime.utc(2026, 11, 24).toIso8601String(),
            'ids': ['ok', 99],
            'starts': [1000, 'bad'],
          },
        },
      }));

      final (lines, history) = await archive.load();
      expect(lines.keys, ['ok']);
      expect(history['competitive']!.ids, ['ok']);
      expect(history['competitive']!.starts, [1000]);
    });
  });
}
