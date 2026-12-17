import 'package:flutter/cupertino.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/secondary_button.dart';
import '../application/profile_controller.dart';
import '../domain/user_profile.dart';

/// 首次启动引导 / 设置页资料编辑：
/// - 用户名必填；
/// - 选填学院、专业、班级、姓名或昵称、QQ、微信；
/// - 每项与整体均可选择「展示」或「不展示」，只展示开启且已填写的字段；
/// - 资料只保存在本机，不上传服务器；加入申请时只把授权展示的字段发给房主。
class ProfileSetupPage extends StatefulWidget {
  const ProfileSetupPage({
    super.key,
    required this.controller,
    this.firstRun = false,
  });

  final ProfileController controller;

  /// true 表示首次启动引导（根页面）；false 表示从设置页进入编辑。
  final bool firstRun;

  @override
  State<ProfileSetupPage> createState() => _ProfileSetupPageState();
}

class _ProfileSetupPageState extends State<ProfileSetupPage> {
  late final TextEditingController _username;
  late final TextEditingController _university;
  late final TextEditingController _college;
  late final TextEditingController _major;
  late final TextEditingController _className;
  late final TextEditingController _nickname;
  late final TextEditingController _qq;
  late final TextEditingController _wechat;
  late bool _showOverall;
  late Map<ProfileField, bool> _visible;

  bool _saving = false;
  bool _saved = false;
  String? _usernameError;

  @override
  void initState() {
    super.initState();
    final profile = widget.controller.profile;
    _username = TextEditingController(text: profile?.username ?? '');
    _university = TextEditingController(text: profile?.university ?? '');
    _college = TextEditingController(text: profile?.college ?? '');
    _major = TextEditingController(text: profile?.major ?? '');
    _className = TextEditingController(text: profile?.className ?? '');
    _nickname = TextEditingController(text: profile?.nickname ?? '');
    _qq = TextEditingController(text: profile?.qq ?? '');
    _wechat = TextEditingController(text: profile?.wechat ?? '');
    _showOverall = profile?.showOverall ?? true;
    _visible = <ProfileField, bool>{
      for (final field in ProfileField.values)
        field: profile?.isFieldVisible(field) ?? true,
    };
  }

  @override
  void dispose() {
    _username.dispose();
    _university.dispose();
    _college.dispose();
    _major.dispose();
    _className.dispose();
    _nickname.dispose();
    _qq.dispose();
    _wechat.dispose();
    super.dispose();
  }

  TextEditingController _controllerFor(ProfileField field) => switch (field) {
    ProfileField.university => _university,
    ProfileField.college => _college,
    ProfileField.major => _major,
    ProfileField.className => _className,
    ProfileField.nickname => _nickname,
    ProfileField.qq => _qq,
    ProfileField.wechat => _wechat,
  };

  String _keyOf(ProfileField field) => field.wireKey;

