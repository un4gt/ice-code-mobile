import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../connection/io_support_io.dart'
    if (dart.library.js_interop) '../connection/io_support_web.dart';

enum HomeLayoutMode { inbox, projectTree }

/// Local device preferences. Never overwritten by remote server theme settings.
class AppPreferences extends ChangeNotifier {
  AppPreferences({this.enableDiskPersistence});

  /// Defaults to true on Android/iOS mobile targets and false on desktop host
  /// VM test runners / Web preview so FakeAsync never blocks on host file I/O.
  final bool? enableDiskPersistence;

  bool get _shouldPersist => enableDiskPersistence ?? isNativeMobileRuntime;

  static const _kTheme = 'ice.pref.theme';
  static const _kTextScale = 'ice.pref.textScale';
  static const _kChatTextScale = 'ice.pref.chatTextScale';
  static const _kChatBgTint = 'ice.pref.chatBgTint';
  static const _kLanguage = 'ice.pref.language';
  static const _kCheckUpdates = 'ice.pref.checkUpdatesOnLaunch';
  static const _kHomeLayout = 'ice.pref.homeLayout';
  static const _kSplitListWidth = 'ice.pref.splitListWidth';

  static const _kNotifyThreads = 'ice.pref.notifyThreads';
  static const _kNotifyApprovals = 'ice.pref.notifyApprovals';
  static const _kInAppBanners = 'ice.pref.inAppBanners';

  static const _kShowWorkingSection = 'ice.pref.showWorkingSection';
  static const _kUse24HourTime = 'ice.pref.use24HourTime';
  static const _kConfirmUnpin = 'ice.pref.confirmUnpin';
  static const _kConfirmArchive = 'ice.pref.confirmArchive';
  static const _kConfirmDelete = 'ice.pref.confirmDelete';

  static const _kProjectSortByName = 'ice.pref.projectSortByName';
  static const _kShowRowMonogram = 'ice.pref.showRowMonogram';
  static const _kShowRowProviderIcon = 'ice.pref.showRowProviderIcon';

  static const _kDefaultFollowUpSteer = 'ice.pref.defaultFollowUpSteer';
  static const _kShowSlashSkills = 'ice.pref.showSlashSkills';
  static const _kShowMessageTimestamps = 'ice.pref.showMessageTimestamps';

  static const _kVoiceInputEnabled = 'ice.pref.voiceInputEnabled';
  static const _kVoiceLocaleMode = 'ice.pref.voiceLocaleMode';

  static const _kAutoSettleThreads = 'ice.pref.autoSettleThreads';
  static const _kAutoSettleDays = 'ice.pref.autoSettleDays';
  static const _kDefaultModelSlug = 'ice.pref.defaultModelSlug';
  static const _kFallbackModelSlug = 'ice.pref.fallbackModelSlug';
  static const _kModelOverrides = 'ice.pref.modelOverrides';
  static const _kDefaultRuntimeMode = 'ice.pref.defaultRuntimeMode';
  static const _kDefaultReasoningEffort = 'ice.pref.defaultReasoningEffort';

  static const _kDiffIgnoreWhitespace = 'ice.pref.diffIgnoreWhitespace';
  static const _kWorktreeStartFromRemote = 'ice.pref.worktreeStartFromRemote';

  static const _kLabCompactWorkingPill = 'ice.pref.labCompactWorkingPill';
  static const _kLabResizableSplitPane = 'ice.pref.labResizableSplitPane';

  ThemeMode _themeMode = ThemeMode.system;
  double _textScale = 1.0;
  double _chatTextScale = 1.0;
  String _chatBackgroundTint = 'none'; // 'none' | 'warm' | 'slate' | 'mint'
  String _languageCode = 'zh';
  bool _checkUpdatesOnLaunch = true;
  HomeLayoutMode _homeLayout = HomeLayoutMode.inbox;
  double? _splitListPaneWidth;

  bool _notifyThreadEvents = true;
  bool _notifyApprovalAlerts = true;
  bool _inAppCompletionBanners = true;

  bool _showWorkingSection = true;
  bool _use24HourTime = true;
  bool _confirmUnpin = false;
  bool _confirmArchive = true;
  bool _confirmDelete = true;

