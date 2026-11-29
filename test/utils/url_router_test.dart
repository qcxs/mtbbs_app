import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/utils/url/url_router.dart';

/// UrlRouter：Discuz URL → App 路由，以及"链接 → 落地页"的唯一决策点。
///
/// 覆盖回归：`forum.php?mod=guide` 曾未映射，导致系统「打开方式」进入 App 时
/// 拿完整 URL 去匹配路由表（另一种成因见 router.dart 的
/// `overridePlatformDefaultLocation`）。
void main() {
  setUpAll(() {
    // 默认站点为 MT 论坛（bbs.binmt.cc）；parse 依赖当前站点判断"是否他站"
    SiteStore.instance.init();
  });

  group('parse - URL → App 路由', () {
    test('帖子伪静态 → /thread/{tid}', () {
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/thread-173540-1-1.html').appPath,
        '/thread/173540',
      );
    });

    test('导读 forum.php?mod=guide → /guide', () {
      final result = UrlRouter.parse(
        'https://bbs.binmt.cc/forum.php?mod=guide&view=newthread&index=1',
      );
      expect(result.appPath, '/guide');
      expect(result.isOtherSite, isFalse);
    });

    test('GBK 百分号编码的附加参数不影响帖子识别', () {
      // highlight=%B5%E3%C6%C0 是 GBK 的「点评」；按 UTF-8 解码整串会抛异常
      expect(
        UrlRouter.parse(
          'https://www.52pojie.cn/forum.php?mod=viewthread&tid=2116760&highlight=%B5%E3%C6%C0',
        ).appPath,
        '/thread/2116760',
      );
    });

    test('GBK 搜索关键词按 GBK 正确解码', () {
      final result = UrlRouter.parse(
        'https://www.52pojie.cn/search.php?mod=forum&srchtxt=%B9%AB%CA%BD',
      );
      expect(result.label, '搜索「公式」');
      expect(result.appPath, '/search/result?kw=%E5%85%AC%E5%BC%8F');
    });

    test('用户主页 home.php?mod=space&uid → /user/{uid}', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&uid=88062',
        ).appPath,
        '/user/88062',
      );
    });

    test('用户空间短链 /?100 → /user/100', () {
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/?100').appPath,
        '/user/100',
      );
      // 带锚点也要识别
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/?100#profile').appPath,
        '/user/100',
      );
    });

    test('短链只认唯一的纯数字查询串', () {
      // 多个参数 / 非数字 / 带值都不当作 uid 短链
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/?100&page=2').appPath,
        isNull,
      );
      expect(UrlRouter.parse('https://bbs.binmt.cc/?abc').appPath, isNull);
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/?uid=100').appPath,
        isNull,
      );
    });

    test('留言板 home.php?mod=space&uid&do=wall → /user/{uid}/wall', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&uid=88062&do=wall&from=space',
        ).appPath,
        '/user/88062/wall',
      );
    });

    test('留言板翻页 do=wall&page>1 → 携带 page', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&uid=88062&do=wall&page=2',
        ).appPath,
        '/user/88062/wall?page=2',
      );
    });

    test('我的留言板 do=wall 无 uid → /user/self/wall', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&do=wall',
        ).appPath,
        '/user/self/wall',
      );
    });

    test('我的收藏 do=favorite → /favorite', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&do=favorite&view=me&type=all',
        ).appPath,
        '/favorite',
      );
    });

    test('我的帖子 do=thread&view=me → /my-threads', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&do=thread&view=me',
        ).appPath,
        '/my-threads',
      );
    });

    test('我的回复 do=thread&type=reply → /my-threads?type=reply', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&do=thread&view=me&type=reply',
        ).appPath,
        '/my-threads?type=reply',
      );
    });

    test('Ta的帖子 do=thread&uid → /my-threads?uid=', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&uid=88062&do=thread',
        ).appPath,
        '/my-threads?uid=88062',
      );
    });

    test('定位回复 findpost(ptid+pid) → /thread/{tid}?pid=', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/forum.php?mod=redirect&goto=findpost&pid=11933888&ptid=174303',
        ).appPath,
        '/thread/174303?pid=11933888',
      );
    });

    test('其他站点的链接会被标记为他站', () {
      final result = UrlRouter.parse('https://example.com/thread-1-1-1.html');
      expect(result.isOtherSite, isTrue);
    });

    test('私信会话 home.php?mod=space&do=pm&subop=view&touid → /pm/chat', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&do=pm&subop=view&touid=152009#last',
        ).appPath,
        '/pm/chat?touid=152009',
      );
    });

    test('私信列表 home.php?mod=space&do=pm → /message', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=space&do=pm',
        ).appPath,
        '/message',
      );
    });

    test('发私信页 home.php?mod=spacecp&ac=pm&op=showmsg&touid → /pm/chat', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=spacecp&ac=pm&op=showmsg&touid=88062',
        ).appPath,
        '/pm/chat?touid=88062',
      );
    });

    test('积分记录 home.php?mod=spacecp&ac=credit&op=log → /credit-log', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=spacecp&ac=credit&op=log&page=2',
        ).appPath,
        '/credit-log',
      );
    });

    test('积分记录带类型筛选 exttype → /credit-log?exttype=', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=spacecp&ac=credit&op=log&exttype=2',
        ).appPath,
        '/credit-log?exttype=2',
      );
    });

    test('积分记录带操作筛选 optype → /credit-log?optype=', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/home.php?mod=spacecp&ac=credit&op=log&optype=PRC',
        ).appPath,
        '/credit-log?optype=PRC',
      );
    });

    test('圈子首页 group.php → /groups', () {
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/group.php?hot=yes').appPath,
        '/groups',
      );
    });

    test('圈子分类 group.php?gid → /groups/category', () {
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/group.php?gid=3').appPath,
        '/groups/category?gid=3',
      );
    });

    test('圈子内容伪静态 group-{gid}-1.html → /groups/content', () {
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/group-57-1.html').appPath,
        '/groups/content?gid=57',
      );
    });

    test('用户排行 misc.php?mod=ranklist&type=member&view → /ranklist?view=', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/misc.php?mod=ranklist&type=member&view=credit',
        ).appPath,
        '/ranklist?view=credit',
      );
    });

    test('排行榜 hub misc.php?mod=ranklist（无 type）→ /ranklist', () {
      expect(
        UrlRouter.parse('https://bbs.binmt.cc/misc.php?mod=ranklist').appPath,
        '/ranklist',
      );
    });

    test('帖子/版块排行无 App 页面 → 不映射（走内置浏览器）', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/misc.php?mod=ranklist&type=thread&view=heats',
        ).appPath,
        isNull,
      );
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/misc.php?mod=ranklist&type=forum&view=threads',
        ).appPath,
        isNull,
      );
    });

    test('在线用户 forum.php?showoldetails=yes → /online', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/forum.php?showoldetails=yes',
        ).appPath,
        '/online',
      );
    });

    test('小黑屋 forum.php?mod=misc&action=showdarkroom → /darkroom', () {
      expect(
        UrlRouter.parse(
          'https://bbs.binmt.cc/forum.php?mod=misc&action=showdarkroom',
        ).appPath,
        '/darkroom',
      );
    });
  });

  group('looksLikeUrl - 链接判定口径', () {
    test('完整 URL / 裸域名 / 站内相对路径都算链接', () {
      expect(UrlRouter.looksLikeUrl('https://bbs.binmt.cc/thread-1-1-1.html'), isTrue);
      expect(UrlRouter.looksLikeUrl('bbs.binmt.cc'), isTrue);
      expect(UrlRouter.looksLikeUrl('forum.php?mod=viewthread&tid=1'), isTrue);
      expect(UrlRouter.looksLikeUrl('thread-1-1-1.html'), isTrue);
      expect(UrlRouter.looksLikeUrl('home.php?mod=space'), isTrue);
      expect(UrlRouter.looksLikeUrl('space-uid-100.html'), isTrue);
    });

    test('普通关键词 / 空白不算链接', () {
      expect(UrlRouter.looksLikeUrl(''), isFalse);
      expect(UrlRouter.looksLikeUrl('   '), isFalse);
      expect(UrlRouter.looksLikeUrl('逆向'), isFalse);
      expect(UrlRouter.looksLikeUrl('mt 管理器 教程'), isFalse);
    });
  });

  group('resolveTarget - 唯一决策点', () {
    test('本站可映射链接 → App 内路径', () {
      expect(
        UrlRouter.resolveTarget(
          'https://bbs.binmt.cc/forum.php?mod=guide&view=newthread&index=1',
        ),
        '/guide',
      );
    });

    test('本站但无法映射 → 内置浏览器兜底（带 intercept=false，避免二次拦截）', () {
      final target = UrlRouter.resolveTarget(
        'https://bbs.binmt.cc/misc.php?mod=faq',
      );
      expect(target, startsWith('/browser?url='));
      expect(target, contains('intercept=false'));
    });

    test('其他站点 → 内置浏览器兜底（不串站点）', () {
      final target = UrlRouter.resolveTarget(
        'https://example.com/thread-1-1-1.html',
      );
      expect(target, startsWith('/browser?url='));
    });

    test('App 内路径原样返回', () {
      expect(UrlRouter.resolveTarget('/home'), '/home');
    });

    test('App 自定义 scheme（桌面快捷方式）→ App 内路径', () {
      expect(
        UrlRouter.resolveTarget('mtbbs://settings/cache'),
        '/settings/cache',
      );
      // 前后空白要容忍（原生侧 intent 可能带）
      expect(
        UrlRouter.resolveTarget('  mtbbs://settings/cache  '),
        '/settings/cache',
      );
      // 只有 scheme 没有路径 → null（调用方不跳转）
      expect(UrlRouter.resolveTarget('mtbbs://'), isNull);
    });

    test('空串 → null（调用方不跳转）', () {
      expect(UrlRouter.resolveTarget('   '), isNull);
    });
  });
}
