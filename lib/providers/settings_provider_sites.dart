part of 'settings_provider.dart';

/// [SettingsProvider] 的站点 / 版块 / 站点切换与积分公式相关写操作
extension SettingsSites on SettingsProvider {
  // ==================== 站点管理 ====================

  Future<void> addSite(Site site) async {
    _sites.add(site);
    await _persistSites();
  }

  Future<void> deleteSite(int index) async {
    if (index < 0 || index >= _sites.length) return;
    // 内置默认站点（MT / 52）不可删除，UI 未拦截时也不允许落库
    if (SiteConfig.isDefaultSite(_sites[index])) return;
    // 删除当前站点 = 换站：编辑器/后台草稿活跃时不允许（入口已提示，这里兜底）
    if (index == _currentSiteIndex && EditorActivity.isActive) {
      AppLogger.w('SETTINGS', '编辑器活跃，已阻止删除当前站点');
      return;
    }
    _sites.removeAt(index);
    if (_currentSiteIndex >= _sites.length) {
      _currentSiteIndex = _sites.length - 1;
    }
    await _persistSites();
  }

  Future<void> updateSite(int index, Site site) async {
    if (index < 0 || index >= _sites.length) return;
    // 修改当前站点域名 = 换站：编辑器/后台草稿活跃时不允许（入口已提示，这里兜底）
    if (index == _currentSiteIndex &&
        site.host != _sites[index].host &&
        EditorActivity.isActive) {
      AppLogger.w('SETTINGS', '编辑器活跃，已阻止修改当前站点域名');
      return;
    }
    _sites[index] = site;
    if (index == _currentSiteIndex) {
      final idx = SiteStore.instance.sites.indexWhere(
        (s) => s.host == site.host,
      );
      if (idx >= 0) SiteStore.instance.switchTo(idx);
    }
    await _persistSites();
  }

