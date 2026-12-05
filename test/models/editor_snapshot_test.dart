import 'package:flutter_test/flutter_test.dart';

import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_session.dart';

void main() {
  test('v2 快照：完整实例状态 JSON 往返不丢字段', () {
    final snapshot = EditorSnapshot(
      id: 's1',
      sessionKey: 'reply_1_2',
      label: '回复评论',
      createdAt: DateTime(2026, 12, 5, 10, 30),
      isManual: true,
      data: EditorDraftData(
        session: EditorSessionState(
          editorType: EditorType.reply.name,
          fid: '10',
          tid: '1',
          pid: '2',
          title: '标题',
          content: '[b]正文[/b]',
          pendingAids: const ['101', '102'],
          pageData: const PageFormDataSnapshot(
            formhash: 'fh',
            posttime: 'pt',
            uploadHash: 'uh',
            fetchedUrl: '/forum.php?mod=post',
            images: [
              {'aid': '101', 'src': 'https://img/101'},
            ],
          ),
          quotedPost: const {'username': '张三', 'bbcode': '引用'},
          emojiMap: const {'[呵呵]': '{emoji_1}'},
          identityKey: 'bbs.example.com|7',
          siteHost: 'bbs.example.com',
          uid: '7',
          seccodeAnswer: 'abcd',
          secqaaAnswer: '答案',
          pageLoaded: true,
        ),
        media: const EditorMediaState(
          images: [
            {'aid': '101', 'src': 'https://img/101', 'title': '图1'},
          ],
          ignoredAids: {'102'},
          aidToSrc: {'101': 'https://img/101'},
          attachments: [
            {'aid': '201', 'filename': 'a.zip'},
          ],
          aidToAttachment: {
            '201': {'name': 'a.zip', 'size': '1KB', 'url': 'forum.php'},
          },
        ),
        ui: const EditorUiState(
          scrollOffset: 128,
          showPreview: true,
          showImagePanel: true,
          dismissedHints: ['unexpected_close'],
          hasEmojiWarning: true,
          selectionBase: 3,
          selectionExtent: 8,
        ),
        baseline: const EditorBaselineState(
          initialTitle: '初始标题',
          initialContent: '初始正文',
          initialPendingAids: ['101'],
          lastSavedTitle: '上次标题',
          lastSavedContent: '上次正文',
          lastSavedPendingAids: ['101'],
          hasUnsavedChanges: true,
        ),
      ),
    );

    final decoded = EditorSnapshot.fromJson(snapshot.toJson());
    expect(decoded.id, 's1');
    expect(decoded.sessionKey, 'reply_1_2');
    expect(decoded.isManual, isTrue);
    expect(decoded.editorType, 'reply');
    expect(decoded.title, '标题');
    expect(decoded.content, '[b]正文[/b]');
    expect(decoded.pendingAids, ['101', '102']);
    expect(decoded.pageData.formhash, 'fh');
    expect(decoded.quotedPost?['username'], '张三');

    final media = decoded.data.media;
    expect(media.images.length, 1);
    expect(media.ignoredAids, {'102'});
    expect(media.aidToSrc['101'], 'https://img/101');
    expect(media.attachments.single['filename'], 'a.zip');
    expect(media.aidToAttachment['201']?['name'], 'a.zip');

    final ui = decoded.data.ui;
    expect(ui.scrollOffset, 128);
    expect(ui.showPreview, isTrue);
    expect(ui.dismissedHints, ['unexpected_close']);
    expect(ui.selectionBase, 3);
    expect(ui.selectionExtent, 8);

    final baseline = decoded.data.baseline;
    expect(baseline.initialTitle, '初始标题');
    expect(baseline.lastSavedContent, '上次正文');
    expect(baseline.hasUnsavedChanges, isTrue);

    expect(decoded.data.session.identityKey, 'bbs.example.com|7');
    expect(decoded.data.session.seccodeAnswer, 'abcd');
    expect(decoded.data.session.pageLoaded, isTrue);
  });

  test('v1 旧快照：自动迁移为实例状态且不报错', () {
    final legacy = {
      'id': 'old1',
      'sessionKey': 'comment_1',
      'editorType': 'comment',
      'label': '评论',
      'title': '',
      'content': '旧正文',
      'pendingAids': ['9'],
      'createdAt': '2026-11-01T08:00:00.000',
      'isManual': false,
      'tid': '1',
      'fid': '',
      'pid': '',
      'pageData': {'formhash': 'old-fh'},
      'emojiMap': {'[呵呵]': '{emoji_1}'},
    };

    final snapshot = EditorSnapshot.fromJson(legacy);
    expect(snapshot.content, '旧正文');
    expect(snapshot.pendingAids, ['9']);
    expect(snapshot.data.media.images, isEmpty);
    expect(snapshot.data.ui.scrollOffset, 0);
    expect(snapshot.data.baseline.initialContent, '旧正文');
    expect(snapshot.data.session.pageLoaded, isTrue);
    expect(snapshot.data.session.identityKey, '');
  });

  test('EditorSession.fromState 恢复正文/页面数据/引用帖', () {
    final session = EditorSession.fromState(
      const EditorSessionState(
        editorType: 'reply',
        fid: '10',
        tid: '1',
        pid: '2',
        title: '标题',
        content: '正文',
        pendingAids: ['101'],
        pageData: PageFormDataSnapshot(formhash: 'fh'),
        quotedPost: {'username': '张三'},
        emojiMap: {'[呵呵]': '{emoji_1}'},
        pageLoaded: true,
      ),
    );
    expect(session.editorType, EditorType.reply);
    expect(session.fid, '10');
    expect(session.tid, '1');
    expect(session.pid, '2');
    expect(session.titleCtl.text, '标题');
    expect(session.contentCtl.text, '正文');
    expect(session.contentCtl.pendingAids, {'101'});
    expect(session.pageData.formhash, 'fh');
    expect(session.quotedPost?['username'], '张三');
    expect(session.emojiMap['[呵呵]'], '{emoji_1}');

    // 再导出一遍，关键字段一致
    final state = session.toState();
    expect(state.editorType, 'reply');
    expect(state.pendingAids, ['101']);
    expect(state.pageData.formhash, 'fh');
  });
}
