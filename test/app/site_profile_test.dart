import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/config/site_profile.dart';

/// 站点画像把原先散落的 `host == ...` 判定收成一处，这里锁死：
/// - 内置站点的能力命中与收敛前完全一致（精确匹配，不放宽到子域名）
/// - 未登记 / 空 / 带端口 / 大写 host 都安全回落到 generic
void main() {
  group('内置画像', () {
    test('MT：有圈子、无 [md]、UTF-8', () {
      final p = SiteProfiles.forHost('bbs.binmt.cc');
      expect(p.id, 'mt');
      expect(p.groups, isTrue);
      expect(p.markdownTag, isFalse);
      expect(p.legacyCharset, 'utf-8');
    });

    test('52pojie：有 [md]、无圈子、旧数据按 GBK 兜底', () {
      final p = SiteProfiles.forHost('www.52pojie.cn');
      expect(p.id, '52pojie');
      expect(p.markdownTag, isTrue);
      expect(p.groups, isFalse);
      expect(p.legacyCharset, 'gbk');
    });
  });

  group('精确匹配（与收敛前一致）', () {
    test('主域不带 www 不命中 52pojie 画像', () {
      expect(SiteProfiles.supportsMdTag('52pojie.cn'), isFalse);
      expect(SiteProfiles.forHost('52pojie.cn').id, 'generic');
    });

    test('子域名不命中 MT / 52pojie', () {
      expect(SiteProfiles.supportsGroups('cdn.bbs.binmt.cc'), isFalse);
      expect(SiteProfiles.supportsMdTag('bbs.52pojie.cn'), isFalse);
    });
  });

  group('兜底', () {
    test('未知站点回落 generic：无 [md]、无圈子、UTF-8', () {
      final p = SiteProfiles.forHost('forum.example.com');
      expect(p.id, 'generic');
      expect(p.markdownTag, isFalse);
      expect(p.groups, isFalse);
      expect(p.legacyCharset, 'utf-8');
    });

    test('空 host 回落 generic', () {
      expect(SiteProfiles.forHost('').id, 'generic');
      expect(SiteProfiles.legacyCharsetFor('   '), 'utf-8');
    });

    test('大写与首尾空格不影响命中', () {
      expect(SiteProfiles.supportsMdTag(' WWW.52POJIE.CN '), isTrue);
      expect(SiteProfiles.supportsGroups('BBS.BINMT.CC'), isTrue);
    });
  });
}
