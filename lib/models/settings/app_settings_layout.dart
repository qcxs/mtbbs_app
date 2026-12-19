part of 'app_settings.dart';

/// 外观、启动、阅读三组设置。
///
/// 从 `app_settings.dart` 拆出（docs/02「大文件拆分」，纯数据模型按域用 part），
/// 对外仍只有 `models/settings/app_settings.dart` 一个 import 路径。

class AppearanceSettings {
  final String themeMode;
  final int seedColor;
  final bool pureBlackTheme;
  final bool showAvatars;
  final String avatarSizeMode;
  final int maxImageWidth;

  const AppearanceSettings({
    required this.themeMode,
    required this.seedColor,
    required this.pureBlackTheme,
    required this.showAvatars,
    required this.avatarSizeMode,
    required this.maxImageWidth,
  });

  factory AppearanceSettings.defaults() => const AppearanceSettings(
    themeMode: 'system',
    seedColor: 0xFF9E9E9E,
    pureBlackTheme: false,
    showAvatars: true,
    avatarSizeMode: 'middle',
    maxImageWidth: 600,
  );

  ThemeMode get themeModeValue => ThemeMode.values.firstWhere(
    (m) => m.name == themeMode,
    orElse: () => ThemeMode.system,
  );

  Color get seedColorValue => Color(seedColor);

  AvatarSizeMode get avatarSizeModeValue =>
      AvatarSizeMode.fromValue(avatarSizeMode);

  Map<String, dynamic> toMap() => {
    'themeMode': themeMode,
    'seedColor': seedColor,
    'pureBlackTheme': pureBlackTheme,
    'showAvatars': showAvatars,
    'avatarSizeMode': avatarSizeMode,
    'maxImageWidth': maxImageWidth,
  };

  factory AppearanceSettings.fromMap(Map<String, dynamic> map) {
    final d = AppearanceSettings.defaults();
    return AppearanceSettings(
      themeMode: map['themeMode']?.toString() ?? d.themeMode,
      seedColor: (map['seedColor'] as num?)?.toInt() ?? d.seedColor,
      pureBlackTheme: map['pureBlackTheme'] as bool? ?? d.pureBlackTheme,
      showAvatars: map['showAvatars'] as bool? ?? d.showAvatars,
      avatarSizeMode: map['avatarSizeMode']?.toString() ?? d.avatarSizeMode,
      maxImageWidth: (map['maxImageWidth'] as num?)?.toInt() ?? d.maxImageWidth,
    );
  }
}

class StartupSettings {
  final int defaultTabIndex;
  final bool doubleBackExit;
  final List<ManagedItem> guideTabs;
  final List<ManagedItem> homeSections;
  final List<ManagedItem> noticeTabs;
  final bool autoFrequentTabs;
  final Map<String, Map<String, int>> tabUsage;

  const StartupSettings({
    required this.defaultTabIndex,
    required this.doubleBackExit,
    required this.guideTabs,
    required this.homeSections,
    required this.noticeTabs,
    required this.autoFrequentTabs,
    required this.tabUsage,
  });

  factory StartupSettings.defaults() => StartupSettings(
    defaultTabIndex: 0,
    doubleBackExit: true,
    guideTabs: defaultGuideTabs(),
    homeSections: defaultHomeSections(),
    noticeTabs: defaultNoticeTabs(),
    autoFrequentTabs: true,
    tabUsage: const {},
  );

  Map<String, dynamic> toMap() => {
    'defaultTabIndex': defaultTabIndex,
    'doubleBackExit': doubleBackExit,
    'guideTabs': guideTabs.map((e) => e.toJson()).toList(),
    'homeSections': homeSections.map((e) => e.toJson()).toList(),
    'noticeTabs': noticeTabs.map((e) => e.toJson()).toList(),
    'autoFrequentTabs': autoFrequentTabs,
    'tabUsage': tabUsage,
  };

  factory StartupSettings.fromMap(Map<String, dynamic> map) {
    final d = StartupSettings.defaults();
    List<ManagedItem> items(String key, List<ManagedItem> fallback) {
      final raw = map[key];
      if (raw is! List) return fallback;
      return raw
          .whereType<Map>()
          .map((e) => ManagedItem.fromJson(e.cast<String, dynamic>()))
          .where((e) => e.id.isNotEmpty)
          .toList();
    }

    final usage = <String, Map<String, int>>{};
    final rawUsage = map['tabUsage'];
    if (rawUsage is Map) {
      for (final e in rawUsage.entries) {
        final inner = e.value;
        if (inner is! Map) continue;
        usage[e.key.toString()] = {
          for (final kv in inner.entries)
            kv.key.toString(): (kv.value as num).toInt(),
        };
      }
    }
    return StartupSettings(
      defaultTabIndex:
          (map['defaultTabIndex'] as num?)?.toInt() ?? d.defaultTabIndex,
      doubleBackExit: map['doubleBackExit'] as bool? ?? d.doubleBackExit,
      guideTabs: items(
        'guideTabs',
        d.guideTabs,
      ).where((e) => kSettingsTabLabels.containsKey(e.id)).toList(),
      homeSections: items(
        'homeSections',
        d.homeSections,
      ).where((e) => homeSectionIds.contains(e.id)).toList(),
      noticeTabs: items(
        'noticeTabs',
        d.noticeTabs,
      ).where((e) => noticeTabIds.contains(e.id)).toList(),
      autoFrequentTabs: map['autoFrequentTabs'] as bool? ?? d.autoFrequentTabs,
      tabUsage: usage,
    );
  }
}

class ReadingSettings {
  final double fontSize;
  final int codeBlockMaxLines;
  final int ratingMaxRows;
  final bool autoDetectUrls;
  final Set<String> disabledBbcodeTags;

  /// 宽屏帖子页默认上下布局（false = 左右：主帖在左、评论在右）
  final bool threadWideVertical;

  const ReadingSettings({
    required this.fontSize,
    required this.codeBlockMaxLines,
    required this.ratingMaxRows,
    required this.autoDetectUrls,
    required this.disabledBbcodeTags,
    required this.threadWideVertical,
  });

  factory ReadingSettings.defaults() => const ReadingSettings(
    fontSize: 16,
    codeBlockMaxLines: 18,
    ratingMaxRows: 10,
    autoDetectUrls: true,
    disabledBbcodeTags: {},
    threadWideVertical: false,
  );

  Map<String, dynamic> toMap() => {
    'fontSize': fontSize,
    'codeBlockMaxLines': codeBlockMaxLines,
    'ratingMaxRows': ratingMaxRows,
    'autoDetectUrls': autoDetectUrls,
    'disabledBbcodeTags': disabledBbcodeTags.toList(),
    'threadWideVertical': threadWideVertical,
  };

  factory ReadingSettings.fromMap(Map<String, dynamic> map) {
    final d = ReadingSettings.defaults();
    final tags = map['disabledBbcodeTags'];
    return ReadingSettings(
      fontSize: (map['fontSize'] as num?)?.toDouble() ?? d.fontSize,
      codeBlockMaxLines:
          (map['codeBlockMaxLines'] as num?)?.toInt() ?? d.codeBlockMaxLines,
      ratingMaxRows: (map['ratingMaxRows'] as num?)?.toInt() ?? d.ratingMaxRows,
      autoDetectUrls: map['autoDetectUrls'] as bool? ?? d.autoDetectUrls,
      disabledBbcodeTags: tags is List
          ? tags.map((e) => e.toString()).toSet()
          : d.disabledBbcodeTags,
      threadWideVertical:
          map['threadWideVertical'] as bool? ?? d.threadWideVertical,
    );
  }
}
