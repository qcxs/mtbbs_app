import 'dart:convert';

import 'package:mtbbs/core/parser/page_fetcher.dart';
import 'package:mtbbs/core/utils/format/string_utils.dart';

// ==================== 编辑器类型 ====================

/// 编辑器操作类型
enum EditorType { post, comment, reply, editPost, editReply }

// ==================== PageFormDataSnapshot ====================

/// PageFormData 的序列化版本
///
/// 保存编辑器绑定的 Discuz 页面数据的快照。
/// 恢复时 formhash 可能已过期，需要重新 fetch。
class PageFormDataSnapshot {
  final String formhash;
  final String posttime;
  final String fid;
  final String tid;
  final String pid;
  final String noticeauthor;
  final String reppid;
  final String noticetrimstr;
  final String noticeauthormsg;
  final String title;
  final String content;
  final String uploadHash;
  final String fetchedUrl;
  final List<Map<String, String>> images;

  const PageFormDataSnapshot({
    this.formhash = '',
    this.posttime = '',
    this.fid = '',
    this.tid = '',
    this.pid = '',
    this.noticeauthor = '',
    this.reppid = '',
    this.noticetrimstr = '',
    this.noticeauthormsg = '',
    this.title = '',
    this.content = '',
    this.uploadHash = '',
    this.fetchedUrl = '',
    this.images = const [],
  });

  factory PageFormDataSnapshot.fromPageFormData(PageFormData data) {
    return PageFormDataSnapshot(
      formhash: data.formhash,
      posttime: data.posttime,
      fid: data.fid,
      tid: data.tid,
      pid: data.pid,
      noticeauthor: data.noticeauthor,
      reppid: data.reppid,
      noticetrimstr: data.noticetrimstr,
      noticeauthormsg: data.noticeauthormsg,
      title: data.title,
      content: data.content,
      uploadHash: data.uploadHash,
      fetchedUrl: data.fetchedUrl,
      images: List<Map<String, String>>.from(data.images),
    );
  }

  PageFormData toPageFormData() {
    return PageFormData(
      formhash: formhash,
      posttime: posttime,
      fid: fid,
      tid: tid,
      pid: pid,
      noticeauthor: noticeauthor,
      reppid: reppid,
      noticetrimstr: noticetrimstr,
      noticeauthormsg: noticeauthormsg,
      title: title,
      content: content,
      images: images,
      uploadHash: uploadHash,
      fetchedUrl: fetchedUrl,
      success: formhash.isNotEmpty,
    );
  }

  Map<String, dynamic> toJson() => {
    'formhash': formhash,
    'posttime': posttime,
    'fid': fid,
    'tid': tid,
    'pid': pid,
    'noticeauthor': noticeauthor,
    'reppid': reppid,
    'noticetrimstr': noticetrimstr,
    'noticeauthormsg': noticeauthormsg,
    'title': title,
    'content': content,
    'uploadHash': uploadHash,
    'fetchedUrl': fetchedUrl,
    'images': images,
  };

  factory PageFormDataSnapshot.fromJson(Map<String, dynamic> json) {
    final rawImages = json['images'];
    List<Map<String, String>> images;
    if (rawImages is List) {
      images = rawImages.map((e) {
        if (e is Map<String, String>) return e;
        if (e is Map) {
          return e.map((k, v) => MapEntry(k.toString(), v.toString()));
        }
        return <String, String>{};
      }).toList();
    } else {
      images = const [];
    }

    return PageFormDataSnapshot(
      formhash: json['formhash']?.toString() ?? '',
      posttime: json['posttime']?.toString() ?? '',
      fid: json['fid']?.toString() ?? '',
      tid: json['tid']?.toString() ?? '',
      pid: json['pid']?.toString() ?? '',
      noticeauthor: json['noticeauthor']?.toString() ?? '',
      reppid: json['reppid']?.toString() ?? '',
      noticetrimstr: json['noticetrimstr']?.toString() ?? '',
      noticeauthormsg: json['noticeauthormsg']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      uploadHash: json['uploadHash']?.toString() ?? '',
      fetchedUrl: json['fetchedUrl']?.toString() ?? '',
      images: images,
    );
  }
}

// ==================== 编辑器实例状态（快照 v2） ====================

/// 编辑器会话状态 —— 可序列化的“编辑实例”主体。
///
/// 内存草稿与磁盘快照共用这一份结构：恢复快照 = 用这份结构重建
/// `EditorSession`，因此内容 / 页面数据 / 验证码答案 / 引用帖全部自包含。
class EditorSessionState {
  const EditorSessionState({
    required this.editorType,
    this.fid = '',
    this.tid = '',
    this.pid = '',
    this.title = '',
    this.content = '',
    this.pendingAids = const [],
    this.pageData = const PageFormDataSnapshot(),
    this.quotedPost,
    this.emojiMap = const {},
    this.identityKey = '',
    this.siteHost = '',
    this.uid = '',
    this.seccodeAnswer = '',
    this.secqaaAnswer = '',
    this.pageLoaded = false,
  });