  bool _projectSortByName = false;
  bool _showRowMonogram = true;
  bool _showRowProviderIcon = true;

  bool _defaultFollowUpSteer = false;
  bool _showSlashSkills = true;
  bool _showMessageTimestamps = true;

  bool _voiceInputEnabled = true;
  String _voiceLocaleMode = 'auto'; // 'auto' | 'zh-CN' | 'en-US'

  bool _autoSettleThreads = true;
  int _autoSettleDays = 7;
  String _defaultModelSlug = '';
  String _fallbackModelSlug = '';
  final _modelOverrides = <String, bool>{};
  String _defaultRuntimeMode = 'approval-required';
  String _defaultReasoningEffort = 'high';

  bool _diffIgnoreWhitespace = false;
  bool _worktreeStartFromRemote = true;

  bool _labCompactWorkingPill = true;
  bool _labResizableSplitPane = true;

  ThemeMode get themeMode => _themeMode;
  double get textScale => _textScale;
  double get chatTextScale => _chatTextScale;
  String get chatBackgroundTint => _chatBackgroundTint;
  String get languageCode => _languageCode;
  bool get checkUpdatesOnLaunch => _checkUpdatesOnLaunch;
  HomeLayoutMode get homeLayout => _homeLayout;
  double? get splitListPaneWidth => _splitListPaneWidth;
  bool get isEnglish => _languageCode == 'en';

  bool get notifyThreadEvents => _notifyThreadEvents;
  bool get notifyApprovalAlerts => _notifyApprovalAlerts;
  bool get inAppCompletionBanners => _inAppCompletionBanners;

  bool get showWorkingSection => _showWorkingSection;
  bool get use24HourTime => _use24HourTime;
  bool get confirmUnpin => _confirmUnpin;
  bool get confirmArchive => _confirmArchive;
  bool get confirmDelete => _confirmDelete;

  bool get projectSortByName => _projectSortByName;
  bool get showRowMonogram => _showRowMonogram;
  bool get showRowProviderIcon => _showRowProviderIcon;

  bool get defaultFollowUpSteer => _defaultFollowUpSteer;
  bool get showSlashSkills => _showSlashSkills;
  bool get showMessageTimestamps => _showMessageTimestamps;

  bool get voiceInputEnabled => _voiceInputEnabled;
  String get voiceLocaleMode => _voiceLocaleMode;

  bool get autoSettleThreads => _autoSettleThreads;
  int get autoSettleDays => _autoSettleDays;
  String get defaultModelSlug => _defaultModelSlug;
  String get fallbackModelSlug => _fallbackModelSlug;
  bool? modelOverride(String key) => _modelOverrides[key];

  Future<void> setModelOverride(String key, bool? value) async {
    if (_modelOverrides[key] == value) return;
    if (value == null) {
      _modelOverrides.remove(key);
    } else {
      _modelOverrides[key] = value;
    }
    notifyListeners();
    await _saveString(_kModelOverrides, jsonEncode(_modelOverrides));
  }

  String get defaultRuntimeMode => _defaultRuntimeMode;
  String get defaultReasoningEffort => _defaultReasoningEffort;

  bool get diffIgnoreWhitespace => _diffIgnoreWhitespace;
  bool get worktreeStartFromRemote => _worktreeStartFromRemote;

  bool get labCompactWorkingPill => _labCompactWorkingPill;
  bool get labResizableSplitPane => _labResizableSplitPane;

  Locale get locale => _languageCode == 'en'
      ? const Locale('en', 'US')
      : const Locale('zh', 'CN');

