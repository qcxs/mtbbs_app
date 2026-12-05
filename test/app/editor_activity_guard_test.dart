import 'package:flutter_test/flutter_test.dart';

import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/models/editor_snapshot.dart';

void main() {
  setUp(() {
    SiteStore.instance.init();
    EditorActivity.resetForTest();
  });

  tearDown(EditorActivity.resetForTest);

  test('编辑器活跃时拒绝切换到不同站点，同站点/强制放行', () {
    final sites = SiteStore.instance.sites;
    if (sites.length < 2) return; // 默认配置至少两个站点

    final beforeHost = SiteStore.instance.host;
    final target = sites.indexWhere((s) => s.host != beforeHost);
    expect(target, greaterThanOrEqualTo(0));

    EditorActivity.openEditors.value = 1;

    // 同站点刷新（如 UA / 头像模板）不受影响
    expect(SiteStore.instance.switchTo(SiteStore.instance.currentIndex), isTrue);
    expect(SiteStore.instance.host, beforeHost);

    // 切换不同 host：被拒绝
    expect(SiteStore.instance.switchTo(target), isFalse);
    expect(SiteStore.instance.host, beforeHost);

    // 用户明确选择“继续切换”后带 force 放行
    expect(SiteStore.instance.switchTo(target, force: true), isTrue);
    expect(SiteStore.instance.host, isNot(beforeHost));
  });

  test('后台草稿也算活跃', () {
    final sites = SiteStore.instance.sites;
    if (sites.length < 2) return;
    final beforeHost = SiteStore.instance.host;
    final target = sites.indexWhere((s) => s.host != beforeHost);
    expect(target, greaterThanOrEqualTo(0));

    EditorActivity.backgroundDrafts.value = 1;

    expect(EditorActivity.isActive, isTrue);
    expect(SiteStore.instance.switchTo(target), isFalse);
    expect(SiteStore.instance.host, beforeHost);
  });

  test('没有编辑器时正常切换', () {
    final sites = SiteStore.instance.sites;
    if (sites.length < 2) return;
    final beforeHost = SiteStore.instance.host;
    final target = sites.indexWhere((s) => s.host != beforeHost);
    expect(target, greaterThanOrEqualTo(0));

    expect(EditorActivity.isActive, isFalse);
    expect(SiteStore.instance.switchTo(target), isTrue);
    expect(SiteStore.instance.host, isNot(beforeHost));
  });

  test('迷你编辑器快照回调可注册 / 注销', () {
    final snapshot = EditorSnapshot(
      id: 'mini1',
      sessionKey: 'comment_1',
      label: '评论',
      createdAt: DateTime(2026, 12, 5),
      data: const EditorDraftData(
        session: EditorSessionState(
          editorType: 'comment',
          tid: '1',
          content: '一段足够长的迷你编辑器内容',
        ),
      ),
    );
    EditorSnapshot build() => snapshot;

    EditorActivity.registerMiniEditorSnapshotter(build);
    expect(EditorActivity.buildMiniEditorSnapshots(), [snapshot]);

    EditorActivity.unregisterMiniEditorSnapshotter(build);
    expect(EditorActivity.buildMiniEditorSnapshots(), isEmpty);
  });
}
