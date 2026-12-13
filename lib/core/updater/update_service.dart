import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';

class GitHubRelease {
  final String tagName;
  final String name;
  final String body;
  final String htmlUrl;
  final List<GitHubAsset> assets;

  GitHubRelease({
    required this.tagName,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.assets,
  });

  factory GitHubRelease.fromJson(Map<String, dynamic> json) {
    return GitHubRelease(
      tagName: json['tag_name'] ?? '',
      name: json['name'] ?? '',
      body: json['body'] ?? '',
      htmlUrl: json['html_url'] ?? '',
      assets: (json['assets'] as List?)
              ?.map((e) => GitHubAsset.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }

  String get versionString => tagName.startsWith('v') ? tagName.substring(1) : tagName;

  /// Clean semantic version (e.g. "1.2.0" without build number "+18" or "v" prefix)
  String get cleanVersion {
    var v = tagName.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    if (v.contains('+')) {
      v = v.split('+')[0];
    }
    return v;
  }

  /// Clean display tag with "v" (e.g. "v1.2.0")
  String get displayTag => 'v$cleanVersion';
}

class GitHubAsset {
  final String name;
  final String browserDownloadUrl;
  final int size;

  GitHubAsset({
    required this.name,
    required this.browserDownloadUrl,
    this.size = 0,
  });

  factory GitHubAsset.fromJson(Map<String, dynamic> json) {
    return GitHubAsset(
      name: json['name'] ?? '',
      browserDownloadUrl: json['browser_download_url'] ?? '',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

enum UpdateCheckStatus {
  updateAvailable,
  upToDate,
  failed,
}

class UpdateCheckResult {
  final UpdateCheckStatus status;
  final GitHubRelease? release;
  final String? errorMessage;

  const UpdateCheckResult._({
    required this.status,
    this.release,
    this.errorMessage,
  });

  const UpdateCheckResult.updateAvailable(GitHubRelease release)
      : this._(status: UpdateCheckStatus.updateAvailable, release: release);

  const UpdateCheckResult.upToDate()
      : this._(status: UpdateCheckStatus.upToDate);

  const UpdateCheckResult.failed([String? errorMessage])
      : this._(status: UpdateCheckStatus.failed, errorMessage: errorMessage);

  bool get isUpdateAvailable => status == UpdateCheckStatus.updateAvailable;
  bool get isUpToDate => status == UpdateCheckStatus.upToDate;
  bool get isFailed => status == UpdateCheckStatus.failed;
}

typedef VersionInfoLoader = Future<({String version, String buildNumber})> Function();

class UpdateService {
  final String repoOwner = 'mgarg123';
  final String repoName = '1pass';
  final Dio _dio;
  final VersionInfoLoader _currentVersionLoader;

  UpdateService({
    Dio? dio,
    VersionInfoLoader? currentVersionLoader,
  })  : _dio = dio ?? Dio(),
        _currentVersionLoader = currentVersionLoader ?? _defaultVersionLoader;

  static Future<({String version, String buildNumber})> _defaultVersionLoader() async {
    final packageInfo = await PackageInfo.fromPlatform();
    return (version: packageInfo.version, buildNumber: packageInfo.buildNumber);
  }

  Future<UpdateCheckResult> checkForUpdateStatus() async {
    try {
      final response = await _dio.get(
        'https://api.github.com/repos/$repoOwner/$repoName/releases/latest',
        options: Options(
          headers: {'Accept': 'application/vnd.github.v3+json'},
        ),
      );

      if (response.statusCode == 200 && response.data is Map) {
        final release = GitHubRelease.fromJson(Map<String, dynamic>.from(response.data as Map));
        final isNewer = await _isNewerVersion(release.versionString);
        if (isNewer) {
          return UpdateCheckResult.updateAvailable(release);
        }
        return const UpdateCheckResult.upToDate();
      }

      return UpdateCheckResult.failed('Unexpected status code: ${response.statusCode}');
    } catch (e) {
      debugPrint('Failed to check for updates: $e');
      return UpdateCheckResult.failed(e.toString());
    }
  }

  Future<GitHubRelease?> checkForUpdates() async {
    final result = await checkForUpdateStatus();
    return result.release;
  }

  Future<bool> _isNewerVersion(String releaseVersion) async {
    final currentInfo = await _currentVersionLoader();
    return compareIsNewerVersion(
      currentInfo.version,
      currentInfo.buildNumber,
      releaseVersion,
    );
  }

  static bool compareIsNewerVersion(
    String currentVersion,
    String currentBuildNumber,
    String releaseVersion,
  ) {
    String stripPrefix(String v) {
      final trimmed = v.trim();
      if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
        return trimmed.substring(1);
      }
      return trimmed;
    }

    final cleanCurrent = stripPrefix(currentVersion);
    final cleanRelease = stripPrefix(releaseVersion);

    final currentSplit = cleanCurrent.split('+');
    final releaseSplit = cleanRelease.split('+');

    final currentParts = currentSplit[0].split('-')[0].split('.');
    final releaseParts = releaseSplit[0].split('-')[0].split('.');
    final maxLen = math.max(currentParts.length, releaseParts.length);

    for (var i = 0; i < maxLen; i++) {
      final current = i < currentParts.length ? (int.tryParse(currentParts[i]) ?? 0) : 0;
      final release = i < releaseParts.length ? (int.tryParse(releaseParts[i]) ?? 0) : 0;
      if (release > current) return true;
      if (release < current) return false;
    }

    final currentBuildStr = currentBuildNumber.isNotEmpty
        ? currentBuildNumber
        : (currentSplit.length > 1 ? currentSplit[1] : '');
    final currentBuild = currentBuildStr.isNotEmpty ? (int.tryParse(currentBuildStr) ?? 0) : 0;
    final releaseBuild = releaseSplit.length > 1 ? (int.tryParse(releaseSplit[1]) ?? 0) : 0;

    return releaseBuild > currentBuild;
  }

  GitHubAsset? getAssetForPlatform(GitHubRelease release) {
    String assetPrefix = '';
    if (Platform.isAndroid) assetPrefix = 'OnePass-Android-';
    if (Platform.isMacOS) assetPrefix = 'OnePass-macOS-';
    if (Platform.isWindows) assetPrefix = 'OnePass-Windows-';

    if (assetPrefix.isEmpty) return null;

    for (var asset in release.assets) {
      if (asset.name.startsWith(assetPrefix)) {
        return asset;
      }
    }
    return null;
  }

  String? getDownloadUrlForPlatform(GitHubRelease release) {
    return getAssetForPlatform(release)?.browserDownloadUrl;
  }
}
