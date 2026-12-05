import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:mtbbs/models/editor_snapshot.dart';
import 'package:mtbbs/pages/editor/editor_draft_registry.dart';
import 'package:mtbbs/widgets/common/app_sheet.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';
import 'package:mtbbs/widgets/dialog/confirm_dialog.dart';

/// 后台编辑器悬浮胶囊 —— 挂在根 Navigator 之上，任意页面可见。
///
/// 只在「有后台草稿」且「没有编辑器打开」时显示；可拖动到窗口任意位置。
/// 单个草稿点按直接继续；多个草稿点按 / 长按弹出列表，逐个继续或放弃。
///
/// 拖动与点击的区分交给手势竞技场：`onPanStart` 一旦成立，`TapGestureRecognizer`
/// 就被拒绝，不会在拖动结束时误触发 `onTap`。另用 `_suppressTap` 兜底：
/// 每次新的按下（`onTapDown`）才解除抑制，拖动过程中始终保持抑制。
class EditorResumeCapsule extends StatefulWidget {
  const EditorResumeCapsule({super.key, required this.router});

  final GoRouter router;

  @override
  State<EditorResumeCapsule> createState() => _EditorResumeCapsuleState();
}

class _EditorResumeCapsuleState extends State<EditorResumeCapsule> {
  static const double _edgeGap = 16;

  /// 首次布局前用于估算位置/边界；测到真实尺寸后不再使用
  static const Size _fallbackSize = Size(112, 40);

  final GlobalKey _capsuleKey = GlobalKey();

  /// 胶囊左上角在窗口坐标系中的位置；null = 默认贴右缘垂直居中
  Offset? _position;
  Size _size = Size.zero;

  /// 拖动起点（胶囊位置 / 指针全局位置），按增量计算，避免依赖重建时序
  Offset? _dragOrigin;
  Offset? _pointerOrigin;

  bool _suppressTap = false;
  bool _dragging = false;

  /// 草稿列表面板打开期间隐藏胶囊，避免压在面板上方
  bool _sheetOpen = false;

  Size get _effectiveSize => _size.isEmpty ? _fallbackSize : _size;

