import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/config/site_profile.dart';
import 'package:mtbbs/core/settings/settings_repository.dart';
import 'package:mtbbs/core/utils/url/url_builder.dart';
import 'package:mtbbs/models/settings/site_settings.dart';

/// 用户可见链接的拼接契约：
/// 帖子默认伪静态 `thread-{tid}-{page}-1.html`（MT / 52pojie）；
/// 第三方站点默认关闭，退回 `forum.php?mod=viewthread&tid=`。
void main() {
  group('threadUrl', () {
    test('MT 站点拼伪静态地址', () {
      expect(
        threadUrl('https://bbs.binmt.cc', '178692'),
        'https://bbs.binmt.cc/thread-178692-1-1.html',
      );
    });

    test('52pojie 同样适用', () {
      expect(
        threadUrl('https://www.52pojie.cn', '2113652'),
        'https://www.52pojie.cn/thread-2113652-1-1.html',
      );
    });

    test('baseUrl 结尾多余斜杠不产生 //', () {
      expect(
        threadUrl('https://bbs.binmt.cc/', '1'),
        'https://bbs.binmt.cc/thread-1-1-1.html',
      );
    });

    test('页码进第二段；小于 1 按第 1 页', () {
      expect(
        threadUrl('https://bbs.binmt.cc', '1', page: 3),
        'https://bbs.binmt.cc/thread-1-3-1.html',
      );
      expect(
        threadUrl('https://bbs.binmt.cc', '1', page: 0),
        'https://bbs.binmt.cc/thread-1-1-1.html',
      );
    });

    test('tid 去首尾空白', () {
      expect(
        threadUrl('https://bbs.binmt.cc', ' 42 '),
        'https://bbs.binmt.cc/thread-42-1-1.html',
      );
    });
  });

  group('站点开关（prettyThreadLinks）', () {
    test('内置站点画像默认开启，第三方默认关闭', () {
      expect(SiteProfiles.prettyThreadLinksFor('bbs.binmt.cc'), isTrue);
      expect(SiteProfiles.prettyThreadLinksFor('www.52pojie.cn'), isTrue);
      expect(SiteProfiles.prettyThreadLinksFor('forum.example.com'), isFalse);
      expect(prettyThreadLinksFor('https://bbs.binmt.cc'), isTrue);
      expect(prettyThreadLinksFor('not a url'), isFalse);
    });

    test('第三方站点默认退回 query 形式（第 1 页省略 page）', () {
      expect(
        threadUrl('https://forum.example.com', '178692'),
        'https://forum.example.com/forum.php?mod=viewthread&tid=178692',
      );
      expect(
        threadUrl('https://forum.example.com', ' 178692 ', page: 3),
        'https://forum.example.com/forum.php?mod=viewthread&tid=178692'
        '&page=3',
      );
    });

    test('手动开启后第三方站点也用伪静态', () {
      final repo = SettingsRepository.instance;
      final d = SiteSettings.defaults('forum.example.com');
      repo.debugSetSite(
        d.copyWith(
          content: d.content.copyWith(prettyThreadLinks: true),
        ),
      );
      expect(
        threadUrl('https://forum.example.com', '7', page: 2),
        'https://forum.example.com/thread-7-2-1.html',
      );
    });

    test('手动关闭后内置站点回到 query 形式', () {
      final repo = SettingsRepository.instance;
      final d = SiteSettings.defaults('bbs.binmt.cc');
      repo.debugSetSite(
        d.copyWith(content: d.content.copyWith(prettyThreadLinks: false)),
      );
      expect(
        threadUrl('https://bbs.binmt.cc', '178692'),
        'https://bbs.binmt.cc/forum.php?mod=viewthread&tid=178692',
      );
      // 恢复默认，避免影响同文件后续用例
      repo.debugSetSite(d);
    });
  });

  group('postUrl', () {
    test('楼层直达用 findpost 重定向（不猜页码）', () {
      expect(
        postUrl('https://bbs.binmt.cc', '178692', '99001'),
        'https://bbs.binmt.cc/forum.php?mod=redirect&goto=findpost'
        '&ptid=178692&pid=99001',
      );
    });

    test('baseUrl 结尾斜杠 / 参数空白都不产生多余字符', () {
      expect(
        postUrl('https://www.52pojie.cn/', ' 2113652 ', ' 888 '),
        'https://www.52pojie.cn/forum.php?mod=redirect&goto=findpost'
        '&ptid=2113652&pid=888',
      );
    });
  });

  group('siteUrl', () {
    test('自动补一个斜杠', () {
      expect(
        siteUrl('https://bbs.binmt.cc', 'home.php'),
        'https://bbs.binmt.cc/home.php',
      );
    });

    test('path 自带斜杠时不重复', () {
      expect(
        siteUrl('https://bbs.binmt.cc/', '/home.php'),
        'https://bbs.binmt.cc/home.php',
      );
    });

    test('空 path 返回 baseUrl（去尾斜杠）', () {
      expect(siteUrl('https://bbs.binmt.cc/', ''), 'https://bbs.binmt.cc');
    });
  });
}
