import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';

import 'package:mtbbs/core/app/assets/emoji_loader.dart';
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
import 'package:mtbbs/widgets/dialog/image_picker_sheet.dart';
import 'package:mtbbs/widgets/dialog/attachment_picker_sheet.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/dialog/quick_reply_dialog.dart';
import 'package:mtbbs/widgets/editor/captcha_field.dart';
import 'package:mtbbs/platform/optional/file_pick.dart';
import 'package:window_manager/window_manager.dart';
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

  const EditorPage({
    super.key,
    required this.type,
    this.tid = '',
    this.pid = '',
    this.fid = '',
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

class _EditorPageState extends State<EditorPage> with WindowListener {
  /// 当前活跃的编辑器实例栈（按打开顺序），仅顶层实例响应窗口关闭，
  /// 防止多开编辑器时底层实例误触发窗口关闭。
  static final List<_EditorPageState> _activeEditors = [];

  /// 窗口关闭处理进行中（防重复弹确认框/重复 close）
  bool _windowCloseInProgress = false;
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
    _session = EditorSession(
      editorType: widget.type,
      fid: widget.fid,
      tid: widget.tid,
      pid: widget.pid,
    )..emojiMap = Map<String, String>.from(EmojiService().map);

    // 图片管理（完整版持久持有；角标/预览/预检随其变更重建）
    _images = ForumImageController(
      contentCtl: _session.contentCtl,
      pageData: () => _session.pageData,
      uid: () => context.read<AuthProvider>().uid,
      fallbackFid: widget.fid,
      fallbackTid: widget.tid,
      fallbackPid: widget.pid,
    )..addListener(_onImagesChanged);

    // 迷你编辑器「展开为完整版」的内存草稿交接（调用方已先写快照保底）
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

    _toolbarCtl = BBCodeToolbarController(onAction: _handleToolbarItem);
    _session.titleCtl.addListener(_onContentChanged);
    _session.contentCtl.addListener(_onContentChanged);
    // 光标/选区变化 → 更新标记槽与（必要时）预览定位
    _session.contentCtl.addListener(_onEditingChanged);
    _lastSeenText = _session.contentCtl.text;
    _lastSeenTitle = _session.titleCtl.text;
    _anchors = bbAnchors(_lastSeenText);

    _doFetchPage();

    if (_isReply && widget.tid.isNotEmpty && widget.pid.isNotEmpty) {
      _doFetchQuotedPost();
    }

    // Windows：拦截窗口关闭（标题栏 X / Alt+F4），复用返回确认逻辑
    if (Platform.isWindows) {
      _activeEditors.add(this);
      windowManager.addListener(this);
      windowManager.setPreventClose(true);
    }

    // 快照：检查未清理的会话 → 添加到顶栏提示
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final historyProv = context.read<EditorHistoryProvider>();
      if (historyProv.hasSession(_session.sessionKey)) {
        _addHint('unexpected_close', '上次编辑器意外关闭，可在编辑历史中恢复');
      }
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
    // 旧身份草稿先落快照（有改动才写），随后整体清空
    try {
      if (_hasUnsavedChanges) _saveAutoSnapshot();
    } catch (_) {}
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
    _authRef?.removeListener(_onIdentityChanged);
    _session.titleCtl.removeListener(_onContentChanged);
    _session.contentCtl.removeListener(_onContentChanged);
    _session.contentCtl.removeListener(_onEditingChanged);
    _images.removeListener(_onImagesChanged);
    _images.dispose();
    _session.dispose();
    _contentFocusNode.dispose();
    _undoController.dispose();
    _editorScrollCtl.dispose();
    _gutterMeasureDebounce?.cancel();
    _previewDebounce?.cancel();
    _previewData.dispose();
    _autoSaveTimer?.cancel();
    if (!_isLeavingNormally && _hasUnsavedChanges) {
      try {
        _saveAutoSnapshot();
      } catch (_) {}
    }
    if (Platform.isWindows) {
      windowManager.removeListener(this);
      _activeEditors.remove(this);
      if (_activeEditors.isEmpty) {
        windowManager.setPreventClose(false);
      }
    }
    super.dispose();
  }

  /// Windows 窗口关闭事件（标题栏 X / Alt+F4 / taskbar close）。
  /// 仅顶层编辑器实例响应：弹确认框 → 通过则放行关闭，否则维持拦截。
  @override
  void onWindowClose() async {
    if (_windowCloseInProgress) return;
    if (_activeEditors.isEmpty || !identical(_activeEditors.last, this)) {
      return;
    }
    _windowCloseInProgress = true;
    final ok = await _requestExit();
    if (!ok) {
      _windowCloseInProgress = false; // 用户取消，恢复拦截
      return;
    }
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  // ==================== Build ====================

  @override
  Widget build(BuildContext context) => _buildPage(context);
}
