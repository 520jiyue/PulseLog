import 'dart:async';

import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../band_art.dart';
import 'xiaomi_auth_client.dart';
import 'xiaomi_session_store.dart';
import 'xiaomi_sync_controller.dart';

enum _LoginMode { password, passToken }

/// 小米运动健康（国行 `hlth.io.mi.com`）直连登录与 2FA 验证页。
/// 密码仅用于当次向小米官方通行证换取会话凭证，绝不落盘存储。
class XiaomiLoginScreen extends ConsumerStatefulWidget {
  const XiaomiLoginScreen({super.key});

  @override
  ConsumerState<XiaomiLoginScreen> createState() => _XiaomiLoginScreenState();
}

class _XiaomiLoginScreenState extends ConsumerState<XiaomiLoginScreen> {
  _LoginMode _mode = _LoginMode.password;

  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();

  final _passTokenCtrl = TextEditingController();
  final _cUserIdCtrl = TextEditingController();
  final _userIdCtrl = TextEditingController();

  bool _obscurePass = true;
  bool _busy = false;
  int _resendCooldown = 0;
  Timer? _resendTimer;
  String? _error;
  Xiaomi2faChallenge? _challenge;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _codeCtrl.dispose();
    _passTokenCtrl.dispose();
    _cUserIdCtrl.dispose();
    _userIdCtrl.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendCooldown = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        t.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  Future<void> _resend2fa() async {
    final ch = _challenge;
    if (ch == null || _busy || _resendCooldown > 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(xiaomiAuthClientProvider).resend2faCode(ch);
      if (!mounted) return;
      setState(() => _busy = false);
      _startResendCooldown();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '重新发送失败，请稍后重试';
      });
    }
  }

  Future<void> _submitPassword() async {
    if (_busy) return;
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text;
    if (user.isEmpty || pass.isEmpty) {
      setState(() => _error = '请输入小米账号和密码');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final auth = ref.read(xiaomiAuthClientProvider);
    try {
      final session = await auth.loginWithPassword(username: user, password: pass);
      await _finishWithSession(session);
    } on XiaomiAuthException catch (e) {
      if (!mounted) return;
      if (e.needs2fa && e.notificationUrl != null) {
        try {
          final ch = await auth.start2fa(
            e.notificationUrl!,
            deviceId: e.deviceId,
            initialCookies: e.sessionCookies,
          );
          if (!mounted) return;
          setState(() {
            _challenge = ch;
            _busy = false;
            _error = null;
          });
          _startResendCooldown();
          return;
        } catch (e2) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _error = '发送验证码失败，请稍后重试';
          });
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
        if (e.needsCaptcha) {
          _error = '需要额外验证，请在小米运动健康完成验证后重试，或使用其他方式';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '登录失败，请稍后重试';
      });
    }
  }

  Future<void> _submit2fa() async {
    if (_busy) return;
    final ch = _challenge;
    final code = _codeCtrl.text.trim();
    if (ch == null || code.length != 6) {
      setState(() => _error = '请输入 6 位验证码');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final auth = ref.read(xiaomiAuthClientProvider);
      final session = await auth.finish2fa(challenge: ch, code: code);
      await _finishWithSession(session);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is XiaomiAuthException ? e.message : '连接失败，请重试';
      });
    }
  }

  Future<void> _submitPassToken() async {
    if (_busy) return;
    final passToken = _passTokenCtrl.text.trim();
    final cUserId = _cUserIdCtrl.text.trim();
    final userId = _userIdCtrl.text.trim();
    if (passToken.isEmpty || cUserId.isEmpty) {
      setState(() => _error = '请至少填写 passToken 和 cUserId');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final auth = ref.read(xiaomiAuthClientProvider);
      final session = await auth.exchangePassToken(
        passToken: passToken,
        cUserId: cUserId,
        userId: userId,
      );
      await _finishWithSession(session);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is XiaomiAuthException ? e.message : '连接失败，请重试';
      });
    }
  }

  Future<void> _finishWithSession(XiaomiSession session) async {
    if (!mounted) return;
    try {
      await ref.read(xiaomiSyncControllerProvider.notifier).onSignedIn(session);
    } catch (_) {
      if (!mounted) return;
      // 只有会话实际保存成功后才返回来源页，首次同步失败在卡片上重试。
      if (!ref.read(xiaomiSyncControllerProvider).connected) {
        setState(() {
          _busy = false;
          _error = '未能保存连接，请重试';
        });
        return;
      }
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  void _switchMode() {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _obscurePass = true;
      _mode = _mode == _LoginMode.password ? _LoginMode.passToken : _LoginMode.password;
      _passCtrl.clear();
      _passTokenCtrl.clear();
      _userIdCtrl.clear();
      _cUserIdCtrl.clear();
    });
  }

  void _cancelCode() {
    _resendTimer?.cancel();
    setState(() {
      _challenge = null;
      _codeCtrl.clear();
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final muted = PulseColors.mutedOf(context);
    final challenge = _challenge;
    final advanced = _mode == _LoginMode.passToken;
    final method = challenge?.method == 'Email' ? '邮箱' : '手机';
    final title = challenge != null
        ? '$method验证'
        : advanced
        ? '凭证登录'
        : '小米账号';
    final hint = challenge != null
        ? '验证码已发送至 ${challenge.hint.isEmpty ? method : challenge.hint}'
        : advanced
        ? '仅使用自己的小米账号凭证'
        : '使用绑定手环的小米 ID、手机号或邮箱';
    final submit = challenge != null
        ? _submit2fa
        : advanced
        ? _submitPassToken
        : _submitPassword;
    return Scaffold(
      appBar: AppBar(title: const Text('连接小米运动健康', style: TextStyle(fontSize: 22))),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 6, 16),
              child: Row(
                children: [
                  const BandArt(color: Color(0xfff57832), size: 80),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '同步最近 14 天',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
                        ),
                        const SizedBox(height: 5),
                        Text('中国大陆 · 非官方接入', style: TextStyle(fontSize: 13, color: muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            BentoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(hint, style: TextStyle(fontSize: 13, color: muted)),
                  const SizedBox(height: 20),
                  if (challenge != null) ...[
                    TextField(
                      controller: _codeCtrl,
                      enabled: !_busy,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(6),
                      ],
                      onChanged: _clearError,
                      onSubmitted: (_) => _submit2fa(),
                      decoration: const InputDecoration(
                        labelText: '6 位验证码',
                        prefixIcon: Icon(Icons.pin_outlined),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _busy || _resendCooldown > 0 ? null : _resend2fa,
                        child: Text(_resendCooldown > 0 ? '${_resendCooldown}s 后可重发' : '重新发送验证码'),
                      ),
                    ),
                  ] else if (!advanced) ...[
                    TextField(
                      controller: _userCtrl,
                      enabled: !_busy,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      onChanged: _clearError,
                      decoration: const InputDecoration(
                        labelText: '账号',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _passCtrl,
                      enabled: !_busy,
                      obscureText: _obscurePass,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.done,
                      onChanged: _clearError,
                      onSubmitted: (_) => _submitPassword(),
                      decoration: InputDecoration(
                        labelText: '密码',
                        prefixIcon: const Icon(Icons.lock_outline_rounded),
                        suffixIcon: IconButton(
                          tooltip: _obscurePass ? '显示密码' : '隐藏密码',
                          onPressed: _busy
                              ? null
                              : () => setState(() => _obscurePass = !_obscurePass),
                          icon: Icon(
                            _obscurePass
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                  ] else ...[
                    for (final (controller, label, icon) in [
                      (_passTokenCtrl, 'passToken', Icons.key_rounded),
                      (_cUserIdCtrl, 'cUserId', Icons.badge_outlined),
                      (_userIdCtrl, 'userId（可选）', Icons.tag_rounded),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextField(
                          controller: controller,
                          enabled: !_busy,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: _clearError,
                          textInputAction: controller == _userIdCtrl
                              ? TextInputAction.done
                              : TextInputAction.next,
                          onSubmitted: controller == _userIdCtrl ? (_) => _submitPassToken() : null,
                          decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
                        ),
                      ),
                    Text('凭证具有登录权限，请勿发给他人。', style: TextStyle(fontSize: 12, color: muted)),
                  ],
                  AnimatedSize(
                    duration: PulseMotion.durationOf(context, PulseMotion.fast),
                    child: _error == null
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy ? null : submit,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      backgroundColor: const Color(0xffbc460b),
                      foregroundColor: Colors.white,
                    ),
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 19,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            challenge != null
                                ? '验证并同步'
                                : advanced
                                ? '连接并同步'
                                : '登录并同步',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : challenge != null
                        ? _cancelCode
                        : _switchMode,
                    child: Text(
                      challenge != null || advanced ? '返回账号登录' : '使用其他方式',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.shield_outlined, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '密码仅用于本次登录。连接后从小米云端同步，先在小米运动健康里同步手环。',
                      style: TextStyle(fontSize: 12, height: 1.55, color: muted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _clearError(String _) {
    if (_error != null) setState(() => _error = null);
  }
}
