import 'dart:io' show Directory, Platform;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:mtbbs/config/site_config.dart';

/// 应用文件路径集中管理
///
/// 所有磁盘路径统一由此类提供，避免各模块各自调用 [getApplicationSupportDirectory] /
/// [getTemporaryDirectory] / [Directory.systemTemp] 导致路径散落。
///
/// **⚠️ 禁止使用 [getApplicationDocumentsDirectory] 存储 App 数据**
/// 该 API 在 Windows 上返回用户的 Documents 文件夹（公共路径），
/// 所有 App 内部数据应使用 [getApplicationSupportDirectory]（应用私有目录）。
///
/// 目录结构：
/// ```
/// {appDataDir}/                 ← 见 [appDataDir]
///   cookies/{host}/              — CookieJar 持久化（游客）
///   cookies/{host}/{account}/    — CookieJar 持久化（登录用户）
///   mtbbs.sembast                — sembast 数据库（纯 Dart，无需原生依赖）
///
/// {tempDir}/                    ← getTemporaryDirectory()
///   emoji_cache/                 — CacheManager 表情
///   avatar_cache/                — CacheManager 头像
///   image_cache/                 — CacheManager 图片
///   mtbbs_clip/                  — ClipboardPasteService 临时文件
/// ```
class AppPaths {
  AppPaths._();

  // ==================== 应用私有数据目录 ====================

  /// 应用私有数据根目录
  ///
  /// Windows release: `%APPDATA%\qcxs\mtbbs\`
  /// Windows debug:   `%APPDATA%\qcxs\mtbbs_debug\`
  /// Android:         `/data/data/{package}/app_flutter/`
  static Future<String> get appDataDir async {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ?? '';
      final suffix = kDebugMode ? '_debug' : '';
      return '$appData\\qcxs\\mtbbs$suffix';
    }
    return (await getApplicationSupportDirectory()).path;
  }

  // ==================== 临时目录 ====================

  static Future<String> get tempDir async =>
      (await getTemporaryDirectory()).path;

  // ==================== 数据库 ====================

  /// `{appDataDir}/mtbbs.sembast`
  static Future<String> get databasePath async =>
      '${await appDataDir}${p.separator}mtbbs.sembast';

  /// 帖子缓存独立数据库 `{appDataDir}/threads.sembast`
  ///
  /// 刻意不经过 [databasePath] 的主库：缓存正文体积大，独立文件损坏时
  /// 不影响登录态、设置、历史等主库数据（见 docs/01 的持久化例外说明）。
  static Future<String> get threadDatabasePath async =>
      '${await appDataDir}${p.separator}threads.sembast';

  /// 本地资料库独立数据库 `{appDataDir}/social.sembast`
  ///
  /// 关注/粉丝/好友/收藏的本地快照同样是**可重建的派生数据**，
  /// 与主库隔离：损坏或清空都不影响登录态、设置与历史。
  static Future<String> get socialDatabasePath async =>
      '${await appDataDir}${p.separator}social.sembast';

  /// 导出兜底目录 `{appDataDir}/exports/`
  ///
  /// 平台「另存为」不可用时，导出文件写入此目录并提示路径。
  static Future<String> get exportsDir async =>
      '${await appDataDir}${p.separator}exports';

  // ==================== Cookie ====================

  /// `{appDataDir}/cookies/`
  static Future<String> cookiesDir() async =>
      '${await appDataDir}/${SiteConfig.cookieDir}';

  /// `{appDataDir}/cookies/{host}/`
  static Future<String> cookiesDirForHost(String host) async =>
      '${await cookiesDir()}/$host';

  /// `{appDataDir}/cookies/{host}/{account}/`
  static Future<String> cookiesDirForAccount(
    String host,
    String account,
  ) async => '${await cookiesDirForHost(host)}/$account';

  /// 列出本站点所有**账号罐**目录（`cookies/{host}/{账号}/`）。
  ///
  /// 用于把「客户端级 cookie」（人机验证 / 防火墙）补写到每个罐：这类 cookie 与
  /// 账号无关，而罐按账号隔离 —— 只写活跃罐的话，切账号 / 切游客 / 重启落到别的
  /// 罐就要重新验证（见 docs/07 #73）。
  ///
  /// 游客罐的文件直接写在 `cookies/{host}/` **根上**，账号罐目录里才会再套一层
  /// `FileStorage` 的存储目录 —— 据此区分两者，无需硬编码存储目录名。
  static Future<List<String>> accountJarDirsForHost(String host) async {
    final root = Directory(await cookiesDirForHost(host));
    if (!await root.exists()) return const [];
    final dirs = <String>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      await for (final child in entity.list(followLinks: false)) {
        if (child is Directory) {
          dirs.add(entity.path);
          break;
        }
      }
    }
    return dirs;
  }

  // ==================== 剪贴板临时文件 ====================

  /// `{tempDir}/mtbbs_clip/`
  static Future<String> get clipboardDir async => '${await tempDir}/mtbbs_clip';

  // ==================== 缓存统计/清空 ====================

  /// 获取缓存 key 对应的完整目录路径
  ///
  /// CacheManager 默认将缓存存在 `{tempDir}/{configKey}/` 下。
  static Future<String> cachePath(String configKey) async =>
      '${await tempDir}/$configKey';
}
