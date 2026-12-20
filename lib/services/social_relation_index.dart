import 'package:flutter/foundation.dart';
import 'package:mtbbs/core/utils/db/social_database.dart';
import 'package:mtbbs/core/utils/db/social_policy.dart';
import 'package:mtbbs/models/social_library.dart';

/// 本地资料库的关系索引（只读缓存）：`uid → {关注 / 粉丝 / 好友}`。
///
/// 为什么要有它：徽章会出现在**列表**里（帖子页一页最多 20 个楼层），
/// 若每个卡片都自己查库，就是每帧 20 次 IO + 每次全表扫描。
/// 这里把「当前 `host + viewer` 的全部关系」一次读进内存，之后查询是 O(1)：
///
/// - 首次渲染时懒加载（`ensureLoaded`），同一作用域内只读一次；
/// - 写入 / 清理 / 切站 / 切账号后 `invalidate()`，下次渲染按需重载；
/// - **命中不到只代表"本地不知道"**，不代表"不是好友"（后台补全可关闭、允许偏差，
///   见 `docs/30`），所以调用方只能"有则显示"，不能反向判断。
class SocialRelationIndex extends ChangeNotifier {
  SocialRelationIndex._();

  static final SocialRelationIndex instance = SocialRelationIndex._();

  String _key = '';
  Map<String, Set<SocialListType>> _byUid = const {};
  bool _ready = false;
  Future<void>? _loading;

  /// 失效代数：加载期间被 `invalidate()` 过，则丢弃这次结果
  int _generation = 0;

  static String _keyOf(String host, String viewer) => '$host|$viewer';

  bool isReadyFor({required String host, required String viewerUid}) {
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return false;
    return _ready && _key == _keyOf(host, viewer);
  }

  /// 已加载的关系集合；未就绪 / 未命中 / 游客返回空集（可安全用于渲染）。
  Set<SocialListType> relationsOf({
    required String host,
    required String viewerUid,
    required String uid,
  }) {
    if (uid.isEmpty || !isReadyFor(host: host, viewerUid: viewerUid)) {
      return const {};
    }
    return _byUid[uid] ?? const {};
  }

  /// 确保当前作用域的关系已载入（幂等；并发调用共享同一次读取）。
  Future<void> ensureLoaded({
    required String host,
    required String viewerUid,
  }) async {
    final viewer = socialViewerTag(viewerUid);
    if (viewer == 'guest' || host.isEmpty) return;
    final key = _keyOf(host, viewer);
    if (_ready && _key == key) return;

    final pending = _loading;
    if (pending != null) {
      await pending;
      if (_ready && _key == key) return;
    }
    final gen = _generation;
    final future = _load(key: key, host: host, viewer: viewer, gen: gen);
    _loading = future;
    try {
      await future;
    } finally {
      if (identical(_loading, future)) _loading = null;
    }
  }

  Future<void> _load({
    required String key,
    required String host,
    required String viewer,
    required int gen,
  }) async {
    final edges = await SocialDatabase.instance.loadEdges(
      host: host,
      viewer: viewer,
    );
    // 读取期间作用域又变了：这次结果作废，交给下一次渲染重载
    if (gen != _generation) return;

    final byUid = <String, Set<SocialListType>>{};
    for (final edge in edges) {
      if (!edge.type.isUserList || !edge.active || edge.target.isEmpty) {
        continue;
      }
      byUid.putIfAbsent(edge.target, () => <SocialListType>{}).add(edge.type);
    }
    _key = key;
    _byUid = byUid;
    _ready = true;
    notifyListeners();
  }

  /// 作废缓存（写入 / 清理 / 失败恢复后调用）。
  void invalidate() {
    _generation++;
    _ready = false;
    _key = '';
    _byUid = const {};
    notifyListeners();
  }
}
