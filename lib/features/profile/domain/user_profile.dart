import 'package:flutter/foundation.dart';

/// 本机用户资料的选填字段（用户名必填，不在此枚举中）。
enum ProfileField { university, college, major, className, nickname, qq, wechat }

extension ProfileFieldX on ProfileField {
  /// 展示给用户 / 房主的字段中文名。
  String get label => switch (this) {
    ProfileField.university => '所属大学',
    ProfileField.college => '学院',
    ProfileField.major => '专业',
    ProfileField.className => '班级',
    ProfileField.nickname => '姓名 / 昵称',
    ProfileField.qq => 'QQ',
    ProfileField.wechat => '微信',
  };

  /// 协议里使用的稳定键名（只发已授权展示的字段）。
  String get wireKey => switch (this) {
    ProfileField.university => 'university',
    ProfileField.college => 'college',
    ProfileField.major => 'major',
    ProfileField.className => 'class_name',
    ProfileField.nickname => 'nickname',
    ProfileField.qq => 'qq',
    ProfileField.wechat => 'wechat',
  };
}

/// 本机用户资料：只保存在本机 SharedPreferences，不上传任何服务器。
///
/// - [username] 必填；
/// - 选填资料：学院 / 专业 / 班级 / 姓名或昵称 / QQ / 微信；
/// - [showOverall] 整体开关 + [fieldVisible] 逐项开关，两者都为 true 时才对外展示；
/// - 加入申请 / 房间摘要只发送 [visibleSummary] 里的字段。
@immutable
class UserProfile {
  const UserProfile({
    required this.username,
    this.university = '',
    this.college = '',
    this.major = '',
    this.className = '',
    this.nickname = '',
    this.qq = '',
    this.wechat = '',
    this.showOverall = true,
    this.fieldVisible = const <ProfileField, bool>{},
  });

  static const int maxFieldLength = 40;
  static const int maxUsernameLength = 20;

  final String username;
  final String university;
  final String college;
  final String major;
  final String className;
  final String nickname;
  final String qq;
  final String wechat;

  /// 整体是否展示我的资料（关闭后所有字段都不对外发送）。
  final bool showOverall;

  /// 逐项展示开关；缺省视为展示。
  final Map<ProfileField, bool> fieldVisible;

  String valueOf(ProfileField field) => switch (field) {
    ProfileField.university => university,
    ProfileField.college => college,
    ProfileField.major => major,
    ProfileField.className => className,
    ProfileField.nickname => nickname,
    ProfileField.qq => qq,
    ProfileField.wechat => wechat,
  };

  bool isFieldVisible(ProfileField field) => fieldVisible[field] ?? true;

  /// 该字段是否会被发给房主：整体开启 + 单项开启 + 字段非空。
  bool isShared(ProfileField field) =>
      showOverall && isFieldVisible(field) && valueOf(field).trim().isNotEmpty;

  /// 最终对外展示的字段（仅已授权且非空）。
  Map<String, String> visibleSummary() {
    final summary = <String, String>{};
    if (username.trim().isNotEmpty) summary['username'] = username.trim();
    if (!showOverall) return summary;
    for (final field in ProfileField.values) {
      if (!isShared(field)) continue;
      summary[field.wireKey] = valueOf(field).trim();
    }
    return summary;
  }

  /// 已填写但选择不展示的字段数量（用于提示）。
  int get hiddenFilledCount {
    if (!showOverall) {
      return ProfileField.values.where((f) => valueOf(f).trim().isNotEmpty).length;
    }
    return ProfileField.values
        .where((f) => valueOf(f).trim().isNotEmpty && !isFieldVisible(f))
        .length;
  }

  UserProfile copyWith({
    String? username,
    String? university,
    String? college,
    String? major,
    String? className,
    String? nickname,
    String? qq,
    String? wechat,
    bool? showOverall,
    Map<ProfileField, bool>? fieldVisible,
  }) => UserProfile(
    username: username ?? this.username,
    university: university ?? this.university,
    college: college ?? this.college,
    major: major ?? this.major,
    className: className ?? this.className,
    nickname: nickname ?? this.nickname,
    qq: qq ?? this.qq,
    wechat: wechat ?? this.wechat,
    showOverall: showOverall ?? this.showOverall,
    fieldVisible: fieldVisible ?? this.fieldVisible,
  );

  /// 把用户输入的原始草稿规整成可保存的资料（去空白、截断超长字段）。
  static String clean(String raw, int maxLength) {
    final trimmed = raw.trim();
    if (trimmed.length <= maxLength) return trimmed;
    return trimmed.substring(0, maxLength);
  }

  static bool isValidUsername(String raw) => raw.trim().isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'username': username,
    'university': university,
    'college': college,
    'major': major,
    'class_name': className,
    'nickname': nickname,
    'qq': qq,
    'wechat': wechat,
    'show_overall': showOverall,
    'field_visible': <String, bool>{
      for (final field in ProfileField.values)
        field.wireKey: isFieldVisible(field),
    },
  };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    String readString(String key) {
      final value = json[key];
      if (value is! String) return '';
      return clean(value, maxFieldLength);
    }

    final username = readString('username');
    if (username.isEmpty) {
      throw const FormatException('profile 缺少 username');
    }
    final visibleRaw = json['field_visible'];
    final visible = <ProfileField, bool>{};
    for (final field in ProfileField.values) {
      final value = visibleRaw is Map<String, dynamic>
          ? visibleRaw[field.wireKey]
          : null;
      visible[field] = value is bool ? value : true;
    }
    var showOverall = true;
    final overallRaw = json['show_overall'];
    if (overallRaw is bool) showOverall = overallRaw;
    return UserProfile(
      username: clean(username, maxUsernameLength),
      university: readString('university'),
      college: readString('college'),
      major: readString('major'),
      className: readString('class_name'),
      nickname: readString('nickname'),
      qq: readString('qq'),
      wechat: readString('wechat'),
      showOverall: showOverall,
      fieldVisible: visible,
    );
  }

  /// 把协议里收到的资料摘要转成可展示的行（仅白名单键，防止注入）。
  static List<({String label, String value})> summaryRows(
    Map<String, String> summary,
  ) {
    final rows = <({String label, String value})>[];
    final username = summary['username']?.trim();
    if (username != null && username.isNotEmpty) {
      rows.add((label: '用户名', value: username));
    }
    for (final field in ProfileField.values) {
      final value = summary[field.wireKey]?.trim();
      if (value == null || value.isEmpty) continue;
      rows.add((label: field.label, value: value));
    }
    return rows;
  }

  /// 从摘要中取展示名：优先昵称 / 姓名，其次用户名。
  static String displayNameOf(Map<String, String> summary) {
    final nickname = summary['nickname']?.trim();
    if (nickname != null && nickname.isNotEmpty) return nickname;
    final username = summary['username']?.trim();
    if (username != null && username.isNotEmpty) return username;
    return '附近跑友';
  }
}