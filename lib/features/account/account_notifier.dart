import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/profile/data/profile_data_providers.dart';
import 'package:hiddify/features/profile/model/duplicate_profile_choice.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// DLDBDL （多伦多不多了） account backend.
///
/// Change this constant when the backend gets its own domain.
abstract final class AccountBackend {
  static const httpsBase = 'https://50.114.59.162.sslip.io:8443';
}

class AccountState {
  const AccountState({
    this.email,
    this.token,
    this.quotaTotalBytes,
    this.quotaRemainingBytes,
    this.busy = false,
    this.message,
    this.emailCodeRequired = true,
  });

  final String? email;
  final String? token;
  final int? quotaTotalBytes;
  final int? quotaRemainingBytes;
  final bool busy;

  /// Last result or error, shown to the user as-is.
  final String? message;

  /// False only when the backend reports email sending is not configured
  /// yet; registration then proceeds without a code until SMTP is set up.
  final bool emailCodeRequired;

  bool get loggedIn => token != null && token!.isNotEmpty;

  AccountState copyWith({
    String? email,
    String? token,
    int? quotaTotalBytes,
    int? quotaRemainingBytes,
    bool? busy,
    String? message,
    bool? emailCodeRequired,
    bool clearMessage = false,
  }) {
    return AccountState(
      email: email ?? this.email,
      token: token ?? this.token,
      quotaTotalBytes: quotaTotalBytes ?? this.quotaTotalBytes,
      quotaRemainingBytes: quotaRemainingBytes ?? this.quotaRemainingBytes,
      busy: busy ?? this.busy,
      message: clearMessage ? null : (message ?? this.message),
      emailCodeRequired: emailCodeRequired ?? this.emailCodeRequired,
    );
  }
}

final accountProvider = NotifierProvider<AccountNotifier, AccountState>(AccountNotifier.new);

