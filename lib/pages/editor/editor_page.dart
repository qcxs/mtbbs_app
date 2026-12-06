import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:mtbbs/core/app/assets/emoji_loader.dart';
import 'package:mtbbs/core/app/guard/editor_activity.dart';
import 'package:mtbbs/core/app/runtime/event_bus.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/core/parser/page_fetcher.dart';
import 'package:mtbbs/core/utils/cache_utils.dart';
import 'package:mtbbs/core/utils/clipboard_helper.dart';
import 'package:mtbbs/core/utils/logger.dart';
import 'package:mtbbs/core/utils/ui/screen_size_ext.dart';
import 'package:mtbbs/api/forum/post/upload.dart' as upload_api;
import 'package:mtbbs/services/api_service.dart';
import 'package:mtbbs/core/utils/shortcut_helper.dart';
import 'package:mtbbs/config/toolbar_config.dart';
import 'package:mtbbs/auth/providers/auth_provider.dart';
import 'package:mtbbs/providers/settings_provider.dart';
import 'package:mtbbs/providers/history_provider.dart';
import 'package:mtbbs/models/browse_record.dart';
import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/widgets/bbcode/bbcode_toolbar.dart';
import 'package:mtbbs/widgets/common/history_picker.dart';
import 'package:mtbbs/widgets/common/identity_avatar_button.dart';
import 'package:mtbbs/widgets/common/action_bar/action_spec.dart';
import 'package:mtbbs/widgets/common/action_bar/app_action_registry.dart';
import 'package:mtbbs/widgets/common/action_bar/responsive_action_bar.dart';
import 'package:mtbbs/widgets/dialog/image_picker_sheet.dart';
import 'package:mtbbs/widgets/dialog/attachment_picker_sheet.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/dialog/quick_reply_dialog.dart';
import 'package:mtbbs/widgets/editor/captcha_field.dart';
import 'package:mtbbs/platform/optional/file_pick.dart';
import 'package:mtbbs/widgets/layout/page_error_widget.dart';
import 'package:mtbbs/widgets/thread/quoted_post_card.dart';
import 'package:mtbbs/providers/editor_history_provider.dart';
import 'package:mtbbs/pages/editor/editor_precheck.dart';
import 'package:mtbbs/pages/editor/editor_session.dart';
import 'package:mtbbs/pages/editor/forum_image_controller.dart';
import 'package:mtbbs/pages/editor/editor_dialogs.dart';
import 'package:mtbbs/pages/editor/editor_draft_handoff.dart';
import 'package:mtbbs/pages/editor/editor_interactions.dart';
import 'package:mtbbs/pages/editor/editor_intents.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/pages/editor/mt_image_sheet.dart';
import 'package:mtbbs/pages/editor/md_import_sheet.dart';
import 'package:mtbbs/services/mt_image_hosting.dart';
import 'package:mtbbs/services/clipboard_paste.dart';
import 'package:mtbbs/widgets/editor/editor_hint_bar.dart';
import 'package:mtbbs/widgets/editor/editor_preview.dart';
import 'package:mtbbs/widgets/editor/editor_line_metrics.dart';
import 'package:mtbbs/widgets/editor/editor_selection_toolbar.dart';
import 'package:mtbbs/widgets/editor/block_marker_gutter.dart';
import 'package:mtbbs/core/parser/bbcode/bbcode_anchors.dart';
import 'package:mtbbs/core/parser/bbcode/bbcode_blocks.dart';
import 'package:mtbbs/core/parser/bbcode/bbcode_source_lines.dart';
import 'package:mtbbs/core/parser/bbcode/bbcode_selection_highlight.dart';

part 'editor_media.dart';
part 'editor_pickers.dart';
part 'editor_toolbar_actions.dart';
part 'editor_hints.dart';
part 'editor_page_fetch.dart';
part 'editor_page_changes.dart';
part 'editor_page_actions.dart';
part 'editor_page_layout.dart';
part 'editor_page_locator.dart';

