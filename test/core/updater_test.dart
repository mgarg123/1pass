import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_pass/core/updater/update_service.dart';

void main() {
  group('UpdateService & GitHubRelease tests', () {
    test('cleanVersion strips build number and leading v', () {
      final r1 = GitHubRelease(
        tagName: 'v1.2.0+18',
        name: 'Release 1.2.0',
        body: 'Notes',
        htmlUrl: 'https://example.com',
        assets: [],
      );
      expect(r1.cleanVersion, '1.2.0');
      expect(r1.displayTag, 'v1.2.0');

      final r2 = GitHubRelease(
        tagName: '1.3.1+99',
        name: 'Release 1.3.1',
        body: '',
        htmlUrl: 'https://example.com',
        assets: [],
      );
      expect(r2.cleanVersion, '1.3.1');
      expect(r2.displayTag, 'v1.3.1');

      final r3 = GitHubRelease(
        tagName: 'v2.0.0',
        name: 'Major Release',
        body: '',
        htmlUrl: 'https://example.com',
        assets: [],
      );
      expect(r3.cleanVersion, '2.0.0');
      expect(r3.displayTag, 'v2.0.0');
    });

    test('GitHubAsset parses size from JSON correctly', () {
      final asset = GitHubAsset.fromJson({
        'name': 'OnePass-Android-v1.2.0.apk',
        'browser_download_url': 'https://download.example.com/app.apk',
        'size': 45678901,
      });

      expect(asset.name, 'OnePass-Android-v1.2.0.apk');
      expect(asset.browserDownloadUrl, 'https://download.example.com/app.apk');
      expect(asset.size, 45678901);
    });

    test('compareIsNewerVersion handles differing segment counts and builds', () {
      expect(UpdateService.compareIsNewerVersion('1.2', '', '1.2.1'), isTrue);
      expect(UpdateService.compareIsNewerVersion('1.2.1', '', '1.2'), isFalse);
      expect(UpdateService.compareIsNewerVersion('1.2', '', '1.2.0'), isFalse);
      expect(UpdateService.compareIsNewerVersion('1.2.0', '', '1.2.0.1'), isTrue);
      expect(UpdateService.compareIsNewerVersion('1.9.9', '', 'v1.10'), isTrue);
      expect(UpdateService.compareIsNewerVersion('1.2.0', '18', 'v1.2.0+19'), isTrue);
      expect(UpdateService.compareIsNewerVersion('1.2.0', '18', 'v1.2.0+18'), isFalse);
    });

    test('checkForUpdateStatus distinguishes updateAvailable, upToDate, and failed', () async {
      final newerDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'tag_name': 'v1.3.0+25',
                    'name': '1Pass v1.3.0',
                    'body': 'Notes',
                    'html_url': 'https://example.com',
                    'assets': <Map<String, dynamic>>[],
                  },
                ),
              );
            },
          ),
        );

      final newerService = UpdateService(
        dio: newerDio,
        currentVersionLoader: () async => (version: '1.2.2', buildNumber: '20'),
      );
      final newerResult = await newerService.checkForUpdateStatus();
      expect(newerResult.status, UpdateCheckStatus.updateAvailable);
      expect(newerResult.isUpdateAvailable, isTrue);
      expect(newerResult.release?.cleanVersion, '1.3.0');

      final sameService = UpdateService(
        dio: newerDio,
        currentVersionLoader: () async => (version: '1.3.0', buildNumber: '25'),
      );
      final upToDateResult = await sameService.checkForUpdateStatus();
      expect(upToDateResult.status, UpdateCheckStatus.upToDate);
      expect(upToDateResult.isUpToDate, isTrue);
      expect(upToDateResult.release, isNull);

      final errorDio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.connectionError,
                  message: 'No internet',
                ),
              );
            },
          ),
        );

      final failedService = UpdateService(
        dio: errorDio,
        currentVersionLoader: () async => (version: '1.2.2', buildNumber: '20'),
      );
      final failedResult = await failedService.checkForUpdateStatus();
      expect(failedResult.status, UpdateCheckStatus.failed);
      expect(failedResult.isFailed, isTrue);
      expect(failedResult.release, isNull);
    });
  });
}