class AccountNotifier extends Notifier<AccountState> {
  static const _emailKey = 'dldbdl_account_email';
  static const _tokenKey = 'dldbdl_account_token';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider).requireValue;

  @override
  AccountState build() {
    return AccountState(email: _prefs.getString(_emailKey), token: _prefs.getString(_tokenKey));
  }

  Dio _dio(String base) => Dio(
    BaseOptions(
      baseUrl: base,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 15),
      headers: {'Content-Type': 'application/json'},
      validateStatus: (_) => true,
    ),
  );

  Future<Response<dynamic>> _request(
    Future<Response<dynamic>> Function(Dio dio) request,
  ) => request(_dio(AccountBackend.httpsBase));

  Map<String, dynamic> _body(Response<dynamic> response) {
    final data = response.data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return const {};
  }

  String _errorText(Response<dynamic> response, String fallback) {
    final body = _body(response);
    final error = body['error'] ?? body['detail'] ?? body['message'];
    if (error == 'registration_closed_invite_only' || error == 'registration_closed') {
      return '注册暂未开放，请等正式开放或联系 @asarat07。';
    }
    switch (error) {
      case 'invalid_email':
        return '邮箱格式不正确。';
      case 'email_already_registered':
        return '这个邮箱已经注册过了，直接登录即可。';
      case 'email_not_configured':
        return '邮箱验证暂未开通，可直接填密码注册。';
      case 'email_send_failed':
        return '验证码发送失败，请稍后重试。';
      case 'rate_limited':
        return '发送太频繁，请稍后再试。';
      case 'code_required':
        return '请输入邮箱收到的 6 位验证码。';
      case 'code_invalid':
        return '验证码不正确，请核对后重试。';
      case 'code_expired':
        return '验证码已过期，请重新发送。';
      case 'code_attempts_exceeded':
        return '验证码错误次数太多，请重新发送。';
      case 'invite_code_required':
        return '需要邀请码才能注册，请填写邀请码。';
      case 'invite_code_invalid':
        return '邀请码无效，请核对后重试。';
      case 'invite_code_expired':
        return '邀请码已过期，请联系 @asarat07。';
      case 'invite_code_exhausted':
        return '邀请码已被用完，请联系 @asarat07。';
      case 'registration_full':
        return '本批名额已满，请等下一批开放。';
      case 'device_already_registered':
        return '该设备已注册过账号，请直接登录。';
      case 'email_domain_not_allowed':
        return '暂不支持该邮箱注册，请使用 QQ、Gmail、Proton、Outlook、163 等主流邮箱，临时邮箱不可用。';
      case 'quota_exceeded':
        return '本月流量已用完，签到或等下月自动恢复。';
    }
    if (error is String && error.isNotEmpty) return error;
    return '$fallback（HTTP ${response.statusCode}）';
  }

  Future<bool> login(String email, String password) => _auth('/api/login', email, password, isRegister: false);

  Future<bool> register(String email, String password, String code, {String inviteCode = ''}) =>
      _auth('/api/register', email, password, isRegister: true, code: code, inviteCode: inviteCode);

  /// Sends a 6-digit registration code to [email]. Returns true when the
  /// code was sent (start the resend countdown); false otherwise, with the
  /// reason in [AccountState.message].
  Future<bool> sendRegisterCode(String email, {String inviteCode = ''}) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      final response = await _request(
        (dio) => dio.post<dynamic>('/api/register/send-code', data: {'email': email, if (inviteCode.trim().isNotEmpty) 'invite_code': inviteCode.trim()}),
      );
      if (response.statusCode != null && response.statusCode! < 300) {
        state = state.copyWith(busy: false, emailCodeRequired: true, message: '验证码已发送到邮箱，10 分钟内有效。');
        return true;
      }
      final notConfigured = _body(response)['error'] == 'email_not_configured';
      state = state.copyWith(
        busy: false,
        emailCodeRequired: notConfigured ? false : state.emailCodeRequired,
        message: _errorText(response, '验证码发送失败'),
      );
      return false;
    } on DioException {
      state = state.copyWith(busy: false, message: '连不上服务器，请检查网络后重试。');
      return false;
    }
  }

  Future<String> _deviceId() async {
    String? raw;
    try {
      raw = await const MethodChannel('com.hiddify.app/method').invokeMethod<String>('get_android_id');
    } catch (_) {}
    if ((raw == null || raw.isEmpty) && Platform.isWindows) {
      // Machine identity on Windows: computer + user name, hashed below.
      final env = Platform.environment;
      final machine = '${env['COMPUTERNAME'] ?? Platform.localHostname}:${env['USERNAME'] ?? ''}';
      if (machine.trim().isNotEmpty && machine != ':') raw = 'win:$machine';
    }
    if (raw == null || raw.isEmpty) {
      raw = _prefs.getString('dldbdl_device_id');
      if (raw == null || raw.isEmpty) {
        final rnd = Random.secure();
        raw = List.generate(32, (_) => rnd.nextInt(16).toRadixString(16)).join();
        await _prefs.setString('dldbdl_device_id', raw);
      }
    }
    return sha256.convert(utf8.encode('dldbdl-device:$raw')).toString();
  }

  Future<bool> _auth(String path, String email, String password, {required bool isRegister, String code = '', String inviteCode = ''}) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      final deviceId = isRegister ? await _deviceId() : '';
      var response = await _request(
        (dio) => dio.post<dynamic>(
          path,
          data: {'email': email, 'password': password, if (isRegister && code.isNotEmpty) 'code': code, if (isRegister && inviteCode.trim().isNotEmpty) 'invite_code': inviteCode.trim(), if (isRegister) 'device_id': deviceId},
        ),
      );
      var body = _body(response);
      // Some backends answer register without a token; log in right after.
      if (isRegister && response.statusCode != null && response.statusCode! < 300 && body['token'] == null) {
        response = await _request(
          (dio) => dio.post<dynamic>('/api/login', data: {'email': email, 'password': password}),
        );
        body = _body(response);
      }
      final token = body['token'];
      if (response.statusCode == null || response.statusCode! >= 300 || token is! String || token.isEmpty) {
        state = state.copyWith(busy: false, message: _errorText(response, isRegister ? '注册失败' : '登录失败'));
        return false;
      }
      await _prefs.setString(_emailKey, email);
      await _prefs.setString(_tokenKey, token);
      state = state.copyWith(email: email, token: token, message: '登录成功，正在导入节点…');
      final imported = await importSubscription();
      await refreshQuota();
      state = state.copyWith(
        busy: false,
        message: imported ? '登录成功，节点已自动导入，点中间按钮即可连接。' : state.message,
      );
      return true;
    } on DioException {
      state = state.copyWith(busy: false, message: '连不上服务器，请检查网络后重试。');
      return false;
    } catch (_) {
      state = state.copyWith(busy: false, message: '出了点问题，请重试。');
      return false;
    }
  }

  Future<void> logout() async {
    await _prefs.remove(_emailKey);
    await _prefs.remove(_tokenKey);
    state = const AccountState(message: '已退出登录。已导入的节点配置仍保留，可在配置列表里删除。');
  }

  Options get _authOptions => Options(headers: {'Authorization': 'Bearer ${state.token}'});

  /// Fetches the subscription link and imports it as the active profile,
  /// reusing the upstream profile repository. Re-importing the same link
  /// updates the existing profile instead of adding a copy.
  Future<bool> importSubscription() async {
    if (!state.loggedIn) return false;
    try {
      final response = await _request((dio) => dio.get<dynamic>('/api/subscription', options: _authOptions));
      final link = _body(response)['link'];
      if (response.statusCode == null || response.statusCode! >= 300 || link is! String || link.isEmpty) {
        state = state.copyWith(message: _errorText(response, '获取节点失败'));
        return false;
      }
      if (link.startsWith('http://') || link.startsWith('https://')) {
        final repo = await ref.read(profileRepositoryProvider.future);
        final result = await repo
            .upsertRemote(
              link,
              activate: true,
              userOverride: const UserOverride(name: '多伦多不多了'),
              onDuplicate: (_) async => DuplicateProfileChoice.useExisting,
            )
            .run();
        if (result.isLeft()) {
          state = state.copyWith(message: '节点导入失败，请稍后在账号卡片里点“重新导入节点”重试。');
          return false;
        }
      } else {
        // A raw proxy link rather than a subscription URL: hand it to the
        // upstream add-profile flow, which knows how to parse it.
        await ref.read(addProfileNotifierProvider.notifier).addClipboard(link);
        if (ref.read(addProfileNotifierProvider).hasError) {
          state = state.copyWith(message: '节点导入失败，请稍后重试。');
          return false;
        }
      }
      return true;
    } on DioException {
      state = state.copyWith(message: '连不上服务器，节点没有导入。');
      return false;
    }
  }

  Future<void> reimport() async {
    if (state.busy) return;
    state = state.copyWith(busy: true, clearMessage: true);
    final ok = await importSubscription();
    state = state.copyWith(busy: false, message: ok ? '节点已重新导入。' : state.message);
  }

  Future<void> refreshQuota() async {
    if (!state.loggedIn) return;
    try {
      final response = await _request((dio) => dio.get<dynamic>('/api/quota', options: _authOptions));
      final body = _body(response);
      final total = body['total_bytes'];
      final remaining = body['remaining_bytes'];
      if (total is num && remaining is num) {
        state = state.copyWith(quotaTotalBytes: total.toInt(), quotaRemainingBytes: remaining.toInt());
      }
    } on DioException {
      // Quota is display-only; a failed refresh keeps the last numbers.
    }
  }

  Future<void> checkin() async {
    if (state.busy || !state.loggedIn) return;
    state = state.copyWith(busy: true, clearMessage: true);
    try {
      final response = await _request((dio) => dio.post<dynamic>('/api/checkin', options: _authOptions));
      if (response.statusCode != null && response.statusCode! < 300) {
        final body = _body(response);
        final added = body['added_bytes'] ?? body['reward_bytes'] ?? body['bonus_bytes'];
        state = state.copyWith(
          message: added is num ? '签到成功，+${formatBytes(added.toInt())} 流量。' : '签到成功。',
        );
      } else {
        state = state.copyWith(message: _errorText(response, '签到失败'));
      }
      await refreshQuota();
    } on DioException {
      state = state.copyWith(message: '连不上服务器，签到没成功。');
    }
    state = state.copyWith(busy: false);
  }
}

String formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}