  final String editorType;
  final String fid;
  final String tid;
  final String pid;
  final String title;
  final String content;
  final List<String> pendingAids;
  final PageFormDataSnapshot pageData;
  final Map<String, String>? quotedPost;
  final Map<String, String> emojiMap;

  /// 最小化 / 保存时的身份指纹（`host|uid`）与站点，用于恢复提示
  final String identityKey;
  final String siteHost;
  final String uid;

  /// 验证码答案（图片字节不保存：与服务端会话绑定）
  final String seccodeAnswer;
  final String secqaaAnswer;

  /// 页面数据是否已成功加载（false 时恢复后需要补一次页面请求）
  final bool pageLoaded;

  PageFormDataSnapshot get pageDataSnapshot => pageData;

  EditorType get type => EditorType.values.firstWhere(
    (e) => e.name == editorType,
    orElse: () => EditorType.comment,
  );

  /// 去除 BBCode 标签后的纯文本预览
  String get preview {
    final text = content.replaceAll(_bbcodePattern, '');
    return text.trim();
  }

  /// 纯文本字数
  int get wordCount => preview.replaceAll(RegExp(r'\s+'), '').length;

  static final RegExp _bbcodePattern = RegExp(r'\[/?[a-z0-9=,#]+\]');

  Map<String, dynamic> toJson() => {
    'editorType': editorType,
    'fid': fid,
    'tid': tid,
    'pid': pid,
    'title': title,
    'content': content,
    'pendingAids': pendingAids,
    'pageData': pageData.toJson(),
    'quotedPost': quotedPost,
    'emojiMap': emojiMap,
    'identityKey': identityKey,
    'siteHost': siteHost,
    'uid': uid,
    'seccodeAnswer': seccodeAnswer,
    'secqaaAnswer': secqaaAnswer,
    'pageLoaded': pageLoaded,
  };

  factory EditorSessionState.fromJson(Map<String, dynamic> json) {
    return EditorSessionState(
      editorType: json['editorType']?.toString() ?? '',
      fid: json['fid']?.toString() ?? '',
      tid: json['tid']?.toString() ?? '',
      pid: json['pid']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      pendingAids: _stringList(json['pendingAids']),
      pageData: PageFormDataSnapshot.fromJson(_stringKeyedMap(json['pageData'])),
      quotedPost: _nullableStringMap(json['quotedPost']),
      emojiMap: _stringMap(json['emojiMap']),
      identityKey: json['identityKey']?.toString() ?? '',
      siteHost: json['siteHost']?.toString() ?? '',
      uid: json['uid']?.toString() ?? '',
      seccodeAnswer: json['seccodeAnswer']?.toString() ?? '',
      secqaaAnswer: json['secqaaAnswer']?.toString() ?? '',
      pageLoaded: json['pageLoaded'] == true,
    );
  }
}

/// 编辑器媒体状态 —— 图片/附件的完整列表与预览映射。
class EditorMediaState {
  const EditorMediaState({
    this.images = const [],
    this.ignoredAids = const <String>{},
    this.aidToSrc = const {},
    this.attachments = const [],
    this.aidToAttachment = const {},
  });

  final List<Map<String, dynamic>> images;
  final Set<String> ignoredAids;
  final Map<String, String> aidToSrc;
  final List<Map<String, dynamic>> attachments;
  final Map<String, Map<String, String>> aidToAttachment;

  Map<String, dynamic> toJson() => {
    'images': images,
    'ignoredAids': ignoredAids.toList(),
    'aidToSrc': aidToSrc,
    'attachments': attachments,
    'aidToAttachment': aidToAttachment,
  };

  factory EditorMediaState.fromJson(Map<String, dynamic> json) {
    return EditorMediaState(
      images: _mapList(json['images']),
      ignoredAids: _stringList(json['ignoredAids']).toSet(),
      aidToSrc: _stringMap(json['aidToSrc']),
      attachments: _mapList(json['attachments']),
      aidToAttachment: _nestedStringMap(json['aidToAttachment']),
    );
  }
}

/// 编辑器界面状态 —— 滚动位置、预览/图片侧栏、已忽略提示等。
class EditorUiState {
  const EditorUiState({
    this.scrollOffset = 0,
    this.showPreview = false,
    this.showImagePanel = false,
    this.dismissedHints = const [],
    this.hasEmojiWarning = false,
    this.selectionBase,
    this.selectionExtent,
  });