  Future<void> setSiteUA(String userAgent) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final old = _sites[idx];
    _sites[idx] = old.copyWith(userAgent: userAgent);
    SiteStore.instance.switchTo(idx);
    await _persistSites();
  }

  /// 设置当前站点的头像 URL 模板，空字符串恢复默认 API 方案
  Future<void> setSiteAvatarTemplate(String template) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final t = template.trim();
    _sites[idx] = _sites[idx].copyWith(
      avatarTemplate: t,
      clearAvatarTemplate: t.isEmpty,
    );
    SiteStore.instance.switchTo(idx);
    await _persistSites();
  }

  Future<void> replaceSites(List<Site> newSites) async {
    _sites = List.from(newSites);
    await _persistSites();
  }

  /// 从默认配置（sites.json）同步站点列表。
  ///
  /// - 已存在（按 [Site.baseUrl] 匹配）的站点：覆盖为默认配置，保留 forums / defaultForumOrder
  /// - 缺失的内置站点：追加到列表末尾（例如应用更新后新增的默认站点）
  /// - 自定义添加的站点：不受影响
  /// 返回发生变化的站点数量。
  Future<int> restoreDefaultSites() async {
    final defaults = SiteConfig.defaultSites();
    if (defaults.isEmpty) return 0;
    var count = 0;
    // 覆盖已存在的内置站点
    for (var i = 0; i < _sites.length; i++) {
      final current = _sites[i];
      Site? def;
      for (final d in defaults) {
        if (d.baseUrl == current.baseUrl) {
          def = d;
          break;
        }
      }
      if (def == null) continue;
      _sites[i] = current.copyWith(
        name: def.name,
        loginPagePath: def.loginPagePath,
        userAgent: def.userAgent,
        avatarTemplate: def.avatarTemplate,
        clearAvatarTemplate: def.avatarTemplate == null,
        charset: def.charset,
      );
      count++;
    }
    // 追加缺失的内置站点
    final existing = _sites.map((s) => s.baseUrl).toSet();
    for (final d in defaults) {
      if (existing.contains(d.baseUrl)) continue;
      _sites.add(
        Site(
          name: d.name,
          baseUrl: d.baseUrl,
          loginPagePath: d.loginPagePath,
          forums: {},
          defaultForumOrder: [],
          userAgent: d.userAgent,
          avatarTemplate: d.avatarTemplate,
          charset: d.charset,
        ),
      );
      count++;
    }
    await _persistSites();
    return count;
  }

  // ==================== 版块管理 ====================

  Future<void> addForum(String fid, String name) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final old = _sites[idx];
    final newForums = Map<String, String>.from(old.forums)..[fid] = name;
    final newOrder = List<String>.from(old.defaultForumOrder)..add(fid);
    _sites[idx] = old.copyWith(forums: newForums, defaultForumOrder: newOrder);
    await _persistSites();
  }

  Future<void> removeForum(String fid) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final old = _sites[idx];
    final newForums = Map<String, String>.from(old.forums)..remove(fid);
    final newOrder = List<String>.from(old.defaultForumOrder)..remove(fid);
    _sites[idx] = old.copyWith(forums: newForums, defaultForumOrder: newOrder);
    await _persistSites();
  }

  Future<void> moveForum(int oldIndex, int newIndex) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final order = List<String>.from(_sites[idx].defaultForumOrder);
    if (oldIndex < 0 || oldIndex >= order.length) return;
    if (newIndex < 0 || newIndex >= order.length) return;
    final moved = order.removeAt(oldIndex);
    order.insert(newIndex, moved);
    _sites[idx] = _sites[idx].copyWith(defaultForumOrder: order);
    await _persistSites();
  }

  Future<void> renameForum(String fid, String newName) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final old = _sites[idx];
    final newForums = Map<String, String>.from(old.forums)..[fid] = newName;
    _sites[idx] = old.copyWith(
      forums: newForums,
      defaultForumOrder: List.from(old.defaultForumOrder),
    );
    await _persistSites();
  }

  Future<void> replaceForums(Map<String, String> newForums) async {
    final idx = _currentSiteIndex;
    if (idx < 0 || idx >= _sites.length) return;
    final old = _sites[idx];
    final newOrder = old.defaultForumOrder
        .where((fid) => newForums.containsKey(fid))
        .toList();
    for (final fid in newForums.keys) {
      if (!newOrder.contains(fid)) newOrder.add(fid);
    }
    _sites[idx] = old.copyWith(
      forums: Map.from(newForums),
      defaultForumOrder: newOrder,
    );
    await _persistSites();
  }

  Future<void> _persistSites() async {
    final prevHosts = SiteStore.instance.sites.map((s) => s.host).toSet();
    final prevSig = _sitesSignature(SiteStore.instance.sites);
    SiteStore.instance.replaceSites(_sites);
    SiteStore.instance.switchTo(_currentSiteIndex.clamp(0, _sites.length - 1));
    // 内存状态已更新：先通知 UI，再落盘。持久化慢 / 异常不应让界面停在旧数据。
    _notify();
    await _db.setSitesRaw(jsonEncode(_sites.map((s) => s.toJson()).toList()));

    // 站点设置文档：新站点补默认值，删除的站点级联清理
    final nextHosts = _sites.map((s) => s.host).toSet();
    for (final host in nextHosts) {
      // 新增站点也要加载已存在的站点设置文档（如导入设置后尚未配置的站点）
      await _settings.loadSite(host);
    }
    for (final host in prevHosts.difference(nextHosts)) {
      await _settings.deleteSite(host);
    }

    // 站点增删 / 域名变更 → 重建跨站会话（新站点也要有"默认账号 / 游客"作用域 Dio）。
    // 只有站点集合变了才重建：板块排序等纯 UI 配置不动它会话缓存。
    if (_sitesSignature(_sites) != prevSig) {
      await SessionRegistry.instance.reloadAll();
    }
    await _persistApp();
  }

  String _sitesSignature(List<Site> sites) =>
      sites.map((s) => '${s.host}|${s.baseUrl}').join(',');

  // ==================== 站点切换 ====================

  Future<void> switchSite(int index) async {
    if (index == _currentSiteIndex) return;
    _currentSiteIndex = index;
    await _persistApp();
    _notify();
  }

  Future<void> setCreditFormula(String formula) =>
      _updateCurrentSite((s) => s.copyWith(creditFormula: formula));

  Future<String?> fetchAndUpdateFormula() async {
    try {
      final result = await credit_api.fetch(ApiService().dio);
      if (result['success'] == true && result['formula'] != null) {
        final formula = result['formula'] as String;
        await setCreditFormula(formula);
        return formula;
      }
      return null;
    } catch (e) {
      AppLogger.w('SETTINGS', 'fetch formula error: $e');
      return null;
    }
  }
}