/// 编辑器页面
///
/// 参数（通过 query parameters 传入）：
///   type — post（发帖）/ comment（评论）/ reply（回复评论）
///          / editPost（编辑帖子）/ editReply（编辑评论）
///   tid  — 帖子 ID / pid — 帖子/评论 ID / fid — 版块 ID
class EditorPage extends StatefulWidget {
  final EditorType type;
  final String tid;
  final String pid;
  final String fid;

  /// 恢复来源（内存草稿 / 磁盘快照）；null = 普通新编辑器
  final EditorRestoreSource? restore;

  const EditorPage({
    super.key,
    required this.type,
    this.tid = '',
    this.pid = '',
    this.fid = '',
    this.restore,
  });

  @override
  State<EditorPage> createState() => _EditorPageState();
}

/// 附件管理面板的响应式数据
class _AttachmentSheetData {
  final List<Map<String, dynamic>> attachments;
  final bool loading;
  const _AttachmentSheetData(this.attachments, this.loading);
}

class _EditorPageState extends State<EditorPage> {
  /// 「最小化」：会话已转交 [EditorDraftRegistry]，dispose 时不能销毁它
  bool _handedOffToBackground = false;

  /// 身份切换守卫的编辑器句柄（注册到 [EditorActivity]）
  late final OpenEditorHandle _identityHandle = OpenEditorHandle(
    wordCount: () => _session.toState().wordCount,
    hasUnsavedChanges: () => _hasUnsavedChanges,
    close: _closeForIdentitySwitch,
  );

  /// 「最小化」后允许立即 pop（跳过未保存确认；内容已在内存与自动快照里）
  bool _allowPop = false;

  /// 本次是从后台草稿恢复的（跳过「上次异常关闭」提示）
  bool _restoredFromBackground = false;

  /// 是否已把本次打开登记进 [EditorDraftRegistry.openEditors]（帧末登记）
  bool _editorOpenMarked = false;

  /// 后台草稿最小化时的身份指纹；与当前身份不同则按新身份重建
  String? _restoredIdentityKey;

  /// 后台草稿最小化时的编辑区滚动位置（恢复后跳回）
  double? _restoredScrollOffset;
  // ==================== 共享内核 ====================
  //
  // 内容/标题控制器、页面数据、引用帖、快照 key、提交协议都收敛到
  // [EditorSession]，完整版与迷你版共用（见 docs/06）。界面侧直接读写
  // `_session.xxx`，不再保留转发层。
  late final EditorSession _session;

  // ==================== 核心控制器 ====================
  final _contentFocusNode = FocusNode();
  final _undoController = UndoHistoryController();

  // ==================== 锚点标记槽 / 跨区定位 ====================
  //
  // 编辑区与预览区各带一个标记槽：当前锚点的标记换成箭头，点标记可跳到另一
  // 个区。两边**共用同一份锚点表**（[_anchors]）——id 就是跨区对应的全部依据，
  // y 只是各自渲染树里的真实位置（编辑区问 RenderEditable，预览区问挂在该
  // 锚点 widget 上的 GlobalKey）。
  //
  // 见 `core/parser/bbcode_anchors.dart` 与 `widgets/editor/editor_preview.dart`。

  /// 当前源码的锚点表（内容变了才重算）
  List<BbAnchor> _anchors = const [];

  /// 编辑区正文容器（标记槽与它共用一个 Stack 坐标系）
  final _editorContentKey = GlobalKey();

  /// BBCode 工具栏（选择菜单避让时用来测量它的底边）
  final _toolbarKey = GlobalKey();

  /// 预览面板句柄（用于"点编辑区标记 → 预览定位"）
  final _previewKey = GlobalKey<EditorPreviewState>();
  final _editorScrollCtl = ScrollController();

  /// 编辑区每个锚点的标记位置
  List<BlockMark> _editorMarks = const [];

  /// 两个标记槽共用的"当前锚点"（光标所在锚点；标记槽里显示为箭头）
  int? _activeAnchor;

  String _lastSeenText = '';

  /// 上一次"文本变化"时看到的标题。与 [_lastSeenText] 配合，用于在
  /// `_onContentChanged` 里区分"文本变了"和"只是选区变了"（见该处注释）。
  String _lastSeenTitle = '';

  Timer? _gutterMeasureDebounce;
  bool _gutterMeasureScheduled = false;

