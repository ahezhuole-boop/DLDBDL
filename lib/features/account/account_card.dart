import 'dart:async';

import 'package:hiddify/features/account/account_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// DLDBDL account card on the home page: login entry when logged out;
/// email, remaining quota, daily check-in and re-import when logged in.
class AccountCard extends ConsumerStatefulWidget {
  const AccountCard({super.key});

  @override
  ConsumerState<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends ConsumerState<AccountCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(accountProvider).loggedIn) {
        ref.read(accountProvider.notifier).refreshQuota();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = ref.watch(accountProvider);
    final notifier = ref.read(accountProvider.notifier);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.account_circle_rounded, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  account.loggedIn ? (account.email ?? '已登录') : '多伦多不多了账号',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!account.loggedIn) ...[
              const Text('登录后自动导入节点，不用手动粘贴订阅链接。'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: account.busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const AccountLoginPage()),
                      ),
                child: const Text('登录 / 注册'),
              ),
            ] else ...[
              if (account.quotaRemainingBytes != null)
                Text(
                  '剩余流量：${formatBytes(account.quotaRemainingBytes!)}'
                  '${account.quotaTotalBytes != null ? ' / ${formatBytes(account.quotaTotalBytes!)}' : ''}',
                  style: theme.textTheme.bodyLarge,
                )
              else
                const Text('剩余流量：加载中…'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: account.busy ? null : notifier.checkin,
                    child: const Text('每日签到'),
                  ),
                  OutlinedButton(
                    onPressed: account.busy ? null : notifier.reimport,
                    child: const Text('重新导入节点'),
                  ),
                  TextButton(
                    onPressed: account.busy ? null : notifier.logout,
                    child: const Text('退出登录'),
                  ),
                ],
              ),
            ],
            if (account.busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (account.message != null) ...[
              const SizedBox(height: 8),
              Text(account.message!, style: theme.textTheme.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

class AccountLoginPage extends ConsumerStatefulWidget {
  const AccountLoginPage({super.key});

  @override
  ConsumerState<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends ConsumerState<AccountLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _inviteCode = TextEditingController();
  bool _registerMode = false;
  int _countdown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    _inviteCode.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final email = _email.text.trim();
    if (email.isEmpty || _countdown > 0) return;
    final sent = await ref.read(accountProvider.notifier).sendRegisterCode(email, inviteCode: _inviteCode.text);
    if (!sent || !mounted) return;
    setState(() => _countdown = 60);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _countdown <= 1) {
        timer.cancel();
        if (mounted) setState(() => _countdown = 0);
      } else {
        setState(() => _countdown--);
      }
    });
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) return;
    final notifier = ref.read(accountProvider.notifier);
    final code = _code.text.trim();
    if (_registerMode && ref.read(accountProvider).emailCodeRequired && code.length != 6) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('请先发送并填写邮箱验证码')));
      return;
    }
    final ok = _registerMode
        ? await notifier.register(email, password, code, inviteCode: _inviteCode.text)
        : await notifier.login(email, password);
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = ref.watch(accountProvider);
    return Scaffold(
      appBar: AppBar(title: Text(_registerMode ? '注册' : '登录')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('多伦多不多了', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text('自由无罪，万物皆自由。登录后节点会自动导入。'),
            const SizedBox(height: 24),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: '邮箱', border: OutlineInputBorder()),
            ),
            if (_registerMode) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _inviteCode,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: '邀请码（选填）',
                  hintText: '邀请制开放时必填，如 DLD-XXXX-XXXX',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      decoration: const InputDecoration(
                        labelText: '邮箱验证码',
                        hintText: '6 位数字',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: account.busy || _countdown > 0 ? null : _sendCode,
                    child: Text(_countdown > 0 ? '${_countdown}s 后重发' : '发送验证码'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: '密码', border: OutlineInputBorder()),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: account.busy ? null : _submit,
              child: Text(account.busy ? '处理中…' : (_registerMode ? '注册并登录' : '登录')),
            ),
            TextButton(
              onPressed: account.busy ? null : () => setState(() => _registerMode = !_registerMode),
              child: Text(_registerMode ? '已有账号？去登录' : '没有账号？去注册'),
            ),
            if (account.busy) const LinearProgressIndicator(),
            if (account.message != null) ...[
              const SizedBox(height: 12),
              Text(account.message!, style: theme.textTheme.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}


/// DLDBDL brand card shown at the top of the home page: channel avatar,
/// name, motto, the creator's dream, three promises and a YouTube button.
class BrandCard extends StatelessWidget {
  const BrandCard({super.key});

  static final _youtubeUri = Uri.parse('https://www.youtube.com/@asarat007');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blue = theme.colorScheme.primary;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.asset('assets/images/dldbdl_avatar.png', width: 56, height: 56, fit: BoxFit.cover),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('多伦多不多了', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text('自由无罪 万物皆自由', style: theme.textTheme.bodyMedium?.copyWith(color: blue, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => launchUrl(_youtubeUri, mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('YouTube'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('最大的愿望，就是所有人都不需要使用VPN。', style: theme.textTheme.bodyLarge),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final promise in const ['不收集数据', '无广告', '不搞暗套路'])
                  Chip(
                    avatar: Icon(Icons.check_circle_rounded, size: 16, color: blue),
                    label: Text(promise),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
