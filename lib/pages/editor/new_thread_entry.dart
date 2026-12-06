import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/widgets/common/toast_utils.dart';

/// 打开「发帖」入口。
///
/// 底部导航 AppBar、宽屏侧边栏、Windows 自绘标题栏共用这一份实现：
/// - 站点无可发帖版块 → 提示
/// - 只有一个版块 → 直接进编辑器
/// - 多个版块 → 先选版块
void startNewThread(BuildContext context) {
  final forums = SiteStore.instance.forums;
  if (forums.isEmpty) {
    showToast('无可发帖的版块');
    return;
  }
  if (forums.length == 1) {
    context.push('/editor?type=post&fid=${forums.keys.first}');
    return;
  }
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('选择版块'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: SiteStore.instance.defaultForumOrder
              .where((fid) => forums.containsKey(fid))
              .map(
                (fid) => ListTile(
                  leading: const Icon(Icons.forum),
                  title: Text(forums[fid] ?? fid),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    context.push('/editor?type=post&fid=$fid');
                  },
                ),
              )
              .toList(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('取消'),
        ),
      ],
    ),
  );
}
