/// 写操作场景：发帖（fid）/ 评论与回复评论（tid+reppid）/ 修改帖子与评论（tid+pid）/ 删除收藏（favid）
library;

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:mtbbs/api/forum/post/export.dart' as post_api;
import 'package:mtbbs/api/forum/post/http.dart' as post_http;
import 'package:mtbbs/api/forum/seccode/export.dart' as seccode_api;
import 'package:mtbbs/api/forum/secqaa/export.dart' as secqaa_api;
import 'package:mtbbs/api/forum/viewthread/action/export.dart' as rate_api;
import 'package:mtbbs/core/parser/page_fetcher.dart';
import 'package:mtbbs/api/home/favorite/export.dart' as favorite_api;
import 'package:mtbbs/api/home/follow/export.dart' as follow_api;
import 'package:mtbbs/api/home/pm/export.dart' as pm_api;
import 'package:mtbbs/api/home/wall/export.dart' as wall_api;
import 'package:mtbbs/core/app/site/site_store.dart';
import 'package:mtbbs/services/api_service.dart';
import 'scenario_types.dart';

/// 写操作场景注册表（命令名 → 场景）
///
/// 通用流程：GET 页面提取 formhash（CSRF）/posttime → POST + form-urlencoded。
/// 详见 docs/12-写操作API文档.md。
final Map<String, ApiScenario> writeScenarios = {
  'post.reply': ApiScenario(
    desc: '评论/回复帖子（写操作！需登录；自动拉取回复页提取 formhash/posttime 后提交）',
    params: {
      'tid': '*主题 ID',
      'message': '*内容',
      'reppid': '回复的评论 ID（可空；评论帖子=空，回复某条评论=其 pid）',
      'fid': '版块 ID（可空；Discuz 由 tid 推导，一般无需传入）',
    },
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final tid = a['tid'] ?? '';
      final message = a['message'] ?? '';
      final reppid = a['reppid'] ?? '';
      if (tid.isEmpty) throw Exception('缺少必填参数 tid');
      if (message.isEmpty) throw Exception('缺少必填参数 message');

      // 1. 拉取回复页（回复某评论时带 repquote），提取 formhash/posttime
      final resp = await post_http.getReplyPage(
        dio,
        tid: tid,
        repquote: reppid.isEmpty ? null : reppid,
      );
      final doc = html_parser.parse(resp.data ?? '');
      String val(String name) =>
          doc.querySelector('input[name="$name"]')?.attributes['value'] ?? '';
      final formhash = val('formhash');
      final posttime = val('posttime');
      // fid 可选：Discuz 回复由 tid 推导 fid，空 fid（fid=）与无 fid 效果相同
      final fid = a['fid'] ?? '';
      if (formhash.isEmpty) {
        return {'success': false, 'message': '回复页未提取到 formhash（可能未登录或该版块禁止回复）'};
      }

      // 2. 提交（reppid 非空 = 回复该条评论）
      final r = await post_api.submitReply(
        dio,
        fid: fid,
        tid: tid,
        formhash: formhash,
        posttime: posttime,
        message: message,
        reppid: reppid.isEmpty ? null : reppid,
      );
      return {
        'success': r.success,
        'message': r.message,
        'tid': r.tid,
        'pid': r.pid,
        'needsApproval': r.needsApproval,
      };
    },
  ),
  'post.new': ApiScenario(
    desc: '发布新帖（写操作！需登录；自动拉取发帖页提取 formhash/posttime 后提交）',
    params: {'fid': '*版块 ID', 'subject': '*标题', 'message': '*内容'},
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final fid = a['fid'] ?? '';
      final subject = a['subject'] ?? '';
      final message = a['message'] ?? '';
      if (fid.isEmpty) throw Exception('缺少必填参数 fid');
      if (subject.isEmpty) throw Exception('缺少必填参数 subject');
      if (message.isEmpty) throw Exception('缺少必填参数 message');

      // 1. 拉取发帖页，提取 formhash/posttime
      final resp = await post_http.getNewThreadPage(dio, fid: fid);
      final doc = html_parser.parse(resp.data ?? '');
      String val(String name) =>
          doc.querySelector('input[name="$name"]')?.attributes['value'] ?? '';
      final formhash = val('formhash');
      final posttime = val('posttime');
      if (formhash.isEmpty) {
        return {'success': false, 'message': '发帖页未提取到 formhash（可能未登录或该版块禁止发帖）'};
      }

      // 2. 提交
      final r = await post_api.submitNewPost(
        dio,
        fid: fid,
        formhash: formhash,
        posttime: posttime,
        subject: subject,
        message: message,
      );
      return {
        'success': r.success,
        'message': r.message,
        'tid': r.tid,
        'pid': r.pid,
        'needsApproval': r.needsApproval,
      };
    },
  ),
  'post.captcha': ApiScenario(
    desc:
        '发帖页人机验证探针（只读，不提交）：拉取发帖页 → 解析 seccode / secqaa → '
        '拉图或拉题面（refresh=1 时先走「换一个」）',
    params: {'fid': '*版块 ID', 'refresh': '1=调用「换一个」后再拉图'},
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final fid = a['fid'] ?? '';
      if (fid.isEmpty) throw Exception('缺少必填参数 fid');

      final url = '/forum.php?mod=post&action=newthread&fid=$fid';
      final resp = await post_http.getNewThreadPage(dio, fid: fid);
      final page = PageFetcher.parsePage(resp.data ?? '', url: url);
      if (page.secqaaRequired) {
        final question = await secqaa_api.fetchSecqaaQuestion(
          dio,
          idhash: page.secqaaHash,
          modId: page.secqaaModId,
        );
        return {
          'success': question.isNotEmpty,
          'seccodeRequired': false,
          'secqaaRequired': true,
          'hash': page.secqaaHash,
          'question': question,
        };
      }
      if (!page.seccodeRequired) {
        return {
          'success': true,
          'seccodeRequired': false,
          'secqaaRequired': false,
        };
      }

      final useRefresh = a['refresh'] == '1' || page.seccodeImageUrl.isEmpty;
      final bytes = useRefresh
          ? await seccode_api.refreshSeccodeImage(
              dio,
              idhash: page.seccodeHash,
              modId: page.seccodeModId,
              fallbackImageUrl: page.seccodeImageUrl,
            )
          : await seccode_api.fetchSeccodeImage(
              dio,
              imageUrl: page.seccodeImageUrl,
            );
      return {
        'success': bytes != null,
        'seccodeRequired': true,
        'hash': page.seccodeHash,
        'hashField': page.seccodeHashField,
        'modId': page.seccodeModId,
        'imageUrl': page.seccodeImageUrl,
        'imageBytes': bytes?.length ?? 0,
      };
    },
  ),
  'post.edit': ApiScenario(
    desc:
        '修改帖子/评论（写操作！需登录；tid+pid 定位，pid=楼主的 pid 即改帖子；'
        '自动拉取编辑页提取 formhash/posttime 后提交）',
    params: {
      'tid': '*主题 ID',
      'pid': '*帖子/评论 ID（楼主的 pid 即改帖子本体）',
      'message': '*新内容',
      'subject': '标题（改楼主帖时生效，评论可空）',
      'fid': '版块 ID（可空；Discuz 由 tid 推导）',
    },
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final tid = a['tid'] ?? '';
      final pid = a['pid'] ?? '';
      final message = a['message'] ?? '';
      final subject = a['subject'] ?? '';
      final fid = a['fid'] ?? '';
      if (tid.isEmpty) throw Exception('缺少必填参数 tid');
      if (pid.isEmpty) throw Exception('缺少必填参数 pid');
      if (message.isEmpty) throw Exception('缺少必填参数 message');

      // 1. 拉取编辑页，提取 formhash/posttime/fid
      final pageUri = Uri.parse(
        SiteStore.instance.baseUrl,
      ).resolve('/forum.php?mod=post&action=edit&fid=$fid&tid=$tid&pid=$pid');
      final resp = await dio.get<String>(pageUri.toString());
      final doc = html_parser.parse(resp.data ?? '');
      String val(String name) =>
          doc.querySelector('input[name="$name"]')?.attributes['value'] ?? '';
      final formhash = val('formhash');
      final posttime = val('posttime');
      final realFid = fid.isNotEmpty ? fid : val('fid');
      if (formhash.isEmpty) {
        return {'success': false, 'message': '编辑页未提取到 formhash（可能未登录或无权限编辑）'};
      }

      // 2. 提交编辑（Discuz 编辑返回 301/302 跳转 viewthread 表示成功）
      final editResp = await dio.post<String>(
        '/forum.php?mod=post&action=edit&fid=$realFid&tid=$tid&pid=$pid'
        '&editsubmit=yes&inajax=1&formhash=$formhash',
        options: Options(
          headers: {'Content-Type': Headers.formUrlEncodedContentType},
          followRedirects: false,
        ),
        data: {
          'formhash': formhash,
          'posttime': posttime,
          'subject': subject,
          'message': message,
          'fid': realFid,
          'tid': tid,
          'pid': pid,
          'page': '1',
          'editsubmit': 'yes',
        },
      );
      final code = editResp.statusCode;
      final location = (editResp.headers.value('location') ?? '').trim();
      final body = editResp.data is String ? (editResp.data as String) : '';
      if (code == 301 || code == 302) {
        final ok = location.contains('viewthread');
        return {
          'success': ok,
          'message': ok ? '编辑成功' : '编辑后重定向异常: $location',
          'redirect': location,
        };
      }
      final errorMatch = RegExp(
        r'(抱歉|错误|失败|小于|限制|禁止|不能|非法|无权|权限)',
      ).firstMatch(body);
      if (errorMatch != null) {
        final start = body.indexOf(errorMatch.group(0)!);
        final snippet = body.substring(start, start + 60);
        final cleanMsg = snippet.replaceAll(RegExp(r'<[^>]+>'), '').trim();
        return {'success': false, 'message': cleanMsg};
      }
      final needsApproval = body.contains('审核') || body.contains('审核中');
      return {
        'success': !needsApproval,
        'message': needsApproval ? '编辑成功，等待审核' : '编辑成功',
        'needsApproval': needsApproval,
      };
    },
  ),
  'favorite.add': ApiScenario(
    desc: '收藏帖子（写操作！需登录；支持备注；自动从帖子页联动提取 formhash 后提交）',
    params: {'tid': '*主题 ID', 'note': '备注（可空；来自手机端收藏表单的 description 字段）'},
    needsLogin: true,
    run: (a) {
      final tid = a['tid'] ?? '';
      if (tid.isEmpty) throw Exception('缺少必填参数 tid');
      final note = a['note'] ?? '';
      return favorite_api.addFavorite(ApiService().dio, tid: tid, note: note);
    },
  ),
  'score.form': ApiScenario(
    desc: '解析评分弹窗（写操作前奏！需登录；GET 评分表单并解析字段/区间/剩余/理由/通知）',
    params: {'tid': '*主题 ID', 'pid': '*帖子/评论 ID（楼主 pid 即评帖子，评论 pid 评评论）'},
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final tid = a['tid'] ?? '';
      final pid = a['pid'] ?? '';
      if (tid.isEmpty) throw Exception('缺少必填参数 tid');
      if (pid.isEmpty) throw Exception('缺少必填参数 pid');

      final rateUrl = '/forum.php?mod=misc&action=rate&tid=$tid&pid=$pid';
      final form = await rate_api.fetchRateDialog(dio, rateUrl);
      return {
        'tid': form.tid,
        'pid': form.pid,
        'action': form.action,
        'items': form.items
            .map(
              (i) => {
                'name': i.name,
                'inputName': i.inputName,
                'min': i.min,
                'max': i.max,
                'todayRemaining': i.todayRemaining,
                'options': i.options,
              },
            )
            .toList(),
        'reasonOptions': form.reasonOptions,
        'hasNotifyAuthor': form.hasNotifyAuthor,
        // 极端情况：所有字段无可评正值（区间 max<=0 且可选值无正数）→ 今日评分额度用完
        'exhausted':
            form.items.isNotEmpty &&
            form.items.every(
              (i) =>
                  i.max <= 0 &&
                  !i.options.any(
                    (o) => (int.tryParse(o.replaceAll('+', '')) ?? 0) > 0,
                  ),
            ),
      };
    },
  ),
  'score.submit': ApiScenario(
    desc: '提交评分（写操作！需登录；自动从评分弹窗联动提取 formhash 后提交）',
    params: {
      'tid': '*主题 ID',
      'pid': '*帖子/评论 ID（楼主 pid 即评帖子，评论 pid 评评论）',
      'scores': '评分值，k=v 逗号分隔，如 score2=5,score1=1',
      'reason': '评分理由（可空；不传则用弹窗第一个可选理由）',
      'notify': '通知作者，1 或 0（默认 1）',
    },
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final tid = a['tid'] ?? '';
      final pid = a['pid'] ?? '';
      if (tid.isEmpty) throw Exception('缺少必填参数 tid');
      if (pid.isEmpty) throw Exception('缺少必填参数 pid');

      // 1. GET 评分弹窗，联动提取 formhash/tid/pid/action
      final rateUrl = '/forum.php?mod=misc&action=rate&tid=$tid&pid=$pid';
      final form = await rate_api.fetchRateDialog(dio, rateUrl);
      if (form.items.isNotEmpty &&
          form.items.every(
            (i) =>
                i.max <= 0 &&
                !i.options.any(
                  (o) => (int.tryParse(o.replaceAll('+', '')) ?? 0) > 0,
                ),
          )) {
        return {'success': false, 'message': '今日评分额度已用完'};
      }

      // 2. 构造提交数据
      final data = <String, dynamic>{
        'formhash': form.formhash,
        'tid': form.tid,
        'pid': form.pid,
        'handlekey': 'rate',
      };
      final scores = <String, String>{};
      for (final pair in (a['scores'] ?? '').split(',')) {
        final idx = pair.indexOf('=');
        if (idx > 0) {
          scores[pair.substring(0, idx).trim()] = pair
              .substring(idx + 1)
              .trim();
        }
      }
      for (final item in form.items) {
        data[item.inputName] = scores[item.inputName] ?? '0';
      }
      final reason = a['reason'] ?? '';
      if (reason.isNotEmpty) {
        data['reason'] = reason;
      } else if (form.reasonOptions.isNotEmpty) {
        data['reason'] = form.reasonOptions.first;
      }
      if (form.hasNotifyAuthor) {
        data['sendreasonpm'] = a['notify'] == '0' ? '0' : 'on';
      }

      // 3. 提交
      final result = await rate_api.doRate(dio, form.action, data);
      return {'success': result.success, 'message': result.message};
    },
  ),
  'favorite.delete': ApiScenario(
    desc: '删除收藏（写操作！需登录；自动从收藏列表页联动提取 formhash 后提交）',
    params: {'favid': '*收藏 ID（favorite.list 返回的 favid）'},
    needsLogin: true,
    run: (a) {
      final favid = a['favid'] ?? '';
      if (favid.isEmpty) throw Exception('缺少必填参数 favid');
      return favorite_api.deleteFavorite(ApiService().dio, favid: favid);
    },
  ),
  'follow.add': ApiScenario(
    desc: '关注用户（写操作！需登录；uid=目标用户；自动拉取资料页取 formhash）',
    params: {'uid': '*目标用户 uid', 'formhash': 'formhash（可空；空则自动拉取资料页）'},
    needsLogin: true,
    run: (a) {
      final uid = a['uid'] ?? '';
      if (uid.isEmpty) throw Exception('缺少必填参数 uid');
      return follow_api.followUser(
        ApiService().dio,
        uid: uid,
        formhash: a['formhash'] ?? '',
      );
    },
  ),
  'follow.del': ApiScenario(
    desc: '取消关注用户（写操作！需登录；uid=目标用户）',
    params: {'uid': '*目标用户 uid'},
    needsLogin: true,
    run: (a) {
      final uid = a['uid'] ?? '';
      if (uid.isEmpty) throw Exception('缺少必填参数 uid');
      return follow_api.unfollowUser(ApiService().dio, uid: uid);
    },
  ),
  'message.pm.send': ApiScenario(
    desc: '发送私信（写操作！需登录；自动拉取发消息页取 formhash 后提交，touid=收件人 uid）',
    params: {'touid': '*收件人 uid', 'message': '*内容（BBCode）'},
    needsLogin: true,
    run: (a) async {
      final touid = a['touid'] ?? '';
      final message = a['message'] ?? '';
      if (touid.isEmpty) throw Exception('缺少必填参数 touid');
      if (message.isEmpty) throw Exception('缺少必填参数 message');
      final r = await pm_api.sendPm(
        ApiService().dio,
        touid: touid,
        message: message,
      );
      return {'success': r.success, 'message': r.message};
    },
  ),
  'wall.post': ApiScenario(
    desc: '发布/回复留言板（写操作！需登录；uid=留言板主人；cid 空=发布，非空=回复该条）',
    params: {
      'uid': '*留言板主人 uid',
      'message': '*内容',
      'cid': '回复的留言 ID（可空=发布新留言）',
    },
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final uid = a['uid'] ?? '';
      final message = a['message'] ?? '';
      final cid = a['cid'] ?? '';
      if (uid.isEmpty) throw Exception('缺少必填参数 uid');
      if (message.isEmpty) throw Exception('缺少必填参数 message');

      final page = await wall_api.getWall(dio, uid: uid);
      final formhash = (page['formhash'] ?? '') as String;
      if (formhash.isEmpty) {
        return {'success': false, 'message': '留言板页未提取到 formhash（可能未登录）'};
      }
      final r = cid.isEmpty
          ? await wall_api.postWallComment(
              dio,
              uid: uid,
              formhash: formhash,
              message: message,
            )
          : await wall_api.replyWallComment(
              dio,
              uid: uid,
              cid: cid,
              formhash: formhash,
              message: message,
            );
      return {'success': r.success, 'message': r.message};
    },
  ),
  'wall.edit': ApiScenario(
    desc: '编辑自己的留言（写操作！需登录；自动拉取留言板页取 formhash 后提交）',
    params: {'uid': '*留言板主人 uid', 'cid': '*留言 ID', 'message': '*新内容'},
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final uid = a['uid'] ?? '';
      final cid = a['cid'] ?? '';
      final message = a['message'] ?? '';
      if (uid.isEmpty) throw Exception('缺少必填参数 uid');
      if (cid.isEmpty) throw Exception('缺少必填参数 cid');
      if (message.isEmpty) throw Exception('缺少必填参数 message');

      final page = await wall_api.getWall(dio, uid: uid);
      final formhash = (page['formhash'] ?? '') as String;
      if (formhash.isEmpty) {
        return {'success': false, 'message': '留言板页未提取到 formhash（可能未登录）'};
      }
      final r = await wall_api.editWallComment(
        dio,
        uid: uid,
        cid: cid,
        formhash: formhash,
        message: message,
      );
      return {'success': r.success, 'message': r.message};
    },
  ),
  'wall.delete': ApiScenario(
    desc: '删除留言（写操作！破坏性；需登录；uid=留言板主人，仅自己的留言或墙主可删）',
    params: {'uid': '*留言板主人 uid', 'cid': '*留言 ID'},
    needsLogin: true,
    run: (a) async {
      final dio = ApiService().dio;
      final uid = a['uid'] ?? '';
      final cid = a['cid'] ?? '';
      if (uid.isEmpty) throw Exception('缺少必填参数 uid');
      if (cid.isEmpty) throw Exception('缺少必填参数 cid');

      final page = await wall_api.getWall(dio, uid: uid);
      final formhash = (page['formhash'] ?? '') as String;
      if (formhash.isEmpty) {
        return {'success': false, 'message': '留言板页未提取到 formhash（可能未登录）'};
      }
      final r = await wall_api.deleteWallComment(
        dio,
        cid: cid,
        formhash: formhash,
      );
      return {'success': r.success, 'message': r.message};
    },
  ),
};