  /// 最近一次测量时的窗口宽度（用于宽度变化后重算标记位置）
  double? _lastGutterWidth;
  bool _showPreview = false;

  /// 宽屏图片侧栏是否展开（仅完整版编辑器；窄屏仍用底部抽屉）
  bool _showImagePanel = false;
  Timer? _previewDebounce;
  final ValueNotifier<EditorPreviewData> _previewData = ValueNotifier(
    const EditorPreviewData.empty(),
  );
  bool _isSubmitting = false;
  bool _loadingPage = false;
  String? _pageError;

  bool _loadingQuoted = false;
  String? _quotedError;

  /// AID → 附件信息映射（用于预览时替换 [attach]）
  Map<String, Map<String, String>> _aidToAttachment = {};

  /// 图片管理（状态与动作的唯一实现，见 forum_image_controller.dart）。
  /// 编辑器生命周期内持久：预览的 aidToSrc、工具栏角标、提交前预检、剪贴板上传都读它。
  late final ForumImageController _images;

  /// 附件列表（编辑器生命周期内持久，供附件管理面板使用）
  List<Map<String, dynamic>> _attachmentList = [];
  bool _loadingAttachments = false;

  /// 响应式数据（附件管理面板）
  final ValueNotifier<_AttachmentSheetData> _attachmentSheetDataNotifier =
      ValueNotifier(const _AttachmentSheetData([], false));

  late final BBCodeToolbarController _toolbarCtl;
  final MtImageHosting _mtImageHosting = MtImageHosting();

  // ==================== 快照相关 ====================
  String _initialTitle = '';
  String _initialContent = '';
  Set<String> _initialPendingAids = {};
  String _lastSavedTitle = '';
  String _lastSavedContent = '';
  Set<String> _lastSavedPendingAids = {};
  bool _hasUnsavedChanges = false;
  bool _isLeavingNormally = false;
  Timer? _autoSaveTimer;
  bool _initialSnapshotSaved = false;

  // ---- 身份监听：编辑器打开期间切站点/切账号 → 按新身份重建 ----
  //
  // 页面数据里的 formhash 属于打开编辑器时的那个身份，换身份后继续提交会把
  // 旧账号的 formhash 发给新账号（或反之），服务端必然拒绝，还可能串状态。
  AuthProvider? _authRef;
  String _identityKey = '';
  bool _identityBound = false;
  bool _identityRebuilding = false;

  /// 重建期间又发生了身份变化（极少见）：等本轮结束再重建一次
  bool _identityRebuildQueued = false;

  /// 页面数据请求代次：身份重建 / 刷新后，旧请求的返回值直接丢弃
  int _pageFetchEpoch = 0;

  // ==================== 提示系统 ====================
  final Set<String> _dismissedHints = {};
  bool _hasEmojiWarning = false;

  bool get _isPost =>
      widget.type == EditorType.post || widget.type == EditorType.editPost;
  bool get _isReply => widget.type == EditorType.reply;
  bool get _isEdit =>
      widget.type == EditorType.editPost || widget.type == EditorType.editReply;

  String get _pageTitle => _session.pageTitle;

  /// 编辑器绑定的网页地址（「在浏览器中打开」用）
  ///
  /// 优先用抓取页面数据时的真实 URL（Discuz 的 action=post/comment/reply 页），
  /// 未加载成功时退回帖子页 / 版块页，保证菜单项始终有落点。
  String get _editorWebUrl {
    final fetched = _session.pageData.fetchedUrl;
    if (fetched.isNotEmpty) {
      // fetchedUrl 可能是站内相对路径（PageFetcher.buildUrl 的返回值）
      if (fetched.startsWith('http://') || fetched.startsWith('https://')) {
        return fetched;
      }
      final base = SiteStore.instance.baseUrl;
      return fetched.startsWith('/') ? '$base$fetched' : '$base/$fetched';
    }
    final base = SiteStore.instance.baseUrl;
    if (_session.tid.isNotEmpty) {
      return '$base/forum.php?mod=viewthread&tid=${_session.tid}';
    }
    if (_session.fid.isNotEmpty) {
      return '$base/forum.php?mod=forumdisplay&fid=${_session.fid}';
    }
    return base;
  }