  final double scrollOffset;
  final bool showPreview;
  final bool showImagePanel;
  final List<String> dismissedHints;
  final bool hasEmojiWarning;

  /// 光标 / 选区（恢复后尽力还原）
  final int? selectionBase;
  final int? selectionExtent;

  Map<String, dynamic> toJson() => {
    'scrollOffset': scrollOffset,
    'showPreview': showPreview,
    'showImagePanel': showImagePanel,
    'dismissedHints': dismissedHints,
    'hasEmojiWarning': hasEmojiWarning,
    'selectionBase': selectionBase,
    'selectionExtent': selectionExtent,
  };

  factory EditorUiState.fromJson(Map<String, dynamic> json) {
    return EditorUiState(
      scrollOffset: (json['scrollOffset'] as num?)?.toDouble() ?? 0,
      showPreview: json['showPreview'] == true,
      showImagePanel: json['showImagePanel'] == true,
      dismissedHints: _stringList(json['dismissedHints']),
      hasEmojiWarning: json['hasEmojiWarning'] == true,
      selectionBase: (json['selectionBase'] as num?)?.toInt(),
      selectionExtent: (json['selectionExtent'] as num?)?.toInt(),
    );
  }
}

/// 编辑器基线 —— “初始内容 / 上次已保存内容”，用于脏状态判定。
class EditorBaselineState {
  const EditorBaselineState({
    this.initialTitle = '',
    this.initialContent = '',
    this.initialPendingAids = const [],
    this.lastSavedTitle = '',
    this.lastSavedContent = '',
    this.lastSavedPendingAids = const [],
    this.hasUnsavedChanges = false,
  });

  final String initialTitle;
  final String initialContent;
  final List<String> initialPendingAids;
  final String lastSavedTitle;
  final String lastSavedContent;
  final List<String> lastSavedPendingAids;
  final bool hasUnsavedChanges;

  Map<String, dynamic> toJson() => {
    'initialTitle': initialTitle,
    'initialContent': initialContent,
    'initialPendingAids': initialPendingAids,
    'lastSavedTitle': lastSavedTitle,
    'lastSavedContent': lastSavedContent,
    'lastSavedPendingAids': lastSavedPendingAids,
    'hasUnsavedChanges': hasUnsavedChanges,
  };

  factory EditorBaselineState.fromJson(Map<String, dynamic> json) {
    return EditorBaselineState(
      initialTitle: json['initialTitle']?.toString() ?? '',
      initialContent: json['initialContent']?.toString() ?? '',
      initialPendingAids: _stringList(json['initialPendingAids']),
      lastSavedTitle: json['lastSavedTitle']?.toString() ?? '',
      lastSavedContent: json['lastSavedContent']?.toString() ?? '',
      lastSavedPendingAids: _stringList(json['lastSavedPendingAids']),
      hasUnsavedChanges: json['hasUnsavedChanges'] == true,
    );
  }
}

/// 一份完整的编辑器实例状态（内存草稿与磁盘快照共用）。
class EditorDraftData {
  const EditorDraftData({
    this.schemaVersion = currentSchemaVersion,
    required this.session,
    this.media = const EditorMediaState(),
    this.ui = const EditorUiState(),
    this.baseline = const EditorBaselineState(),
  });

  /// v2 = 实例级快照；v1 为旧的扁平快照（读取时自动迁移）
  static const int currentSchemaVersion = 2;

  final int schemaVersion;
  final EditorSessionState session;
  final EditorMediaState media;
  final EditorUiState ui;
  final EditorBaselineState baseline;

  /// 自动快照去重签名：内容/标题/待绑定图片/媒体数量
  String get signature => [
    session.title,
    session.content,
    session.pendingAids.join(','),
    media.images.map((e) => e['aid']?.toString() ?? '').join(','),
    media.attachments.map((e) => e['aid']?.toString() ?? '').join(','),
    session.seccodeAnswer,
    session.secqaaAnswer,
  ].join('\u0001');

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'session': session.toJson(),
    'media': media.toJson(),
    'ui': ui.toJson(),
    'baseline': baseline.toJson(),
  };

  factory EditorDraftData.fromJson(Map<String, dynamic> json) {
    return EditorDraftData(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 2,
      session: EditorSessionState.fromJson(_stringKeyedMap(json['session'])),
      media: EditorMediaState.fromJson(_stringKeyedMap(json['media'])),
      ui: EditorUiState.fromJson(_stringKeyedMap(json['ui'])),
      baseline: EditorBaselineState.fromJson(_stringKeyedMap(json['baseline'])),
    );
  }

  /// 旧版扁平快照 → v2。旧快照没有媒体/UI/基线，恢复时按“已保存”处理。
  factory EditorDraftData.fromLegacySnapshot(Map<String, dynamic> json) {
    final pageData = PageFormDataSnapshot.fromJson(
      _stringKeyedMap(json['pageData']),
    );
    final title = json['title']?.toString() ?? '';
    final content = json['content']?.toString() ?? '';
    final pendingAids = _stringList(json['pendingAids']);
    return EditorDraftData(
      session: EditorSessionState(
        editorType: json['editorType']?.toString() ?? '',
        fid: json['fid']?.toString() ?? '',
        tid: json['tid']?.toString() ?? '',
        pid: json['pid']?.toString() ?? '',
        title: title,
        content: content,
        pendingAids: pendingAids,
        pageData: pageData,
        quotedPost: _nullableStringMap(json['quotedPost']),
        emojiMap: _stringMap(json['emojiMap']),
        pageLoaded: pageData.formhash.isNotEmpty,
      ),
      baseline: EditorBaselineState(
        initialTitle: title,
        initialContent: content,
        initialPendingAids: pendingAids,
        lastSavedTitle: title,
        lastSavedContent: content,
        lastSavedPendingAids: pendingAids,
      ),
    );
  }
}

