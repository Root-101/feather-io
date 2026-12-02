import 'package:console/app_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../support/fixtures.dart';

class _MockClient extends Mock implements OverviewClient {}

void main() {
  late _MockClient client;
  late OverviewRepo repo;

  setUp(() {
    client = _MockClient();
    repo = OverviewRepo(client);
  });

  // As the service answers them (docs/api.md)
  final statsJson = <String, dynamic>{
    'bucket': null,
    'at': '2026-12-01T10:22:35.000Z',
    'slot_seconds': 2,
    'uploads_in_progress': 3,
    'downloads_in_progress': 1,
    'bytes_in': [0, 2048],
    'bytes_out': [1024, 0],
    'requests': [4, 10],
    'activity': [
      <String, dynamic>{
        'at': '2026-12-01T10:22:31.000Z',
        'operation': 'upload',
        'bucket': 'backups',
        'key': 'nas/db.tar.zst',
        'size_bytes': 1932735283,
        'objects': null,
        'actor': 'access_key',
        'actor_name': 'Backups NAS',
      },
      <String, dynamic>{
        'at': '2026-12-01T10:20:00.000Z',
        'operation': 'delete',
        'bucket': 'tests',
        'key': null,
        'size_bytes': null,
        'objects': 340,
        'actor': 'root_key',
        'actor_name': null,
      },
    ],
    'service': <String, dynamic>{
      'version': '1.4.0',
      'started_at': '2026-11-19T06:12:00.000Z',
      'uptime_seconds': 3725,
      'memory_bytes': 90177536,
      'database_bytes': 14889779,
    },
  };
  final historyJson = <String, dynamic>{
    'bucket': 'backups',
    'range': '7d',
    'step_seconds': 3600,
    'points': [
      <String, dynamic>{
        'start': '2026-12-01T10:00:00.000Z',
        'uploads': 31,
        'bytes_in': 412316860,
        'downloads': 58,
        'bytes_out': 96468992,
        'deletes': 4,
        'requests': 436,
        'errors': 2,
      },
    ],
    'totals': <String, dynamic>{
      'uploads': 2140,
      'bytes_in': 19756849562,
      'downloads': 5310,
      'bytes_out': 6657199308,
      'deletes': 312,
      'requests': 41800,
      'errors': 14,
    },
    'storage': <String, dynamic>{
      'objects': 48210,
      'size_bytes': 198212741530,
      'buckets': 5,
      'largest': [
        <String, dynamic>{
          'name': 'backups',
          'objects': 3210,
          'size_bytes': 130352250880,
        },
      ],
      'pending_uploads': 3,
    },
  };

  group('OverviewRepo', () {
    test('Maps what is happening now', () async {
      when(
        () => client.getStats(
          bucket: any(named: 'bucket'),
          token: any(named: 'token'),
        ),
      ).thenAnswer((_) async => StatsResponse.fromJson(statsJson));

      final stats = await repo.getStats(bucket: 'backups', token: 'jwt');
      verify(() => client.getStats(bucket: 'backups', token: 'jwt'));
      expect(stats.slotSeconds, 2);
      expect(stats.uploadsInProgress, 3);
      expect(stats.downloadsInProgress, 1);
      expect(stats.bytesIn, [0, 2048]);
      expect(stats.perSecond(stats.bytesIn), [0, 1024]);
      expect(stats.requests, [4, 10]);
      expect(stats.service.version, '1.4.0');
      expect(stats.service.uptime, const Duration(seconds: 3725));
      expect(stats.service.memoryBytes, 90177536);

      final upload = stats.activity.first;
      expect(upload.operation, ActivityOperation.upload);
      expect(upload.at.isUtc, isFalse);
      expect(upload.at.toUtc(), DateTime.utc(2026, 12, 1, 10, 22, 31));
      expect(upload.key, 'nas/db.tar.zst');
      expect(upload.sizeBytes, 1932735283);
      expect(upload.actor, ActivityActor.accessKey);
      expect(upload.actorName, 'Backups NAS');
      final deleted = stats.activity.last;
      expect(deleted.operation, ActivityOperation.delete);
      expect(deleted.key, isNull);
      expect(deleted.objects, 340);
      expect(deleted.actor, ActivityActor.rootKey);
    });

    test('Maps the history of a range', () async {
      when(
        () => client.getHistory(
          range: any(named: 'range'),
          bucket: any(named: 'bucket'),
          token: any(named: 'token'),
        ),
      ).thenAnswer((_) async => StatsHistoryResponse.fromJson(historyJson));

      final history = await repo.getHistory(
        range: OverviewRange.week,
        bucket: 'backups',
        token: 'jwt',
      );
      verify(
        () => client.getHistory(range: '7d', bucket: 'backups', token: 'jwt'),
      );
      expect(history.range, OverviewRange.week);
      expect(history.step, const Duration(hours: 1));
      expect(
        history.points.single.start.toUtc(),
        DateTime.utc(2026, 12, 1, 10),
      );
      expect(history.points.single.counters.bytesIn, 412316860);
      expect(history.points.single.counters.errors, 2);
      expect(history.totals.uploads, 2140);
      expect(history.totals.requests, 41800);
      expect(history.storage.sizeBytes, 198212741530);
      expect(history.storage.buckets, 5);
      expect(history.storage.largest.single.name, 'backups');
      expect(history.storage.pendingUploads, 3);
    });

    test('Throws the errors of the service converted', () async {
      when(
        () => client.getStats(
          bucket: any(named: 'bucket'),
          token: any(named: 'token'),
        ),
      ).thenThrow(
        httpError(404, {
          'detail': 'The bucket "nope" does not exist.',
          'code': 'NoSuchBucket',
        }),
      );
      await expectLater(
        repo.getStats(bucket: 'nope'),
        throwsA(
          isA<GlobalException>().having(
            (e) => e.hasCode('NoSuchBucket'),
            'code',
            isTrue,
          ),
        ),
      );
    });
  });
}
