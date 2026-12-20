import 'package:flutter_test/flutter_test.dart';
import 'package:mtbbs/core/utils/db/social_policy.dart';
import 'package:mtbbs/models/social_library.dart';

void main() {
  group('键与身份', () {
    test('viewer 归一幂等', () {
      expect(socialViewerTag(''), 'guest');
      expect(socialViewerTag('0'), 'guest');
      expect(socialViewerTag('123'), 'uid:123');
      expect(socialViewerTag('uid:123'), 'uid:123');
    });

    test('所有键都带 host / viewer，跨站跨账号不串味', () {
      expect(socialEntityKey('bbs.a.com', '12'), 'bbs.a.com|12');
      expect(
        socialEdgeKey('bbs.a.com', 'uid:9', SocialListType.following, '12'),
        'bbs.a.com|uid:9|following|12',
      );
      expect(
        socialFavoriteKey('bbs.a.com', 'uid:9', '88'),
        'bbs.a.com|uid:9|88',
      );
      expect(
        socialSyncKey('bbs.a.com', 'uid:9', SocialListType.friend),
        'bbs.a.com|uid:9|friend',
      );
      expect(
        socialThreadKey('bbs.a.com', 'uid:9', SocialListType.myReply, '66'),
        'bbs.a.com|uid:9|myreply|66',
      );
    });
  });

  group('列表项 → 模型', () {
    test('缺 uid 的用户项被丢弃', () {
      expect(
        socialEntityFromItem(host: 'h', item: {'username': 'x'}, now: 1),
        isNull,
      );
      expect(
        socialEdgeFromItem(
          host: 'h',
          viewer: 'uid:1',
          type: SocialListType.follower,
          item: {'username': 'x'},
          now: 1,
          runId: 2,
        ),
        isNull,
      );
    });

    test('实体保留字段并生成小写搜索文本', () {
      final e = socialEntityFromItem(
        host: 'h',
        item: {
          'uid': '42',
          'username': 'Alice',
          'note': '逆向大佬',
          'from': '海外',
          'followerCount': '3',
        },
        now: 100,
      )!;
      expect(e.uid, '42');
      expect(e.firstSeenAt, 100);
      expect(e.lastSeenAt, 100);
      expect(e.searchText, contains('alice'));
      expect(e.searchText, contains('逆向大佬'));
      expect(e.searchText, contains('42'));
    });

    test('实体合并：非空覆盖，但保留首次见到时间', () {
      final first = SocialEntity(
        host: 'h',
        uid: '42',
        username: 'old',
        note: '备注',
        firstSeenAt: 10,
        lastSeenAt: 10,
      );
      final incoming = SocialEntity(
        host: 'h',
        uid: '42',
        username: 'new',
        avatar: 'a.png',
        firstSeenAt: 99,
        lastSeenAt: 99,
      );
      final merged = first.merge(incoming);
      expect(merged.username, 'new');
      expect(merged.avatar, 'a.png');
      expect(merged.note, '备注', reason: '新数据为空时保留旧值');
      expect(merged.firstSeenAt, 10);
      expect(merged.lastSeenAt, 99);
    });

    test('关系记录列表类型与轮次', () {
      final edge = socialEdgeFromItem(
        host: 'h',
        viewer: 'uid:1',
        type: SocialListType.friend,
        item: {'uid': '7', 'username': 'bob'},
        now: 5,
        runId: 77,
      )!;
      expect(edge.type, SocialListType.friend);
      expect(edge.target, '7');
      expect(edge.lastRunId, 77);
    });

    test('收藏缺 tid 被丢弃，保留标题/备注/时间', () {
      expect(
        socialFavoriteFromItem(
          host: 'h',
          viewer: 'uid:1',
          item: {'title': '无 tid'},
          now: 1,
          runId: 0,
        ),
        isNull,
      );
      final fav = socialFavoriteFromItem(
        host: 'h',
        viewer: 'uid:1',
        item: {
          'tid': '123',
          'favid': '9',
          'title': '帖子标题',
          'note': '备注',
          'time': '2026-1-1',
        },
        now: 2,
        runId: 3,
      )!;
      expect(fav.tid, '123');
      expect(fav.favid, '9');
      expect(fav.searchText, contains('帖子标题'));
      expect(fav.lastRunId, 3);
    });

    test('我的帖子 / 最近回复：threadId 转字符串，缺 tid 丢弃', () {
      expect(
        socialThreadFromItem(
          host: 'h',
          viewer: 'uid:1',
          list: SocialListType.myThread,
          item: {'title': '无 threadId'},
          now: 1,
          runId: 0,
        ),
        isNull,
      );
      final thread = socialThreadFromItem(
        host: 'h',
        viewer: 'uid:1',
        list: SocialListType.myReply,
        item: {
          'threadId': 456,
          'title': '一个帖子',
          'boardName': '逆向交流',
          'summary': '摘要',
          'time': '2026-2-2',
          'threadUrl': 'thread-456-1-1.html',
        },
        now: 5,
        runId: 6,
      )!;
      expect(thread.tid, '456');
      expect(thread.list, SocialListType.myReply);
      expect(thread.searchText, contains('一个帖子'));
      expect(thread.searchText, contains('逆向交流'));
      expect(thread.lastRunId, 6);
    });
  });

  group('同步游标', () {
    test('用户列表按 totalPages 判定结束', () {
      expect(
        socialRunComplete(
          type: SocialListType.following,
          page: 3,
          totalPages: 5,
          hasMore: true,
        ),
        isFalse,
      );
      expect(
        socialRunComplete(
          type: SocialListType.following,
          page: 5,
          totalPages: 5,
          hasMore: true,
        ),
        isTrue,
      );
    });

    test('收藏按 hasMore 判定结束', () {
      expect(
        socialRunComplete(
          type: SocialListType.favorite,
          page: 1,
          totalPages: 0,
          hasMore: true,
        ),
        isFalse,
      );
      expect(
        socialRunComplete(
          type: SocialListType.favorite,
          page: 9,
          totalPages: 0,
          hasMore: false,
        ),
        isTrue,
      );
    });

    test('拿不到总页数时按「是否还有下一页」判定', () {
      expect(
        socialRunComplete(
          type: SocialListType.friend,
          page: 1,
          totalPages: 0,
          hasMore: false,
        ),
        isTrue,
      );
      expect(
        socialRunComplete(
          type: SocialListType.friend,
          page: 1,
          totalPages: 0,
          hasMore: true,
        ),
        isFalse,
        reason: '个人空间列表没有总页数，靠「下一页」链接继续抓',
      );
      expect(
        socialRunComplete(
          type: SocialListType.friend,
          page: 3,
          totalPages: 0,
          hasMore: false,
        ),
        isTrue,
      );
    });

    test('页数上限兜底（防 hasMore 永远为真）', () {
      expect(
        socialRunComplete(
          type: SocialListType.favorite,
          page: kSocialMaxPagesPerRun,
          totalPages: 0,
          hasMore: true,
        ),
        isTrue,
      );
    });

    test('最近回复只抓前 5 页', () {
      expect(
        socialRunComplete(
          type: SocialListType.myReply,
          page: 4,
          totalPages: 30,
          hasMore: true,
        ),
        isFalse,
      );
      expect(
        socialRunComplete(
          type: SocialListType.myReply,
          page: SocialListType.myReply.maxPages,
          totalPages: 30,
          hasMore: true,
        ),
        isTrue,
      );
    });

    test('我的帖子不限页，按 totalPages 抓完', () {
      expect(
        socialRunComplete(
          type: SocialListType.myThread,
          page: 9,
          totalPages: 10,
          hasMore: true,
        ),
        isFalse,
      );
      expect(
        socialRunComplete(
          type: SocialListType.myThread,
          page: 10,
          totalPages: 10,
          hasMore: true,
        ),
        isTrue,
      );
    });
  });

  group('清理与节奏', () {
    test('只有全量、完整、无空页才清理', () {
      expect(
        socialShouldPrune(
          incremental: false,
          runComplete: true,
          sawEmptyPage: false,
        ),
        isTrue,
      );
      expect(
        socialShouldPrune(
          incremental: true,
          runComplete: true,
          sawEmptyPage: false,
        ),
        isFalse,
        reason: '增量追平只看到第一个 0 新增，后面的页没看，不能做失效清理',
      );
      expect(
        socialShouldPrune(
          incremental: false,
          runComplete: false,
          sawEmptyPage: false,
        ),
        isFalse,
        reason: '未跑完整轮不做失效清理',
      );
      expect(
        socialShouldPrune(
          incremental: false,
          runComplete: true,
          sawEmptyPage: true,
        ),
        isFalse,
        reason: '出现空页（疑似验证页）不做失效清理',
      );
    });

    test('30 天内只做增量，超过才全量', () {
      const day = 24 * 3600 * 1000;
      final now = 100 * day;
      expect(socialFullRefreshDue(0, now), isTrue, reason: '从未完整同步过');
      expect(socialFullRefreshDue(now - 29 * day, now), isFalse);
      expect(socialFullRefreshDue(now - 30 * day, now), isTrue);
      expect(socialFullRefreshDue(now - 90 * day, now), isTrue);
    });

    test('退避指数增长并封顶两小时', () {
      expect(socialBackoffMs(0), 20000);
      expect(socialBackoffMs(1), 40000);
      expect(socialBackoffMs(2), 80000);
      expect(socialBackoffMs(9), 2 * 3600 * 1000);
      expect(socialBackoffMs(99), 2 * 3600 * 1000);
    });

    test('无数据库时更积极，有数据后放慢', () {
      expect(
        socialPageIntervalMs(coldStart: true),
        lessThan(socialPageIntervalMs(coldStart: false)),
      );
      expect(
        socialIdleThresholdMs(coldStart: true),
        lessThan(socialIdleThresholdMs(coldStart: false)),
      );
    });
  });

  group('搜索匹配', () {
    test('空查询匹配全部，大小写不敏感', () {
      final e = SocialEntity(
        host: 'h',
        uid: '42',
        username: 'Alice',
        firstSeenAt: 1,
        lastSeenAt: 1,
      );
      expect(socialEntityMatches(e, socialNormalizeQuery('')), isTrue);
      expect(socialEntityMatches(e, socialNormalizeQuery('ALI')), isTrue);
      expect(socialEntityMatches(e, socialNormalizeQuery('bob')), isFalse);
    });

    test('命中片段：截取上下文并加省略号，未命中返回空串', () {
      const text = '这个版本我试了下，设置里那项开关默认是关的，需要手动打开才生效';
      final snip = socialMatchSnippet(text, '设置', radius: 3);
      expect(snip.contains('设置'), isTrue);
      expect(snip.startsWith('…'), isTrue);
      expect(snip.endsWith('…'), isTrue);
      // 长文本默认半径下也能命中（不加省略号的边界不报错）
      expect(socialMatchSnippet(text, '设置').contains('设置'), isTrue);
      // 未命中 / 空查询 / 空文本
      expect(socialMatchSnippet(text, '不存在'), '');
      expect(socialMatchSnippet(text, ''), '');
      expect(socialMatchSnippet('', '设置'), '');
      // 短文本不补省略号；换行被压成空格
      expect(socialMatchSnippet('设置项\n说明', '设置'), '设置项 说明');
    });

    test('帖子按回复正文命中时，命中片段来自 summary', () {
      final t = SocialThread(
        host: 'h',
        viewer: 'v',
        list: SocialListType.myReply,
        tid: '1',
        title: '【版本更新】BetterVia V2.3.0',
        boardName: '综合交流',
        summary: '设置里那项开关默认关闭，需要手动打开',
        firstSeenAt: 1,
        lastSeenAt: 1,
        lastRunId: 1,
      );
      expect(socialThreadMatches(t, '设置'), isTrue);
      expect(socialMatchSnippet(t.summary, '设置').contains('设置'), isTrue);
    });
  });

  group('插入编辑器用的文案', () {
    test('提及用户名末尾保留空格', () {
      expect(socialUserMention('alice'), '@alice ');
      expect(socialUserMention('alice  '), '@alice   ', reason: '原样拼接，不做 trim');
    });

    test('帖子引用拼绝对地址（链接格式随站点开关）', () {
      expect(
        socialThreadQuote(
          baseUrl: 'https://bbs.binmt.cc',
          tid: '123',
          title: '标题',
        ),
        '[url=https://bbs.binmt.cc/thread-123-1-1.html]标题[/url]',
      );
      // 第三方站点默认不开伪静态 → 退回 query 形式
      expect(
        socialThreadQuote(
          baseUrl: 'https://bbs.example.com',
          tid: '123',
          title: '标题',
        ),
        '[url=https://bbs.example.com/forum.php?mod=viewthread&tid=123]标题[/url]',
      );
    });

    test('标题为空时用 tid 兜底', () {
      expect(
        socialThreadQuote(baseUrl: 'https://bbs.binmt.cc', tid: '9', title: ''),
        '[url=https://bbs.binmt.cc/thread-9-1-1.html]帖子 9[/url]',
      );
    });
  });

  group('同步状态序列化', () {
    test('往返保留游标与状态', () {
      final s = SocialSyncState(
        host: 'h',
        viewer: 'uid:1',
        list: SocialListType.following,
        nextPage: 4,
        totalPages: 9,
        runId: 123,
        runStartedAt: 100,
        incremental: false,
        pagesDone: 3,
        sawEmptyPage: true,
        lastCompleteAt: 90,
        refreshAt: 200,
        failCount: 2,
        backoffUntil: 300,
        forceFull: true,
        status: SocialSyncStatus.running,
      );
      final back = SocialSyncState.fromMap(
        'h',
        'uid:1',
        SocialListType.following,
        s.toMap().cast<String, dynamic>(),
      );
      expect(back.nextPage, 4);
      expect(back.totalPages, 9);
      expect(back.runId, 123);
      expect(back.sawEmptyPage, isTrue);
      expect(back.forceFull, isTrue);
      expect(back.status, SocialSyncStatus.running);
      expect(back.toMap(), s.toMap());
    });

    test('forceFull 默认关闭，旧记录缺字段按未强制处理', () {
      final s = SocialSyncState.fromMap(
        'h',
        'uid:1',
        SocialListType.favorite,
        {'nextPage': 2},
      );
      expect(s.forceFull, isFalse);
    });

    test('空记录得到初始状态', () {
      final s = SocialSyncState.fromMap(
        'h',
        'uid:1',
        SocialListType.favorite,
        null,
      );
      expect(s.nextPage, 1);
      expect(s.status, SocialSyncStatus.idle);
      expect(s.hasMore, isTrue);
    });
  });

  group('已关闭帖子的识别与存储', () {
    test('状态徽标命中关闭词表才算关闭', () {
      expect(socialThreadClosedFromLabels(const ['已关闭']), isTrue);
      expect(socialThreadClosedFromLabels(const ['回收站']), isTrue);
      expect(socialThreadClosedFromLabels(const ['审核中']), isTrue);
      // 普通徽标（精华 / 置顶）不算关闭
      expect(socialThreadClosedFromLabels(const ['精华']), isFalse);
      expect(socialThreadClosedFromLabels(const []), isFalse);
      expect(socialThreadClosedFromLabels(null), isFalse);
    });

    test('列表项：threadId 与 statusLabels 的取值', () {
      final item = {
        'threadId': 169055,
        'statusLabels': ['已关闭', '精华'],
      };
      expect(socialTidFromItem(item), '169055');
      expect(socialClosedFromItem(item), isTrue);

      // 无状态字段 = 未关闭（收藏页补全的 tid 不会因缺字段被误标）
      expect(
        socialClosedFromItem({'threadId': 2, 'statusLabels': null}),
        isFalse,
      );
      expect(socialClosedFromItem({'threadId': 3}), isFalse);
    });

    test('收藏条目：closed 参与序列化，且收藏页写入不覆盖已知状态', () {
      final fav = SocialFavorite(
        host: 'h',
        viewer: 'uid:1',
        tid: '9',
        title: '旧标题',
        closed: true,
        firstSeenAt: 1,
        lastSeenAt: 1,
        lastRunId: 0,
      );
      final back = SocialFavorite.fromMap(fav.toMap().cast<String, dynamic>());
      expect(back.closed, isTrue);

      // 收藏页再次写入（不带状态）时保留"已知关闭"
      final fromPage = SocialFavorite(
        host: 'h',
        viewer: 'uid:1',
        tid: '9',
        title: '新标题',
        firstSeenAt: 2,
        lastSeenAt: 3,
        lastRunId: 5,
      );
      final merged = back.merge(fromPage);
      expect(merged.closed, isTrue);
      expect(merged.title, '新标题');
      expect(merged.lastSeenAt, 3);
    });

    test('帖子记录：closed 来自列表状态徽标，序列化往返保留', () {
      final closedItem = {
        'threadId': 178642,
        'title': '2026年12月19日签到记录贴',
        'statusLabels': ['关闭'],
      };
      final t = socialThreadFromItem(
        host: 'h',
        viewer: 'uid:1',
        list: SocialListType.myReply,
        item: closedItem,
        now: 10,
        runId: 0,
      );
      expect(t, isNotNull);
      expect(t!.closed, isTrue);
      final back = SocialThread.fromMap(t.toMap().cast<String, dynamic>());
      expect(back.closed, isTrue);

      // 后续列表里不再带关闭徽标（帖子重新开放）：合并后以列表为准
      final reopened = socialThreadFromItem(
        host: 'h',
        viewer: 'uid:1',
        list: SocialListType.myReply,
        item: {'threadId': 178642, 'title': '2026年12月19日签到记录贴'},
        now: 20,
        runId: 1,
      );
      expect(reopened, isNotNull);
      expect(t.merge(reopened!).closed, isFalse);
    });

    test('搜索结果隐藏已关闭帖子，但自己的主题（我的帖子）除外', () {
      SocialThread make(SocialListType list, {bool closed = false}) =>
          SocialThread(
            host: 'h',
            viewer: 'uid:1',
            list: list,
            tid: '1',
            closed: closed,
            firstSeenAt: 1,
            lastSeenAt: 1,
            lastRunId: 0,
          );
      expect(
        socialThreadHiddenFromSearch(make(SocialListType.myReply, closed: true)),
        isTrue,
      );
      expect(
        socialThreadHiddenFromSearch(
          make(SocialListType.myThread, closed: true),
        ),
        isFalse,
      );
      expect(
        socialThreadHiddenFromSearch(make(SocialListType.myReply)),
        isFalse,
      );
    });
  });
}