// ==================== EditorSnapshot ====================

/// 编辑器快照 —— 一份编辑器实例状态 + 快照元信息。
///
/// 恢复快照等价于重新构造一个编辑器实例；除刷新 formhash 外不需要额外请求。
class EditorSnapshot {
  const EditorSnapshot({
    required this.id,
    required this.sessionKey,
    required this.label,
    required this.createdAt,
    this.isManual = false,
    required this.data,
  });

  /// 唯一标识
  final String id;

  /// 分组 key（用于关联同一次编辑会话）
  final String sessionKey;

  /// 显示标签（如“发帖 - 技术区”）
  final String label;

  /// 快照创建时间
  final DateTime createdAt;

  /// true=手动保存，false=自动快照
  final bool isManual;

  /// 完整编辑器实例状态（v2）
  final EditorDraftData data;

  // ---- 兼容旧调用方的只读视图 ----
  String get editorType => data.session.editorType;
  String get title => data.session.title;
  String get content => data.session.content;
  List<String> get pendingAids => data.session.pendingAids;
  Map<String, String>? get quotedPost => data.session.quotedPost;
  String get tid => data.session.tid;
  String get pid => data.session.pid;
  String get fid => data.session.fid;
  PageFormDataSnapshot get pageData => data.session.pageData;
  Map<String, String> get emojiMap => data.session.emojiMap;
  String get preview => data.session.preview;
  int get wordCount => data.session.wordCount;
  String get signature => data.signature;
  String get identityKey => data.session.identityKey;
  String get siteHost => data.session.siteHost;

  Map<String, dynamic> toJson() => {
    'schemaVersion': EditorDraftData.currentSchemaVersion,
    'id': id,
    'sessionKey': sessionKey,
    'label': label,
    'createdAt': createdAt.toIso8601String(),
    'isManual': isManual,
    'data': data.toJson(),
  };

  factory EditorSnapshot.fromJson(Map<String, dynamic> json) {
    final rawData = json['data'];
    final data = rawData is Map
        ? EditorDraftData.fromJson(_stringKeyedMap(rawData))
        : EditorDraftData.fromLegacySnapshot(json);
    return EditorSnapshot(
      id: json['id']?.toString() ?? genId(),
      sessionKey: json['sessionKey']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      isManual: json['isManual'] == true,
      data: data,
    );
  }
}

// ==================== 序列化辅助 ====================

Map<String, dynamic> _stringKeyedMap(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const {};
}

Map<String, String> _stringMap(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
  }
  return const {};
}

Map<String, String>? _nullableStringMap(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
  }
  return null;
}

Map<String, Map<String, String>> _nestedStringMap(Object? raw) {
  if (raw is! Map) return const {};
  return raw.map((k, v) {
    final inner = v is Map
        ? v.map((ik, iv) => MapEntry(ik.toString(), iv?.toString() ?? ''))
        : <String, String>{};
    return MapEntry(k.toString(), inner);
  });
}

List<String> _stringList(Object? raw) {
  if (raw is Iterable) return raw.map((e) => e.toString()).toList();
  return const [];
}

List<Map<String, dynamic>> _mapList(Object? raw) {
  if (raw is! Iterable) return const [];
  return raw
      .whereType<Map>()
      .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
      .toList();
}

// ==================== 序列化辅助 ====================

extension EditorSnapshotCodec on EditorSnapshot {
  static String encodeList(List<EditorSnapshot> snapshots) =>
      jsonEncode(snapshots.map((e) => e.toJson()).toList());

  static List<EditorSnapshot> decodeList(String jsonStr) {
    final list = jsonDecode(jsonStr) as List<dynamic>;
    return list
        .map((e) => EditorSnapshot.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
