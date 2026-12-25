import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:frontend/global.dart';
import 'package:frontend/services/api_service.dart';
import 'package:frontend/services/auth_service.dart';
import 'package:frontend/services/storage_service.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

class LoginController extends GetxController {
  LoginController({AuthService? authService, IStorageService? sessionStorage})
    : authService = authService ?? AuthService(),
      sessionStorage = sessionStorage ?? storage;

  final usernameController = TextEditingController();
  final passwordController = TextEditingController();
  final usernameFocus = FocusNode();
  final passwordFocus = FocusNode();
  final AuthService authService;
  final IStorageService sessionStorage;
  final obscurePassword = true.obs;
  final isLoading = false.obs;
  final errorMessage = ''.obs;
  final lockoutSecondsLeft = 0.obs;
  final submitted = false.obs;
  Timer? _lockoutTimer;

  void togglePassword() => obscurePassword.toggle();

  void _startLockout(int? seconds) {
    _lockoutTimer?.cancel();
    lockoutSecondsLeft.value = seconds == null || seconds < 1 ? 60 : seconds;
    errorMessage.value = 'Too many failed attempts. Try again in';
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (lockoutSecondsLeft.value <= 1) {
        timer.cancel();
        _lockoutTimer = null;
        lockoutSecondsLeft.value = 0;
        errorMessage.value = '';
      } else {
        lockoutSecondsLeft.value--;
      }
    });
  }

  void _clearLockout() {
    _lockoutTimer?.cancel();
    _lockoutTimer = null;
    lockoutSecondsLeft.value = 0;
  }

  Future<void> onLogin() async {
    if (isLoading.value || lockoutSecondsLeft.value > 0) return;
    if (usernameController.text.trim().isEmpty ||
        passwordController.text.isEmpty) {
      return;
    }
    isLoading.value = true;
    errorMessage.value = '';
    try {
      final response = await authService.login(
        name: usernameController.text.trim(),
        password: passwordController.text,
      );
      _clearLockout();
      await sessionStorage.lastUserLoginWrite(
        data: {
          'token': response['access_token'],
          'token_type': response['token_type'],
          'user': response['user'],
        },
      );
      await sessionStorage.appStartUpWrite(route: '/home');
      TextInput.finishAutofillContext();
      Get.offAllNamed('/home');
    } on ApiException catch (error) {
      if (error.statusCode == 429) {
        _startLockout(error.retryAfterSeconds);
      } else {
        errorMessage.value = error.statusCode == 401 || error.statusCode == 403
            ? 'Username or password is incorrect.'
            : 'Unable to sign in. Please try again.';
      }
    } on http.ClientException catch (_) {
      errorMessage.value =
          'Unable to connect. Check your connection and try again.';
    } on SocketException catch (_) {
      errorMessage.value =
          'Unable to connect. Check your connection and try again.';
    } on TimeoutException catch (_) {
      errorMessage.value =
          'Unable to connect. Check your connection and try again.';
    } catch (_) {
      errorMessage.value = 'Unable to sign in. Please try again.';
    } finally {
      isLoading.value = false;
    }
  }

  @override
  void onClose() {
    _lockoutTimer?.cancel();
    usernameController.dispose();
    passwordController.dispose();
    usernameFocus.dispose();
    passwordFocus.dispose();
    super.onClose();
  }
}
