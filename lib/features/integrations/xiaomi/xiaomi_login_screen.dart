import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import 'xiaomi_auth_client.dart';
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
  bool _showTokenGuide = false;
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('验证码已重新发送，请查收'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '重新发送失败：$e';
      });
    }
  }

  Future<void> _submitPassword() async {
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
      final session = await auth.loginWithPassword(
        username: user,
        password: pass,
      );
      await _finishWithSession(session);
    } on XiaomiAuthException catch (e) {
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
            _error = '发起二次验证失败：$e2';
          });
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
        if (e.needsCaptcha) {
          _mode = _LoginMode.passToken;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '登录失败：$e';
      });
    }
  }

  Future<void> _submit2fa() async {
    final ch = _challenge;
    final code = _codeCtrl.text.trim();
    if (ch == null || code.isEmpty) {
      setState(() => _error = '请输入收到的验证码');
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
        _error = e.toString();
      });
    }
  }

  Future<void> _submitPassToken() async {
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
        _error = e.toString();
      });
    }
  }

  Future<void> _finishWithSession(dynamic session) async {
    try {
      final res = await ref
          .read(xiaomiSyncControllerProvider.notifier)
          .onSignedIn(session);
      if (!mounted) return;
      final msg = res == null
          ? '已连接小米运动健康，后台将自动增量同步'
          : '已连接并完成同步：新增 ${res.totalInserted} 条，跳过重复 ${res.totalSkipped} 条';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(msg),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text('已保存登录态，首次同步稍后重试：$e'),
        ),
      );
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    return Scaffold(
      appBar: AppBar(title: const Text('连接小米运动健康')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
        children: [
          StaggeredReveal(
            index: 0,
            child: GradientHeroCard(
              badgeIcon: Icons.watch_rounded,
              badgeLabel: '国行直连 · 保留手环 NFC',
              startColor: PulseColors.xiaomiHeroStart,
              endColor: PulseColors.xiaomiHeroEnd,
              headline: const Text(
                '小米手环 8 NFC 无感同步',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: '直连官方云端，无第三方中转，保留公交卡与门禁',
            ),
          ),
          const SizedBox(height: 16),

          if (_challenge == null) ...[
            PillSegmentBar<_LoginMode>(
              selected: _mode,
              onSelected: (m) => setState(() {
                _mode = m;
                _error = null;
              }),
              items: const [
                (_LoginMode.password, '账号密码登录'),
                (_LoginMode.passToken, '粘贴 passToken'),
              ],
            ),
            const SizedBox(height: 14),
          ],

          if (_challenge != null)
            _build2faCard(ink, muted)
          else if (_mode == _LoginMode.password)
            _buildPasswordCard(ink, muted)
          else
            _buildPassTokenCard(ink, muted),

          if (_error != null) ...[
            const SizedBox(height: 12),
            PulseNoticeBanner(
              icon: Icons.error_outline_rounded,
              tone: PulseNoticeTone.error,
              message: _error!,
            ),
          ],

          const SizedBox(height: 18),
          const PulseNoticeBanner(
            icon: Icons.shield_outlined,
            tone: PulseNoticeTone.neutral,
            title: '隐私与安全承诺',
            message:
                '• 密码仅在本次登录换票时使用，绝不保存到数据库、备份或日志。\n'
                '• 仅将加密后的登录凭证保存在本机系统安全库，不经任何第三方服务器。\n'
                '• 打开或切回应用时自动静默增量同步（间隔 ≥ 15 分钟），覆盖睡眠、心率、血氧、体重与运动记录。',
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordCard(Color ink, Color muted) {
    return BentoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '小米账号登录',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '使用绑定「小米运动健康」的小米 ID、手机号或邮箱',
            style: TextStyle(fontSize: 12.5, color: muted),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _userCtrl,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: '小米账号 / 手机号 / 邮箱',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _passCtrl,
            obscureText: _obscurePass,
            textInputAction: TextInputAction.done,
            enabled: !_busy,
            onSubmitted: (_) => _submitPassword(),
            decoration: InputDecoration(
              labelText: '密码（绝不保存）',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePass
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _obscurePass = !_obscurePass),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submitPassword,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: const StadiumBorder(),
            ),
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    '登录并同步最近 14 天',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _build2faCard(Color ink, Color muted) {
    final ch = _challenge!;
    final methodLabel = ch.method == 'Email' ? '邮箱' : '手机短信';
    return BentoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SolidIconBadge(
                icon: Icons.verified_user_rounded,
                startColor: PulseColors.water,
                endColor: PulseColors.waterLight,
                size: 36,
                iconSize: 18,
                radius: 11,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '需要$methodLabel二次验证',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    Text(
                      ch.hint.isNotEmpty
                          ? '验证码已发送至 ${ch.hint}'
                          : '请查收小米账号$methodLabel验证码',
                      style: TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _codeCtrl,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            enabled: !_busy,
            onSubmitted: (_) => _submit2fa(),
            decoration: const InputDecoration(
              labelText: '6 位验证码',
              prefixIcon: Icon(Icons.pin_outlined),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: (_busy || _resendCooldown > 0) ? null : _resend2fa,
              child: Text(
                _resendCooldown > 0
                    ? '${_resendCooldown}s 后可重发'
                    : '重新发送验证码',
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                            _challenge = null;
                            _codeCtrl.clear();
                            _error = null;
                          }),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('返回'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _busy ? null : _submit2fa,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: const StadiumBorder(),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          '验证并开始同步',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPassTokenCard(Color ink, Color muted) {
    return BentoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '高级：passToken 直连登录',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '若密码登录触发图形验证，可在电脑浏览器登录小米账号后复制 Cookie 凭证连接。',
            style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                minimumSize: const Size(48, 40),
              ),
              onPressed: () =>
                  setState(() => _showTokenGuide = !_showTokenGuide),
              icon: Icon(
                _showTokenGuide
                    ? Icons.expand_less_rounded
                    : Icons.help_outline_rounded,
                size: 16,
              ),
              label: const Text('怎么获取？', style: TextStyle(fontSize: 12.5)),
            ),
          ),
          if (_showTokenGuide) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: PulseColors.sunkenOf(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '1. 在电脑浏览器打开并登录 account.xiaomi.com\n'
                '2. 按 F12 打开开发者工具，切到「应用 / Application」→「Cookie」\n'
                '3. 在列表中分别复制 passToken、cUserId 与 userId 粘贴到下方即可',
                style: TextStyle(fontSize: 12, height: 1.5, color: muted),
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 6),
          TextField(
            controller: _passTokenCtrl,
            enabled: !_busy,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'passToken',
              prefixIcon: Icon(Icons.key_rounded),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _cUserIdCtrl,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'cUserId',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _userIdCtrl,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'userId（可选）',
              prefixIcon: Icon(Icons.tag_rounded),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submitPassToken,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: const StadiumBorder(),
            ),
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    '使用 passToken 连接并同步',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }
}