  Future<void> _save() async {
    if (_saving) return;
    final username = UserProfile.clean(
      _username.text,
      UserProfile.maxUsernameLength,
    );
    if (!UserProfile.isValidUsername(username)) {
      setState(() => _usernameError = '请先填写用户名');
      return;
    }
    setState(() {
      _saving = true;
      _usernameError = null;
    });
    String cleanOf(ProfileField field) => UserProfile.clean(
      _controllerFor(field).text,
      UserProfile.maxFieldLength,
    );
    final profile = UserProfile(
      username: username,
      university: cleanOf(ProfileField.university),
      college: cleanOf(ProfileField.college),
      major: cleanOf(ProfileField.major),
      className: cleanOf(ProfileField.className),
      nickname: cleanOf(ProfileField.nickname),
      qq: cleanOf(ProfileField.qq),
      wechat: cleanOf(ProfileField.wechat),
      showOverall: _showOverall,
      fieldVisible: Map<ProfileField, bool>.unmodifiable(_visible),
    );
    try {
      await widget.controller.save(profile);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saved = true;
      });
      if (!widget.firstRun) {
        Navigator.of(context).pop(profile);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _usernameError = '保存失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final summary = _previewSummary();
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: widget.firstRun
          ? null
          : CupertinoNavigationBar(
              middle: const Text('我的资料'),
              backgroundColor: c.bg,
              border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
            ),
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.page,
            widget.firstRun ? AppSpacing.s4 : AppSpacing.s2,
            AppSpacing.page,
            AppSpacing.s4 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            if (widget.firstRun) ...[
              Text(
                '欢迎使用校园跑',
                key: const ValueKey('profile-setup-title'),
                style: AppText.title.copyWith(color: c.textPrimary),
              ),
              const SizedBox(height: AppSpacing.s1),
              Text(
                '先设置一个用户名，再按需补充资料。资料只保存在本机，不上传任何服务器；加入房间时只把「展示」的字段直接发给房主。',
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ] else
              Text(
                '资料只保存在本机，不上传任何服务器；可随时回来修改，或把某些字段设为「不展示」。',
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            const SizedBox(height: AppSpacing.s3),
            GlassCard(
              key: const ValueKey('profile-form-card'),
              padding: const EdgeInsets.all(AppSpacing.s2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Field(
                    key: const ValueKey('profile-username-field'),
                    label: '用户名（必填）',
                    controller: _username,
                    inputKey: const ValueKey('profile-username-input'),
                    placeholder: '例如：阿升',
                    maxLength: UserProfile.maxUsernameLength,
                  ),
                  if (_usernameError != null) ...[
                    const SizedBox(height: AppSpacing.s1),
                    Text(
                      _usernameError!,
                      key: const ValueKey('profile-username-error'),
                      style: AppText.caption.copyWith(color: c.accent),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.s2),
                  Row(
                    key: const ValueKey('profile-show-overall-row'),
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '对外展示我的资料',
                              style: AppText.body.copyWith(color: c.textPrimary),
                            ),
                            Text(
                              '关闭后只发送用户名，所有选填字段都不展示。',
                              style: AppText.caption.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      CupertinoSwitch(
                        key: const ValueKey('profile-show-overall'),
                        value: _showOverall,
                        activeTrackColor: c.accent,
                        onChanged: (value) =>
                            setState(() => _showOverall = value),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s3),
            Text(
              '选填资料（含所属大学；每项可选择展示 / 不展示）',
              style: AppText.body.copyWith(color: c.textPrimary),
            ),
            const SizedBox(height: AppSpacing.s1),
            for (final field in ProfileField.values) ...[
              GlassCard(
                key: ValueKey('profile-field-card-${_keyOf(field)}'),
                padding: const EdgeInsets.all(AppSpacing.s2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Field(
                      label: field.label,
                      controller: _controllerFor(field),
                      inputKey: ValueKey('profile-${_keyOf(field)}-input'),
                      placeholder: field == ProfileField.university
                          ? '例如：广州大学（可随时在「设置 → 我的资料」修改）'
                          : '选填，最多 ${UserProfile.maxFieldLength} 字',
                      maxLength: UserProfile.maxFieldLength,
                    ),
                    const SizedBox(height: AppSpacing.s1),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _showOverall
                                ? (_visible[field] ?? true)
                                      ? '展示：房主能看到'
                                      : '不展示：只留在本机'
                                : '整体不展示：只留在本机',
                            key: ValueKey('profile-${_keyOf(field)}-hint'),
                            style: AppText.caption.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                        CupertinoSwitch(
                          key: ValueKey('profile-${_keyOf(field)}-visible'),
                          value: _visible[field] ?? true,
                          activeTrackColor: c.accent,
                          onChanged: (value) =>
                              setState(() => _visible[field] = value),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.s1),
            ],
            const SizedBox(height: AppSpacing.s2),
            GlassCard(
              key: const ValueKey('profile-preview'),
              padding: const EdgeInsets.all(AppSpacing.s2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '房主将看到',
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.s1),
                  if (summary.isEmpty)
                    Text(
                      '（暂时没有可展示的资料）',
                      style: AppText.body.copyWith(color: c.textSecondary),
                    )
                  else
                    for (final row in summary)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '${row.label}：${row.value}',
                          key: ValueKey('profile-preview-${row.label}'),
                          style: AppText.body.copyWith(color: c.textPrimary),
                        ),
                      ),
                  const SizedBox(height: AppSpacing.s1),
                  Text(
                    '只保存在本机 · 不上传服务器 · 仅随加入申请经 Wi-Fi / 蓝牙直接发送',
                    style: AppText.caption.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.s3),
            PrimaryButton(
              key: const ValueKey('profile-save'),
              label: _saving
                  ? '保存中…'
                  : widget.firstRun
                  ? '开始使用'
                  : '保存资料',
              onPressed: _saving ? null : _save,
            ),
            if (_saved && widget.firstRun) ...[
              const SizedBox(height: AppSpacing.s1),
              Text(
                '资料已保存到本机。',
                key: const ValueKey('profile-saved-hint'),
                textAlign: TextAlign.center,
                style: AppText.caption.copyWith(color: c.textSecondary),
              ),
            ],
            if (!widget.firstRun) ...[
              const SizedBox(height: AppSpacing.s1),
              SecondaryButton(
                key: const ValueKey('profile-cancel'),
                label: '取消',
                onPressed: _saving ? null : () => Navigator.of(context).pop(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<({String label, String value})> _previewSummary() {
    final username = _username.text.trim();
    final rows = <({String label, String value})>[];
    if (username.isNotEmpty) rows.add((label: '用户名', value: username));
    if (!_showOverall) return rows;
    for (final field in ProfileField.values) {
      if (!(_visible[field] ?? true)) continue;
      final value = _controllerFor(field).text.trim();
      if (value.isEmpty) continue;
      rows.add((label: field.label, value: value));
    }
    return rows;
  }
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.label,
    required this.controller,
    required this.inputKey,
    required this.placeholder,
    required this.maxLength,
  });

  final String label;
  final TextEditingController controller;
  final Key inputKey;
  final String placeholder;
  final int maxLength;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption.copyWith(color: c.textSecondary)),
        const SizedBox(height: 2),
        CupertinoTextField(
          key: inputKey,
          controller: controller,
          placeholder: placeholder,
          maxLength: maxLength,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s2,
            vertical: 10,
          ),
          style: AppText.body.copyWith(color: c.textPrimary),
          placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
          decoration: BoxDecoration(
            color: c.glassFillSubtle,
            borderRadius: BorderRadius.circular(AppRadius.s),
            border: Border.all(color: c.glassBorder, width: 1),
          ),
        ),
      ],
    );
  }
}