  @override
  void initState() {
    super.initState();

    // 恢复来源：胶囊 / 快照页在跳转前已准备好（内存草稿已从注册表取出，
    // 磁盘快照以 extra 传入）。没有显式来源时，尝试按目标自动续写。
    // takeByTarget 的计数通知会推迟到帧末，因此在 initState 调用是安全的。
    final explicit = widget.restore;
    final restored =
        explicit ??
        (widget.type == EditorType.post
            ? null
            : EditorDraftRegistry.instance.takeByTarget(
                type: widget.type,
                fid: widget.fid,
                tid: widget.tid,
                pid: widget.pid,
              ));
    final restoredData = restored?.data;
    _restoredFromBackground = restored != null;
    final restoredIdentity = restoredData?.session.identityKey ?? '';
    _restoredIdentityKey = restoredIdentity.isEmpty ? null : restoredIdentity;

    // 打开计数用于隐藏胶囊；同样推迟到帧末，避免 build 期通知
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _editorOpenMarked = true;
      EditorDraftRegistry.instance.markEditorOpened();
    });
    EditorActivity.registerOpenEditor(_identityHandle);

    _session = switch (restored) {
      LiveEditorDraft draft => draft.session,
      SnapshotEditorDraft draft => EditorSession.fromState(draft.data.session),
      null =>
        EditorSession(
          editorType: widget.type,
          fid: widget.fid,
          tid: widget.tid,
          pid: widget.pid,
        )..emojiMap = Map<String, String>.from(EmojiService().map),
    };

    // 图片管理（完整版持久持有；角标/预览/预检随其变更重建）
    _images = ForumImageController(
      contentCtl: _session.contentCtl,
      pageData: () => _session.pageData,
      uid: () => context.read<AuthProvider>().uid,
      fallbackFid: widget.fid,
      fallbackTid: widget.tid,
      fallbackPid: widget.pid,
    );

    if (restoredData != null) {
      final media = restoredData.media;
      // 在添加监听前恢复，避免 restoreState 的 notifyListeners 在 initState 里
      // 触发 _setState
      _images.restoreState(
        list: media.images,
        ignoredAids: media.ignoredAids,
        srcByAid: media.aidToSrc,
      );
      if (restored is LiveEditorDraft && restored.undoValue != null) {
        _undoController.value = restored.undoValue!;
      }

      final ui = restoredData.ui;
      _restoredScrollOffset = ui.scrollOffset;
      _showPreview = ui.showPreview;
      _showImagePanel = ui.showImagePanel;
      _dismissedHints.addAll(ui.dismissedHints);
      _hasEmojiWarning = ui.hasEmojiWarning;

      final baseline = restoredData.baseline;
      _initialTitle = baseline.initialTitle;
      _initialContent = baseline.initialContent;
      _initialPendingAids = Set.of(baseline.initialPendingAids);
      _lastSavedTitle = baseline.lastSavedTitle;
      _lastSavedContent = baseline.lastSavedContent;
      _lastSavedPendingAids = Set.of(baseline.lastSavedPendingAids);
      _hasUnsavedChanges = baseline.hasUnsavedChanges;

      // 附件列表与 [attach] 预览映射一并恢复：恢复后不再请求附件接口
      _attachmentList = List<Map<String, dynamic>>.from(media.attachments);
      _aidToAttachment = {
        for (final e in media.aidToAttachment.entries)
          e.key: Map<String, String>.from(e.value),
      };
      _attachmentSheetDataNotifier.value = _AttachmentSheetData(
        _attachmentList,
        false,
      );

      // 光标 / 选区（越界时丢弃）
      final base = ui.selectionBase;
      final extent = ui.selectionExtent;
      final textLength = _session.contentCtl.text.length;
      if (base != null &&
          extent != null &&
          base >= 0 &&
          extent >= 0 &&
          base <= textLength &&
          extent <= textLength) {
        _session.contentCtl.selection = TextSelection(
          baseOffset: base,
          extentOffset: extent,
        );
      }

      _loadingPage = false;
      _pageError = null;
      _loadingQuoted = false;
      _quotedError = null;
    }
    _images.addListener(_onImagesChanged);

    // 迷你编辑器「展开为完整版」的内存草稿交接（调用方已先写快照保底）
    if (restored == null) {
      final draft = EditorDraftHandoff.take(
        type: widget.type,
        tid: widget.tid,
        pid: widget.pid,
      );
      if (draft != null && draft.isNotEmpty) {
        _session.contentCtl.text = draft;
        _session.contentCtl.selection = TextSelection.collapsed(
          offset: draft.length,
        );
      }
    }

    _toolbarCtl = BBCodeToolbarController(onAction: _handleToolbarItem);
    _session.titleCtl.addListener(_onContentChanged);
    _session.contentCtl.addListener(_onContentChanged);
    // 光标/选区变化 → 更新标记槽与（必要时）预览定位
    _session.contentCtl.addListener(_onEditingChanged);
    _lastSeenText = _session.contentCtl.text;
    _lastSeenTitle = _session.titleCtl.text;
    _anchors = bbAnchors(_lastSeenText);

    // 请求策略（docs/06）：
    // - 新编辑器：正常抓页面；
    // - 内存草稿：页面已加载就**零请求**，未加载才补一次；
    // - 磁盘快照：只刷新会话（formhash/uploadHash/验证码），不拉图片/附件。
    if (restored == null) {
      _doFetchPage();
    } else if (restored is LiveEditorDraft) {
      if (!restoredData!.session.pageLoaded) {
        _doFetchPage(preserveContent: true);
      }
    } else if (restored is SnapshotEditorDraft) {
      if (restored.refreshSession) {
        _doFetchPage(
          preserveContent: true,
          fetchMedia: false,
          soft: true,
        );
      }
    }

    // 引用帖同样复用内存里已加载的数据；只有新打开的回复编辑器才拉取
    if (restored == null &&
        _isReply &&
        widget.tid.isNotEmpty &&
        widget.pid.isNotEmpty) {
      _doFetchQuotedPost();
    }

    // 后台恢复：回到上次的滚动位置（内容高度可能仍在变化，只做一次尽力恢复）
    if (_restoredScrollOffset != null) {
      _restoreScrollAfterFrame();
    }

    // 快照：检查未清理的会话 → 添加到顶栏提示
    // （后台恢复的会话本来就有快照，不能误报"上次异常关闭"）
    if (!_restoredFromBackground) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final historyProv = context.read<EditorHistoryProvider>();
        if (historyProv.hasSession(_session.sessionKey)) {
          _addHint('unexpected_close', '上次编辑器意外关闭，可在编辑历史中恢复');
        }
      });
    }
  }

  void _restoreScrollAfterFrame() {
    final offset = _restoredScrollOffset;
    if (offset == null) return;
    _restoredScrollOffset = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editorScrollCtl.hasClients) return;
      _editorScrollCtl.jumpTo(
        offset.clamp(0.0, _editorScrollCtl.position.maxScrollExtent),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_identityBound) return;
    _identityBound = true;
    _authRef = context.read<AuthProvider>();
    _identityKey = _currentIdentityKey();
    _authRef!.addListener(_onIdentityChanged);

    // 后台草稿属于最小化时的身份：身份已变则按新身份重建（先写快照保底）
    final restoredKey = _restoredIdentityKey;
    _restoredIdentityKey = null;
    if (restoredKey != null && restoredKey != _identityKey) {
      AppLogger.i('EDITOR', '后台草稿身份已变，按当前身份重建');
      unawaited(_rebuildForNewIdentity());
    }
  }

  /// 站点 + 账号的身份指纹（formhash 的作用域）
  String _currentIdentityKey() {
    final auth = _authRef ?? context.read<AuthProvider>();
    return '${SiteStore.instance.host}|${auth.uid}';
  }

  /// 编辑期间切换了站点或账号 —— 不退出，按新身份**重建**编辑器。
  ///
  /// 旧身份的内存状态（formhash / 图片 / 引用帖 / 正文）全部丢弃；有未提交内容时
  /// 先写自动快照保底，可在「编辑历史」里找回。重建后重新抓取页面数据，编辑页
  /// （editPost/editReply）会按新身份重新填充标题与正文。
  void _onIdentityChanged() {
    if (!mounted) return;
    // 正在提交 / 收进后台 / 被身份切换守卫关闭：不再重建
    if (_isLeavingNormally || _handedOffToBackground) return;
    final key = _currentIdentityKey();
    if (key == _identityKey) return;
    _identityKey = key;
    if (_identityRebuilding) {
      _identityRebuildQueued = true;
      return;
    }
    unawaited(_rebuildForNewIdentity());
  }

  Future<void> _rebuildForNewIdentity() async {
    _identityRebuilding = true;
    // 旧身份草稿先落**手动快照**（不受最短字数限制），随后整体清空。
    // 身份变化可能来自登录/切站/切号，短草稿也不能丢。
    try {
      if (_hasUnsavedChanges) {
        await context.read<EditorHistoryProvider>().addManualSnapshot(
          _buildSnapshot(isManual: true),
        );
      }
    } catch (e) {
      AppLogger.w('EDITOR', 'identity rebuild snapshot failed: $e');
    }
    _autoSaveTimer?.cancel();
    // 让仍在飞行的旧身份请求作废
    _pageFetchEpoch++;
    _session.titleCtl.clear();
    _session.contentCtl.clear();
    _session.contentCtl.pendingAids.clear();
    _session.pageData = const PageFormData();
    _session.quotedPost = null;
    _images.reset();
    _aidToAttachment = {};
    _attachmentList = [];
    _attachmentSheetDataNotifier.value = const _AttachmentSheetData([], false);
    _previewData.value = const EditorPreviewData.empty();
    _anchors = const [];
    _lastSeenText = '';
    _activeAnchor = null;
    _editorMarks = const [];
    _initialTitle = '';
    _initialContent = '';
    _initialPendingAids = {};
    _lastSavedTitle = '';
    _lastSavedContent = '';
    _lastSavedPendingAids = {};
    _hasUnsavedChanges = false;
    _initialSnapshotSaved = false;
    _hasEmojiWarning = false;
    _pageError = null;
    _quotedError = null;
    _showImagePanel = false;
    _setState(() {});
    showToast('身份已切换，编辑器已按新身份重建');
    try {
      // 用新身份重新取 formhash / 图片 / 引用帖
      await _doFetchPage(preserveContent: false);
      if (mounted && _isReply && widget.tid.isNotEmpty && widget.pid.isNotEmpty) {
        await _doFetchQuotedPost();
      }
    } finally {
      _identityRebuilding = false;
      if (_identityRebuildQueued && mounted) {
        _identityRebuildQueued = false;
        unawaited(_rebuildForNewIdentity());
      }
    }
  }

  void _focusContent() => _contentFocusNode.requestFocus();

  /// setState 安全包装：part 文件中的扩展方法无法访问 @protected 的 setState，
  /// 统一通过本方法触发重建（自带 mounted 判断）。
  void _setState(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  /// 图片管理数据变更 → 重建页面（角标/预览/信息面板随之刷新）
  void _onImagesChanged() => _setState(() {});

  @override
  void dispose() {
    EditorActivity.unregisterOpenEditor(_identityHandle);
    if (_editorOpenMarked) EditorDraftRegistry.instance.markEditorClosed();
    _authRef?.removeListener(_onIdentityChanged);
    _session.titleCtl.removeListener(_onContentChanged);
    _session.contentCtl.removeListener(_onContentChanged);
    _session.contentCtl.removeListener(_onEditingChanged);
    _images.removeListener(_onImagesChanged);
    _images.dispose();
    // 最小化时会话已转交后台，控制器必须继续存活
    if (!_handedOffToBackground) _session.dispose();
    _contentFocusNode.dispose();
    _undoController.dispose();
    _editorScrollCtl.dispose();
    _gutterMeasureDebounce?.cancel();
    _previewDebounce?.cancel();
    _previewData.dispose();
    _autoSaveTimer?.cancel();
    if (!_handedOffToBackground &&
        !_isLeavingNormally &&
        _hasUnsavedChanges) {
      try {
        _saveAutoSnapshot();
      } catch (_) {}
    }
    super.dispose();
  }

  // ==================== Build ====================

  @override
  Widget build(BuildContext context) => _buildPage(context);
}
