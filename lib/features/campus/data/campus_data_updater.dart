import '../domain/campus.dart';
import 'campus_data_cache.dart';
import 'campus_remote_fetcher.dart';

sealed class CampusRemoteUpdateResult {
  const CampusRemoteUpdateResult();
}

final class CampusRemoteNotModified extends CampusRemoteUpdateResult {
  const CampusRemoteNotModified();
}

final class CampusRemoteUpdated extends CampusRemoteUpdateResult {
  const CampusRemoteUpdated({required this.dataset, this.etag});

  final CampusDataset dataset;
  final String? etag;
}

final class CampusRemoteFailed extends CampusRemoteUpdateResult {
  const CampusRemoteFailed();
}

/// 拉远程校区数据 → 校验 → 写缓存。任何异常都归一化为 [CampusRemoteFailed]。
class CampusDataUpdater {
  const CampusDataUpdater({
    required this.fetcher,
    this.cache = const CampusDataCache(),
  });

  final CampusRemoteFetcher fetcher;
  final CampusDataCache cache;

  Future<CachedCampusData?> readCache() async {
    try {
      return await cache.read();
    } catch (_) {
      return null;
    }
  }

  /// 清除远程校区数据缓存与 ETag（清除本地数据用）。
  Future<void> clearCache() async {
    try {
      await cache.clear();
    } catch (_) {
      // 缓存清理失败不阻塞其它本地数据清除。
    }
  }

  /// [minimumUpdatedAt] 用于防止旧版本远程数据把本机更新的数据降级：
  /// 远程 `updated_at` 严格早于该值时视为无需更新，不写缓存。
  Future<CampusRemoteUpdateResult> refresh({
    String? knownEtag,
    String? minimumUpdatedAt,
  }) async {
    try {
      final fetched = await fetcher.fetch(etag: knownEtag);
      switch (fetched) {
        case CampusFetchNotModified():
          return const CampusRemoteNotModified();
        case CampusFetchUpdated(:final body, :final etag):
          final dataset = CampusDataset.decode(body);
          if (minimumUpdatedAt != null &&
              minimumUpdatedAt.isNotEmpty &&
              dataset.updatedAt.compareTo(minimumUpdatedAt) < 0) {
            return const CampusRemoteNotModified();
          }
          await cache.write(body: body, etag: etag);
          return CampusRemoteUpdated(dataset: dataset, etag: etag);
      }
    } catch (_) {
      return const CampusRemoteFailed();
    }
  }
}
