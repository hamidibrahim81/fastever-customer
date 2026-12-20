
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:fastevergo_v1/features/loading/global_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../startup/startup_gate.dart';
import 'login_support.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _countryController = TextEditingController(text: '91');
  final TextEditingController _otpController = TextEditingController();

  final FirebaseAuth _auth = FirebaseAuth.instance;

  String _verificationId = "";

  int? _resendToken;

  bool _otpSent = false;

  bool _isLoading = false;
  bool _otpRequestLocked = false;
  bool _isSendingOtp = false;
  bool _isVerifyingOtp = false;

  String _loadingTitle = "Please wait...";
  String _loadingSubtitle = "This may take a few seconds.";

  Timer? _timer;
  Timer? _requestWatchdog;
  Timer? _verificationWatchdog;
  bool _awaitingOtpCallback = false;
  int? _verificationGeneration;
  int _requestGeneration = 0;
  bool _loginCompleted = false;
  bool _signInInProgress = false;

  int _secondsRemaining = 0;

  bool _canResend = true;
  bool _cooldownReady = false;
  bool _attemptedOtp = false;
  String? _statusMessage;
  bool _slowVerification = false;
  bool _slowRequest = false;
  Timer? _guidanceTimer;
  bool _showRecovery = false;
  bool _autoSubmitted = false;

  DateTime? _nextOtpAllowedAt;

  static const String _otpCooldownKey =
      'fastever_next_otp_allowed_at';

  static const int _otpCooldownDuration = 30;
  static const Duration _requestWaitLimit = Duration(seconds: 45);

  // FASTever Brand Color
  static const Color _brandYellow = Color(0xFFFFC400);

  final String _privacyUrl =
      "https://sites.google.com/view/fastever-privacy";

  final String _termsUrl =
      "https://sites.google.com/view/fastever-termsconditions/home";

  final String _shippingUrl =
      "https://sites.google.com/view/shipping-and-delivery-policy-k/home";

  final String _refundUrl =
      "https://sites.google.com/view/refundandcancellationpolicykee/home";

  @override
  void initState() {
    super.initState();
    _restoreOtpCooldown();
  }

  Future<void> _restoreOtpCooldown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_otpCooldownKey);
      if (!mounted) return;
      if (saved != null) {
        final restored = DateTime.fromMillisecondsSinceEpoch(saved);
        // Never replace a newer in-memory deadline with an older saved one.
        if (_nextOtpAllowedAt == null ||
            restored.isAfter(_nextOtpAllowedAt!)) {
          _nextOtpAllowedAt = restored;
        }
      }
    } catch (e) {
      debugPrint('OTP cooldown restore error: $e');
      _nextOtpAllowedAt ??= DateTime.now().add(
        const Duration(seconds: _otpCooldownDuration),
      );
    }
    if (!mounted) return;
    setState(() => _cooldownReady = true);
    _startTimer();
  }

  @override
  void dispose() {
    _requestGeneration++;
    _guidanceTimer?.cancel();
    _requestWatchdog?.cancel();
    _verificationWatchdog?.cancel();
    _countryController.dispose();
    _timer?.cancel();
    _phoneController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _resetLoadingStates() {
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _isSendingOtp = false;
      _isVerifyingOtp = false;
      _otpRequestLocked = false;
      _slowVerification = false;
      _slowRequest = false;
      _showRecovery = false;
    });
  }

  int get _remainingCooldownSeconds {
    final deadline = _nextOtpAllowedAt;
    if (deadline == null) return 0;
    final milliseconds = deadline.difference(DateTime.now()).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  String get _countdownText {
    final seconds = _secondsRemaining;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  void _startTimer() {
    _timer?.cancel();
    if (!mounted) return;

    void update() {
      if (!mounted) return;
      final remaining = _remainingCooldownSeconds;
      setState(() {
        _secondsRemaining = remaining;
        _canResend = remaining == 0;
      });
      if (remaining == 0) _timer?.cancel();
    }

    update();
    if (_remainingCooldownSeconds > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => update());
    }
  }

  // Starts on request attempt, not only after codeSent. This is a UX guard,
  // NOT a security boundary or a server-enforced SMS quota.
  Future<void> _beginOtpCooldown() async {
    final deadline = DateTime.now().add(
      const Duration(seconds: _otpCooldownDuration),
    );
    _nextOtpAllowedAt = deadline;
    _startTimer();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_otpCooldownKey, deadline.millisecondsSinceEpoch);
    } catch (e) {
      debugPrint('OTP cooldown save error: $e');
    }
  }

  bool _isCurrentRequest(int generation) =>
      mounted && !_loginCompleted && generation == _requestGeneration;

  void _stopRequestWait() {
    _requestWatchdog?.cancel();
    _guidanceTimer?.cancel();
    _requestWatchdog = null;
  }

  String _friendlyFirebaseError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-phone-number':
        return 'Invalid phone number. Please check and try again.';
      case 'too-many-requests':
      case 'quota-exceeded':
        return 'Too many OTP requests. Please wait before trying again.';
      case 'invalid-verification-code':
        return 'Incorrect OTP. Please check the code and try again.';
      case 'session-expired':
      case 'invalid-verification-id':
        return 'OTP expired. Please request a new code.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      case 'app-not-authorized':
      case 'invalid-app-credential':
      case 'captcha-check-failed':
      case 'missing-app-credential':
      case 'missing-client-identifier':
      case 'notification-not-forwarded':
      case 'app-verification-failed':
        return 'App verification failed (${e.code}). Please contact FASTever support.';
      default:
        return 'Verification failed (${e.code}). Please try again.';
    }
  }

  // Never log phone numbers, OTPs, verification IDs or credentials.
  void _logOtpFailure(String stage, String code) {
    debugPrint('FASTever OTP: $stage; code=$code');
  }

  String? _validatedPhone() {
    final country = _countryController.text.trim();
    final national = _phoneController.text.trim();
    if (!RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(country) ||
        !RegExp(r'^[0-9]+$').hasMatch(national) ||
        country.length + national.length > 15) return null;
    if (country == '91' && national.length != 10) return null;
    final full = '+$country$national';
    try {
      final parsed = PhoneNumber.parse(full);
      return parsed.isValid() ? full : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _launchURL(String url) async {
    try {
      final opened = await launchUrl(Uri.parse(url),
          mode: LaunchMode.externalApplication);
      if (!opened && mounted) _showError('Unable to open this link. Please try again.');
    } catch (_) {
      if (mounted) _showError('Unable to open this link. Please try again.');
    }
  }

  void _armRequestWatchdog(int generation) {
    _stopRequestWait();
    _guidanceTimer = Timer(const Duration(seconds: 15), () {
      if (_isCurrentRequest(generation) && _awaitingOtpCallback) {
        setState(() => _slowRequest = true);
      }
    });
    _requestWatchdog = Timer(_requestWaitLimit, () {
      if (!_isCurrentRequest(generation) || !_awaitingOtpCallback ||
          _signInInProgress) return;
      _awaitingOtpCallback = false;
      // Accept a late valid callback until the customer starts a new request.
      _logOtpFailure('request', 'callback-timeout');
      _resetLoadingStates();
      _showError('OTP request is taking too long. Please try again.');
    });
  }

  void _acceptVerificationId(int generation, String id, {int? token,
      bool fromCodeSent = false}) {
    if (!_isCurrentRequest(generation) || id.isEmpty) return;
    // A timeout must not overwrite a codeSent ID from the same request.
    if (!fromCodeSent && _verificationGeneration == generation) return;
    _awaitingOtpCallback = false;
    _stopRequestWait();
    setState(() {
      if (_verificationId != id) _otpController.clear();
      _verificationId = id;
      _verificationGeneration = generation;
      if (fromCodeSent) _resendToken = token;
      _otpSent = true;
      _slowRequest = false;
      _statusMessage = null;
      if (!_signInInProgress) {
        _isLoading = false;
        _isSendingOtp = false;
        _otpRequestLocked = false;
      }
    });
  }

  void _requestFailed(int generation, String code, String message) {
    if (!_isCurrentRequest(generation)) return;
    _logOtpFailure('request', code);
    if (_verificationGeneration == generation && _verificationId.isNotEmpty) return;
    _awaitingOtpCallback = false;
    _stopRequestWait();
    if (_signInInProgress) return;
    _resetLoadingStates();
    _showError(message);
  }

  Future<void> _sendOTP() async {
    if (!_cooldownReady || _otpRequestLocked || _isLoading ||
        _loginCompleted || _signInInProgress) return;
    final remaining = _remainingCooldownSeconds;
    if (remaining > 0) {
      _showError('Please wait $remaining seconds before requesting another OTP.');
      _startTimer();
      return;
    }
    final phone = _validatedPhone();
    if (phone == null) {
      _showError('Please enter a valid phone number and country code.');
      return;
    }
    FocusScope.of(context).unfocus();
    final generation = ++_requestGeneration;
    final token = _otpSent ? _resendToken : null;
    _verificationId = "";
    _verificationGeneration = null;
    _otpController.clear();
    _awaitingOtpCallback = true;
    setState(() {
      _attemptedOtp = true;
      _otpSent = false;
      _resendToken = null;
      _showRecovery = false;
      _statusMessage = null;
      _autoSubmitted = false;
      _slowRequest = false;
      _isLoading = true;
      _isSendingOtp = true;
      _otpRequestLocked = true;
      _loadingTitle = 'Sending OTP...';
      _loadingSubtitle = 'Please wait while we verify your phone number.';
    });
    unawaited(_beginOtpCooldown());
    _armRequestWatchdog(generation);
    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: phone,
        timeout: const Duration(seconds: 30),
        forceResendingToken: token,
        verificationCompleted: (credential) {
          if (!_isCurrentRequest(generation)) return;
          final id = credential.verificationId;
          if (id != null && id.isNotEmpty) {
            _acceptVerificationId(generation, id);
          }
          unawaited(_signInWithCredential(credential, automatic: true));
        },
        verificationFailed: (e) => _requestFailed(generation, e.code,
            _friendlyFirebaseError(e)),
        codeSent: (id, resendToken) {
          _acceptVerificationId(generation, id, token: resendToken,
              fromCodeSent: true);
        },
        codeAutoRetrievalTimeout: (id) {
          _acceptVerificationId(generation, id);
        },
      );
    } on FirebaseAuthException catch (e) {
      _requestFailed(generation, e.code, _friendlyFirebaseError(e));
    } catch (_) {
      _requestFailed(generation, 'unexpected',
          'Unable to request OTP. Check your connection and try later.');
    }
  }

  Future<void> _verifyOTP() async {
    if (_signInInProgress || _loginCompleted || _isLoading || !mounted) return;
    final otp = _otpController.text.trim();
    if (_verificationId.isEmpty) {
      _showError('Please request OTP again.');
      return;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(otp)) {
      _showError('Please enter the full 6-digit OTP.');
      return;
    }
    FocusScope.of(context).unfocus();
    final credential = PhoneAuthProvider.credential(
      verificationId: _verificationId,
      smsCode: otp,
    );
    await _signInWithCredential(credential);
  }

  Future<void> _signInWithCredential(PhoneAuthCredential credential,
      {bool automatic = false}) async {
    if (_signInInProgress || _loginCompleted || !mounted) return;
    _signInInProgress = true;
    _slowVerification = false;
    _showRecovery = false;
    _stopRequestWait();
    setState(() {
      _isLoading = true;
      _isSendingOtp = false;
      _isVerifyingOtp = true;
      _loadingTitle = 'Verifying OTP...';
      _loadingSubtitle = 'Please wait. This may take a few seconds.';
    });
    _verificationWatchdog?.cancel();
    _verificationWatchdog = Timer(const Duration(seconds: 30), () {
      if (!mounted || !_signInInProgress || _loginCompleted) return;
      _logOtpFailure('sign-in', 'slow-response');
      setState(() {
        _slowVerification = true;
        _loadingSubtitle = 'Verification is taking longer than usual. Please check your connection. Do not request another OTP yet.';
      });
    });
    try {
      final userCredential = await _auth.signInWithCredential(credential);
      if (!mounted) return;
      if (userCredential.user == null) {
        _showError('Login failed. Please try again.');
        return;
      }
      _loginCompleted = true;
      ++_requestGeneration;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const StartupGate(afterLogin: true)),
        (route) => false,
      );
    } on FirebaseAuthException catch (e) {
      _logOtpFailure(automatic ? 'automatic-sign-in' : 'manual-sign-in', e.code);
      if (mounted) _showError(automatic ? 'Automatic verification failed. Enter your OTP when available.' : _friendlyFirebaseError(e));
    } catch (_) {
      _logOtpFailure('sign-in', 'unexpected');
      if (mounted) _showError('Login failed. Please try again.');
    } finally {
      _verificationWatchdog?.cancel();
      _signInInProgress = false;
      if (mounted && !_loginCompleted) {
        if (automatic && _awaitingOtpCallback) {
          setState(() {
            _isLoading = true;
            _isSendingOtp = true;
            _isVerifyingOtp = false;
            _otpRequestLocked = true;
            _loadingTitle = 'Waiting for OTP...';
            _loadingSubtitle = 'Please wait for your verification code.';
          });
          _armRequestWatchdog(_requestGeneration);
        } else {
          _resetLoadingStates();
        }
      }
    }
  }

  void _showError(String msg) {
    if (!mounted) return;

    setState(() => _statusMessage = msg);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.black87,
        content: Text(
          msg,
          style: const TextStyle(
            color: Colors.white,
          ),
        ),
      ),
    );
  }

  void _invalidatePendingPhoneRequest() {
    if (_otpSent || _isLoading || _signInInProgress) return;
    ++_requestGeneration;
    _awaitingOtpCallback = false;
    _stopRequestWait();
  }

  void _changeNumber() {
    if (!mounted || _isLoading || _signInInProgress) return;
    ++_requestGeneration;
    _awaitingOtpCallback = false;
    _verificationGeneration = null;
    _stopRequestWait();

    setState(() {
      _otpSent = false;
      _autoSubmitted = false;
      _statusMessage = null;

      _otpController.clear();

      _verificationId = "";
      _resendToken = null;

      _otpRequestLocked = false;

      _isLoading = false;
      _isSendingOtp = false;
      _isVerifyingOtp = false;
    });

    // Existing cooldown is intentionally preserved.
    _startTimer();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: (!_isLoading && !_signInInProgress) || _showRecovery,
      child: Scaffold(
      backgroundColor: _brandYellow,
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 40),

                          const Text(
                            "Let's sign you in.",
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                              letterSpacing: -0.5,
                            ),
                          ),

                          const SizedBox(height: 10),

                          const Text(
                            "Welcome to FASTever.\nContinue with your phone number.",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: Colors.black87,
                              height: 1.3,
                            ),
                          ),

                          const SizedBox(height: 45),

                          if (_otpSent)
                            _buildOtpInput()
                          else
                            _buildPhoneInput(),
                          if (_statusMessage != null) ...[
                            const SizedBox(height: 12),
                            Text(_statusMessage!, style: const TextStyle(fontWeight: FontWeight.w600)),
                          ],
                          if (_attemptedOtp && _secondsRemaining == 0) _buildSupportLink(),
                        ],
                      ),
                    ),
                  ),

                  _buildFooter(),
                ],
              ),
            ),
          ),

          if (_isLoading && !_showRecovery) _buildLoadingOverlay(),
          if (_isLoading && _showRecovery) Positioned.fill(child: Material(color: _brandYellow, child: SafeArea(child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const CircularProgressIndicator(color: Colors.black), const SizedBox(height: 20), const Text("Verification is still running. Please do not request another OTP."), _buildSupportLink(), TextButton(onPressed: () => setState(() => _showRecovery = false), child: const Text("Continue waiting"))])))))),
        ],
      ),
      ),
    );
  }

  Widget _buildSupportLink() => Center(child: TextButton.icon(
    onPressed: () => showLoginSupport(context),
    icon: const Icon(Icons.support_agent, color: Colors.black),
    label: const Text("Didn't receive OTP? Get help", style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
  ));

  Widget _buildLoadingOverlay() {
    return Positioned.fill(child: Stack(children: [
      Positioned.fill(child: AbsorbPointer(child: FoodOrbitLoader(
        title: _loadingTitle,
        message: _slowRequest ? 'Taking longer than usual. Check your internet connection.' : _loadingSubtitle,
        icon: Icons.lock_outline_rounded,
      ))),
      if (_attemptedOtp && _secondsRemaining == 0)
        Positioned(left: 16, right: 16, bottom: 0, child: SafeArea(child: Material(
          color: _brandYellow, borderRadius: BorderRadius.circular(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _buildSupportLink(),
            if (_slowVerification) TextButton(onPressed: () => setState(() => _showRecovery = true), child: const Text('Show recovery options')),
          ]),
        ))),
    ]));
  }

  Widget _buildPhoneInput() {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Phone Number",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: Colors.black,
            ),
          ),

          const SizedBox(height: 8),

          TextField(
            controller: _phoneController,
            onSubmitted: (_) => _sendOTP(),
            onChanged: (_) => _invalidatePendingPhoneRequest(),
            keyboardType: TextInputType.phone,
            autofillHints: const [
              AutofillHints.telephoneNumber,
            ],
            maxLength: 14,
            enabled: !_isSendingOtp && !_isLoading && !_otpSent,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(14),
            ],
            style: const TextStyle(
              fontSize: 18,
              letterSpacing: 1.0,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
            decoration: InputDecoration(
              prefixIcon: SizedBox(
                width: 76,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: TextField(
                    controller: _countryController,
                    onChanged: (_) => _invalidatePendingPhoneRequest(),
                    enabled: !_isLoading && !_otpSent,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    decoration: const InputDecoration(
                      prefixText: '+',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
              ),
              hintText: "Enter phone number",
              hintStyle: const TextStyle(
                color: Colors.black38,
                fontWeight: FontWeight.normal,
              ),
              counterText: "",
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Colors.black12,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Colors.black,
                  width: 2,
                ),
              ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),

          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            height: 55,
            child: ElevatedButton(
              onPressed: (
                _isSendingOtp ||
                _otpRequestLocked ||
                _isLoading ||
                !_cooldownReady ||
                _remainingCooldownSeconds > 0
              )
                  ? null
                  : _sendOTP,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: _brandYellow,
                disabledBackgroundColor: Colors.black45,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: _isSendingOtp
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        color: _brandYellow,
                        strokeWidth: 2.5,
                      ),
                    )
                  : Text(
                      _remainingCooldownSeconds > 0
                          ? 'Wait $_countdownText'
                          : 'Get OTP',
                      style: const TextStyle(
                        fontSize: 18,
                        color: _brandYellow,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),

          if (_remainingCooldownSeconds > 0) ...[
            const SizedBox(height: 12),

            Center(
              child: Text(
                'Please wait $_countdownText before requesting another OTP.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.black87,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOtpInput() {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment:
                MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "Enter OTP",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: Colors.black,
                ),
              ),

              TextButton(
                onPressed: _isLoading
                    ? null
                    : _changeNumber,
                child: const Text(
                  "Change Number",
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),
          Text('Code requested for +${_countryController.text} ******${_phoneController.text.length >= 4 ? _phoneController.text.substring(_phoneController.text.length - 4) : ""}', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          TextField(
            controller: _otpController,
            onChanged: (value) {
              if (value.length != 6) { _autoSubmitted = false; return; }
              if (!_autoSubmitted && !_isLoading && _verificationId.isNotEmpty) {
                _autoSubmitted = true;
                unawaited(_verifyOTP());
              }
            },
            onSubmitted: (_) => _verifyOTP(),
            keyboardType: TextInputType.number,
            autofillHints: const [
              AutofillHints.oneTimeCode,
            ],
            maxLength: 6,
            enabled: !_isVerifyingOtp && !_isLoading,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              letterSpacing: 6.0,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
            decoration: InputDecoration(
              hintText: "- - - - - -",
              hintStyle: const TextStyle(
                color: Colors.black38,
                letterSpacing: 6.0,
              ),
              counterText: "",
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Colors.black12,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(
                  color: Colors.black,
                  width: 2,
                ),
              ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),

          const SizedBox(height: 15),

          Center(
            child: (_canResend && _cooldownReady)
                ? TextButton(
                    onPressed: (
                      _isSendingOtp ||
                      _otpRequestLocked ||
                      _isLoading
                    )
                        ? null
                        : _sendOTP,
                    child: const Text(
                      "Resend OTP",
                      style: TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Text(
                        "Resend OTP in $_countdownText",
                        style: const TextStyle(
                          color: Colors.black87,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 5),

                      const Text(
                        "You can request a new OTP when the timer reaches zero.",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
          ),

          const SizedBox(height: 15),

          SizedBox(
            width: double.infinity,
            height: 55,
            child: ElevatedButton(
              onPressed: (
                _isVerifyingOtp || _isLoading
              )
                  ? null
                  : _verifyOTP,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: _brandYellow,
                disabledBackgroundColor: Colors.black45,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: _isVerifyingOtp
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        color: _brandYellow,
                        strokeWidth: 2.5,
                      ),
                    )
                  : const Text(
                      "Verify & Login",
                      style: TextStyle(
                        fontSize: 18,
                        color: _brandYellow,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          children: [
            const Text(
              "By continuing, you agree to our",
              style: TextStyle(
                fontSize: 11,
                color: Colors.black87,
                fontWeight: FontWeight.w600,
              ),
            ),

            const SizedBox(height: 4),

            Wrap(
              alignment: WrapAlignment.center,
              children: [
                _link("Terms", _termsUrl),

                const Text(
                  "  |  ",
                  style: TextStyle(
                    color: Colors.black54,
                    fontSize: 11,
                  ),
                ),

                _link("Privacy", _privacyUrl),

                const Text(
                  "  |  ",
                  style: TextStyle(
                    color: Colors.black54,
                    fontSize: 11,
                  ),
                ),

                _link("Shipping", _shippingUrl),
              ],
            ),

            const SizedBox(height: 4),

            _link(
              "Refund & Cancellation Policy",
              _refundUrl,
            ),
          ],
        ),
      ),
    );
  }

  Widget _link(String label, String url) {
    return GestureDetector(
      onTap: () => _launchURL(url),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          decoration: TextDecoration.underline,
          color: Colors.black,
        ),
      ),
    );
  }
}