  Future<void> load() async {
    if (!_shouldPersist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawTheme = prefs.getString(_kTheme);
      _themeMode = switch (rawTheme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      _textScale = (prefs.getDouble(_kTextScale) ?? 1.0).clamp(0.85, 1.4);
      _chatTextScale = (prefs.getDouble(_kChatTextScale) ?? 1.0).clamp(
        0.85,
        1.4,
      );
      _chatBackgroundTint = prefs.getString(_kChatBgTint) ?? 'none';
      final lang = prefs.getString(_kLanguage);
      _checkUpdatesOnLaunch = prefs.getBool(_kCheckUpdates) ?? true;
      if (lang == 'en' || lang == 'zh') _languageCode = lang!;
      final layout = prefs.getString(_kHomeLayout);
      _homeLayout = layout == 'projectTree'
          ? HomeLayoutMode.projectTree
          : HomeLayoutMode.inbox;
      final splitW = prefs.getDouble(_kSplitListWidth);
      if (splitW != null && splitW >= 220 && splitW <= 640) {
        _splitListPaneWidth = splitW;
      }

      _notifyThreadEvents = prefs.getBool(_kNotifyThreads) ?? true;
      _notifyApprovalAlerts = prefs.getBool(_kNotifyApprovals) ?? true;
      _inAppCompletionBanners = prefs.getBool(_kInAppBanners) ?? true;

      _showWorkingSection = prefs.getBool(_kShowWorkingSection) ?? true;
      _use24HourTime = prefs.getBool(_kUse24HourTime) ?? true;
      _confirmUnpin = prefs.getBool(_kConfirmUnpin) ?? false;
      _confirmArchive = prefs.getBool(_kConfirmArchive) ?? true;
      _confirmDelete = prefs.getBool(_kConfirmDelete) ?? true;

      _projectSortByName = prefs.getBool(_kProjectSortByName) ?? false;
      _showRowMonogram = prefs.getBool(_kShowRowMonogram) ?? true;
      _showRowProviderIcon = prefs.getBool(_kShowRowProviderIcon) ?? true;

      _defaultFollowUpSteer = prefs.getBool(_kDefaultFollowUpSteer) ?? false;
      _showSlashSkills = prefs.getBool(_kShowSlashSkills) ?? true;
      _showMessageTimestamps = prefs.getBool(_kShowMessageTimestamps) ?? true;

      _voiceInputEnabled = prefs.getBool(_kVoiceInputEnabled) ?? true;
      _voiceLocaleMode = prefs.getString(_kVoiceLocaleMode) ?? 'auto';

      _autoSettleThreads = prefs.getBool(_kAutoSettleThreads) ?? true;
      _autoSettleDays = (prefs.getInt(_kAutoSettleDays) ?? 7).clamp(1, 90);
      _defaultModelSlug = prefs.getString(_kDefaultModelSlug) ?? '';
      _fallbackModelSlug = prefs.getString(_kFallbackModelSlug) ?? '';
      try {
        final overrides = jsonDecode(prefs.getString(_kModelOverrides) ?? '{}');
        if (overrides is Map<String, dynamic>) {
          _modelOverrides
            ..clear()
            ..addAll({
              for (final entry in overrides.entries)
                if (entry.value is bool) entry.key: entry.value as bool,
            });
        }
      } on FormatException {
        _modelOverrides.clear();
      }
      _defaultRuntimeMode =
          prefs.getString(_kDefaultRuntimeMode) ?? 'approval-required';
      _defaultReasoningEffort =
          prefs.getString(_kDefaultReasoningEffort) ?? 'high';

      _diffIgnoreWhitespace = prefs.getBool(_kDiffIgnoreWhitespace) ?? false;
      _worktreeStartFromRemote =
          prefs.getBool(_kWorktreeStartFromRemote) ?? true;

      _labCompactWorkingPill = prefs.getBool(_kLabCompactWorkingPill) ?? true;
      _labResizableSplitPane = prefs.getBool(_kLabResizableSplitPane) ?? true;

      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveBool(String key, bool value) async {
    if (!_shouldPersist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  Future<void> _saveString(String key, String value) async {
    if (!_shouldPersist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, value);
    } catch (_) {}
  }

  Future<void> _saveDouble(String key, double value) async {
    if (!_shouldPersist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(key, value);
    } catch (_) {}
  }

  Future<void> _saveInt(String key, int value) async {
    if (!_shouldPersist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(key, value);
    } catch (_) {}
  }

  Future<void> setCheckUpdatesOnLaunch(bool value) async {
    if (_checkUpdatesOnLaunch == value) return;
    _checkUpdatesOnLaunch = value;
    notifyListeners();
    await _saveBool(_kCheckUpdates, value);
  }

  Future<void> setThemeMode(ThemeMode next) async {
    if (_themeMode == next) return;
    _themeMode = next;
    notifyListeners();
    await _saveString(_kTheme, switch (next) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
  }

  Future<void> setTextScale(double next) async {
    final clamped = next.clamp(0.85, 1.4);
    if ((_textScale - clamped).abs() < 0.01) return;
    _textScale = clamped;
    notifyListeners();
    await _saveDouble(_kTextScale, clamped);
  }

  Future<void> setChatTextScale(double next) async {
    final clamped = next.clamp(0.85, 1.4);
    if ((_chatTextScale - clamped).abs() < 0.01) return;
    _chatTextScale = clamped;
    notifyListeners();
    await _saveDouble(_kChatTextScale, clamped);
  }

  Future<void> setChatBackgroundTint(String tint) async {
    if (_chatBackgroundTint == tint) return;
    _chatBackgroundTint = tint;
    notifyListeners();
    await _saveString(_kChatBgTint, tint);
  }

  Future<void> setLanguageCode(String code) async {
    if (code != 'zh' && code != 'en') return;
    if (_languageCode == code) return;
    _languageCode = code;
    notifyListeners();
    await _saveString(_kLanguage, code);
  }

  Future<void> setHomeLayout(HomeLayoutMode mode) async {
    if (_homeLayout == mode) return;
    _homeLayout = mode;
    notifyListeners();
    await _saveString(
      _kHomeLayout,
      mode == HomeLayoutMode.projectTree ? 'projectTree' : 'inbox',
    );
  }

  Future<void> setSplitListPaneWidth(double? width) async {
    final normalized = width != null
        ? double.parse(width.toStringAsFixed(1))
        : null;
    if (_splitListPaneWidth == normalized) return;
    _splitListPaneWidth = normalized;
    notifyListeners();
    if (!_shouldPersist) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized == null) {
        await prefs.remove(_kSplitListWidth);
      } else {
        await prefs.setDouble(_kSplitListWidth, normalized);
      }
    } catch (_) {}
  }

  Future<void> setNotifyThreadEvents(bool v) async {
    if (_notifyThreadEvents == v) return;
    _notifyThreadEvents = v;
    notifyListeners();
    await _saveBool(_kNotifyThreads, v);
  }

  Future<void> setNotifyApprovalAlerts(bool v) async {
    if (_notifyApprovalAlerts == v) return;
    _notifyApprovalAlerts = v;
    notifyListeners();
    await _saveBool(_kNotifyApprovals, v);
  }

  Future<void> setInAppCompletionBanners(bool v) async {
    if (_inAppCompletionBanners == v) return;
    _inAppCompletionBanners = v;
    notifyListeners();
    await _saveBool(_kInAppBanners, v);
  }

  Future<void> setShowWorkingSection(bool v) async {
    if (_showWorkingSection == v) return;
    _showWorkingSection = v;
    notifyListeners();
    await _saveBool(_kShowWorkingSection, v);
  }

  Future<void> setUse24HourTime(bool v) async {
    if (_use24HourTime == v) return;
    _use24HourTime = v;
    notifyListeners();
    await _saveBool(_kUse24HourTime, v);
  }

  Future<void> setConfirmUnpin(bool v) async {
    if (_confirmUnpin == v) return;
    _confirmUnpin = v;
    notifyListeners();
    await _saveBool(_kConfirmUnpin, v);
  }

  Future<void> setConfirmArchive(bool v) async {
    if (_confirmArchive == v) return;
    _confirmArchive = v;
    notifyListeners();
    await _saveBool(_kConfirmArchive, v);
  }

  Future<void> setConfirmDelete(bool v) async {
    if (_confirmDelete == v) return;
    _confirmDelete = v;
    notifyListeners();
    await _saveBool(_kConfirmDelete, v);
  }

  Future<void> setProjectSortByName(bool v) async {
    if (_projectSortByName == v) return;
    _projectSortByName = v;
    notifyListeners();
    await _saveBool(_kProjectSortByName, v);
  }

  Future<void> setShowRowMonogram(bool v) async {
    if (_showRowMonogram == v) return;
    _showRowMonogram = v;
    notifyListeners();
    await _saveBool(_kShowRowMonogram, v);
  }

  Future<void> setShowRowProviderIcon(bool v) async {
    if (_showRowProviderIcon == v) return;
    _showRowProviderIcon = v;
    notifyListeners();
    await _saveBool(_kShowRowProviderIcon, v);
  }

  Future<void> setDefaultFollowUpSteer(bool v) async {
    if (_defaultFollowUpSteer == v) return;
    _defaultFollowUpSteer = v;
    notifyListeners();
    await _saveBool(_kDefaultFollowUpSteer, v);
  }

  Future<void> setShowSlashSkills(bool v) async {
    if (_showSlashSkills == v) return;
    _showSlashSkills = v;
    notifyListeners();
    await _saveBool(_kShowSlashSkills, v);
  }

  Future<void> setShowMessageTimestamps(bool v) async {
    if (_showMessageTimestamps == v) return;
    _showMessageTimestamps = v;
    notifyListeners();
    await _saveBool(_kShowMessageTimestamps, v);
  }

  Future<void> setVoiceInputEnabled(bool v) async {
    if (_voiceInputEnabled == v) return;
    _voiceInputEnabled = v;
    notifyListeners();
    await _saveBool(_kVoiceInputEnabled, v);
  }

  Future<void> setVoiceLocaleMode(String mode) async {
    if (_voiceLocaleMode == mode) return;
    _voiceLocaleMode = mode;
    notifyListeners();
    await _saveString(_kVoiceLocaleMode, mode);
  }

  Future<void> setAutoSettleThreads(bool v) async {
    if (_autoSettleThreads == v) return;
    _autoSettleThreads = v;
    notifyListeners();
    await _saveBool(_kAutoSettleThreads, v);
  }

  Future<void> setAutoSettleDays(int days) async {
    final clamped = days.clamp(1, 90);
    if (_autoSettleDays == clamped) return;
    _autoSettleDays = clamped;
    notifyListeners();
    await _saveInt(_kAutoSettleDays, clamped);
  }

  Future<void> setDefaultModelSlug(String slug) async {
    if (_defaultModelSlug == slug) return;
    _defaultModelSlug = slug;
    notifyListeners();
    await _saveString(_kDefaultModelSlug, slug);
  }

  Future<void> setFallbackModelSlug(String slug) async {
    if (_fallbackModelSlug == slug) return;
    _fallbackModelSlug = slug;
    notifyListeners();
    await _saveString(_kFallbackModelSlug, slug);
  }

  Future<void> setDefaultRuntimeMode(String mode) async {
    if (_defaultRuntimeMode == mode) return;
    _defaultRuntimeMode = mode;
    notifyListeners();
    await _saveString(_kDefaultRuntimeMode, mode);
  }

  Future<void> setDefaultReasoningEffort(String effort) async {
    if (_defaultReasoningEffort == effort) return;
    _defaultReasoningEffort = effort;
    notifyListeners();
    await _saveString(_kDefaultReasoningEffort, effort);
  }

  Future<void> setDiffIgnoreWhitespace(bool v) async {
    if (_diffIgnoreWhitespace == v) return;
    _diffIgnoreWhitespace = v;
    notifyListeners();
    await _saveBool(_kDiffIgnoreWhitespace, v);
  }

  Future<void> setWorktreeStartFromRemote(bool v) async {
    if (_worktreeStartFromRemote == v) return;
    _worktreeStartFromRemote = v;
    notifyListeners();
    await _saveBool(_kWorktreeStartFromRemote, v);
  }

  Future<void> setLabCompactWorkingPill(bool v) async {
    if (_labCompactWorkingPill == v) return;
    _labCompactWorkingPill = v;
    notifyListeners();
    await _saveBool(_kLabCompactWorkingPill, v);
  }

  Future<void> setLabResizableSplitPane(bool v) async {
    if (_labResizableSplitPane == v) return;
    _labResizableSplitPane = v;
    notifyListeners();
    await _saveBool(_kLabResizableSplitPane, v);
  }
}