  EditorDraftRegistry get _registry => EditorDraftRegistry.instance;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_registry.count, _registry.openEditors]),
      builder: (context, _) {
        if (_sheetOpen ||
            _registry.count.value == 0 ||
            _registry.openEditors.value > 0) {
          return const SizedBox.shrink();
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final viewport = constraints.biggest;
            final insets = MediaQuery.paddingOf(context);
            final position = _clamp(
              _position ?? _defaultPosition(viewport, insets),
              viewport,
              insets,
            );
            _ensureMeasured();
            return Stack(
              children: [
                Positioned(
                  left: position.dx,
                  top: position.dy,
                  child: MouseRegion(
                    cursor: _dragging
                        ? SystemMouseCursors.grabbing
                        : SystemMouseCursors.grab,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // 新的按下 = 一次新的点击候选；若随后成为拖动会被置回 true
                      onTapDown: (_) => _suppressTap = false,
                      onTap: () {
                        if (_suppressTap) return;
                        _onTapCapsule();
                      },
                      onLongPress: () {
                        if (_suppressTap) return;
                        _showDraftList();
                      },
                      onPanStart: (details) {
                        _suppressTap = true;
                        _dragging = true;
                        _dragOrigin = position;
                        _pointerOrigin = details.globalPosition;
                        setState(() {});
                      },
                      onPanUpdate: (details) {
                        final origin = _dragOrigin;
                        final pointer = _pointerOrigin;
                        if (origin == null || pointer == null) return;
                        final moved =
                            origin + (details.globalPosition - pointer);
                        setState(
                          () => _position = _clamp(
                            moved,
                            viewport,
                            insets,
                          ),
                        );
                      },
                      onPanEnd: (_) => _endDrag(),
                      onPanCancel: _endDrag,
                      child: _buildCapsule(context),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildCapsule(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final count = _registry.count.value;
    return Material(
      key: _capsuleKey,
      color: cs.secondaryContainer,
      elevation: 4,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_note, size: 18, color: cs.onSecondaryContainer),
            const SizedBox(width: 6),
            Text(
              count > 1 ? '编辑中 $count' : '编辑中',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: cs.onSecondaryContainer,
              ),
            ),
            IconButton(
              icon: Icon(
                Icons.close,
                size: 14,
                color: cs.onSecondaryContainer,
              ),
              // 胶囊在根 Navigator 之上，没有 Overlay 祖先，不能用 Tooltip
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: _onTapClose,
            ),
          ],
        ),
      ),
    );
  }

  void _onTapCapsule() {
    final drafts = _registry.drafts;
    if (drafts.isEmpty) return;
    if (drafts.length == 1) {
      _resume(drafts.first);
      return;
    }
    _showDraftList();
  }

  void _onTapClose() {
    final drafts = _registry.drafts;
    if (drafts.isEmpty) return;
    if (drafts.length == 1) {
      _discard(drafts.first);
      return;
    }
    _showDraftList();
  }

  void _showDraftList() {
    final navContext = rootNavigatorKey.currentContext;
    if (navContext == null) return;
    final drafts = _registry.drafts;
    if (drafts.isEmpty) return;
    setState(() => _sheetOpen = true);
    showAppSheet<void>(
      context: navContext,
      maxHeight: 520,
      builder: (sheetContext) => AppSheetScaffold(
        title: '后台草稿（${drafts.length}）',
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined, size: 20),
            tooltip: '全部放弃',
            onPressed: () => _discardAll(sheetContext),
          ),
        ],
        child: ListView.separated(
          padding: const EdgeInsets.only(bottom: 12),
          itemCount: drafts.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) => _buildDraftTile(sheetContext, drafts[i]),
        ),
      ),
    ).whenComplete(() {
      if (!mounted) return;
      setState(() => _sheetOpen = false);
    });
  }

  Widget _buildDraftTile(BuildContext sheetContext, LiveEditorDraft draft) {
    final cs = Theme.of(sheetContext).colorScheme;
    final s = draft.data.session;
    final target = [
      if (s.fid.isNotEmpty) 'fid ${s.fid}',
      if (s.tid.isNotEmpty) 'tid ${s.tid}',
      if (s.pid.isNotEmpty) 'pid ${s.pid}',
    ].join(' · ');
    final meta = [
      if (s.siteHost.isNotEmpty) s.siteHost,
      _formatTime(draft.updatedAt),
      if (draft.data.media.images.isNotEmpty)
        '图片 ${draft.data.media.images.length}',
      if (draft.data.media.attachments.isNotEmpty)
        '附件 ${draft.data.media.attachments.length}',
    ].join(' · ');

    return ListTile(
      dense: true,
      leading: Icon(_typeIcon(s.type), size: 20, color: cs.primary),
      title: Text(
        draft.displayTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        [
          _typeLabel(s.type),
          if (target.isNotEmpty) target,
          meta,
        ].where((e) => e.isNotEmpty).join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.close, size: 18),
        tooltip: '放弃',
        onPressed: () {
          Navigator.of(sheetContext).pop();
          _discard(draft);
        },
      ),
      onTap: () {
        Navigator.of(sheetContext).pop();
        _resume(draft);
      },
    );
  }

  Future<void> _discardAll(BuildContext sheetContext) async {
    final ok = await showConfirmDialog(
      sheetContext,
      title: '放弃全部后台草稿？',
      message: '未提交的内容会尽量保存到编辑历史，可在「编辑历史」中找回。',
      confirmText: '全部放弃',
      danger: true,
    );
    if (ok != true) return;
    if (sheetContext.mounted) Navigator.of(sheetContext).pop();
    _registry.discardAll();
    showToast('已放弃全部后台编辑');
  }

  Future<void> _discard(LiveEditorDraft draft) async {
    final context = rootNavigatorKey.currentContext;
    if (context == null) return;
    final ok = await showConfirmDialog(
      context,
      title: '放弃后台编辑？',
      message: '未提交的内容会尽量保存到编辑历史，可在「编辑历史」中找回。',
      confirmText: '放弃',
      danger: true,
    );
    if (ok != true) return;
    _registry.discard(draft.sessionKey);
    showToast('已放弃后台编辑');
  }

  void _resume(LiveEditorDraft draft) {
    final taken = _registry.takeByKey(draft.sessionKey);
    if (taken == null) return;
    final s = taken.data.session;
    final query = <String, String>{
      'type': s.editorType,
      if (s.fid.isNotEmpty) 'fid': s.fid,
      if (s.tid.isNotEmpty) 'tid': s.tid,
      if (s.pid.isNotEmpty) 'pid': s.pid,
    };
    widget.router.push(
      Uri(path: '/editor', queryParameters: query).toString(),
      extra: taken,
    );
  }

  void _endDrag() {
    if (!mounted) return;
    if (!_dragging && _dragOrigin == null) return;
    _dragOrigin = null;
    _pointerOrigin = null;
    setState(() => _dragging = false);
  }

  /// 拖拽会改变胶囊尺寸/位置：布局完成后取真实尺寸，用于贴边与边界钳制。
  void _ensureMeasured() {
    if (!_size.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = _capsuleKey.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      if (box.size == _size) return;
      setState(() => _size = box.size);
    });
  }

  Offset _defaultPosition(Size viewport, EdgeInsets insets) {
    final size = _effectiveSize;
    return Offset(
      viewport.width - insets.right - _edgeGap - size.width,
      (viewport.height - size.height) / 2,
    );
  }

  Offset _clamp(Offset position, Size viewport, EdgeInsets insets) {
    final size = _effectiveSize;
    final minX = insets.left + _edgeGap;
    final minY = insets.top + _edgeGap;
    final maxX = viewport.width - insets.right - _edgeGap - size.width;
    final maxY = viewport.height - insets.bottom - _edgeGap - size.height;
    return Offset(
      position.dx.clamp(minX, maxX < minX ? minX : maxX),
      position.dy.clamp(minY, maxY < minY ? minY : maxY),
    );
  }
}

String _typeLabel(EditorType type) {
  switch (type) {
    case EditorType.post:
      return '发帖';
    case EditorType.comment:
      return '评论';
    case EditorType.reply:
      return '回复';
    case EditorType.editPost:
      return '编辑帖子';
    case EditorType.editReply:
      return '编辑评论';
  }
}

IconData _typeIcon(EditorType type) {
  switch (type) {
    case EditorType.post:
      return Icons.post_add_outlined;
    case EditorType.comment:
      return Icons.comment_outlined;
    case EditorType.reply:
      return Icons.reply_outlined;
    case EditorType.editPost:
      return Icons.edit_note_outlined;
    case EditorType.editReply:
      return Icons.edit_outlined;
  }
}

String _formatTime(DateTime time) {
  final now = DateTime.now();
  final sameDay =
      now.year == time.year && now.month == time.month && now.day == time.day;
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  if (sameDay) return '$hh:$mm';
  return '${time.month}/${time.day} $hh:$mm';
}
