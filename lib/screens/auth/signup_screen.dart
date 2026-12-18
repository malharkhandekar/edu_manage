import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/auth_service.dart';
import '../../services/portal_identity.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _coachingController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final AuthService _authService = AuthService();

  bool _loading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;

  late AnimationController _fadeController;
  late AnimationController _slideController;
  late AnimationController _orb1Controller;
  late AnimationController _orb2Controller;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;
  late Animation<Offset> _orb1Anim;
  late Animation<Offset> _orb2Anim;

  // Progress step (0 = personal, 1 = account)
  int _step = 0;

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900));
    _slideController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 800));
    _orb1Controller = AnimationController(
        vsync: this, duration: const Duration(seconds: 7))
      ..repeat(reverse: true);
    _orb2Controller = AnimationController(
        vsync: this, duration: const Duration(seconds: 9))
      ..repeat(reverse: true);

    _fadeAnim =
        CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
        begin: const Offset(0, 0.12), end: Offset.zero)
        .animate(CurvedAnimation(
        parent: _slideController, curve: Curves.easeOutCubic));
    _orb1Anim = Tween<Offset>(
        begin: Offset.zero, end: const Offset(0.09, 0.14))
        .animate(CurvedAnimation(
        parent: _orb1Controller, curve: Curves.easeInOut));
    _orb2Anim = Tween<Offset>(
        begin: Offset.zero, end: const Offset(-0.07, -0.11))
        .animate(CurvedAnimation(
        parent: _orb2Controller, curve: Curves.easeInOut));

    _fadeController.forward();
    _slideController.forward();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _coachingController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _fadeController.dispose();
    _slideController.dispose();
    _orb1Controller.dispose();
    _orb2Controller.dispose();
    super.dispose();
  }

  Future<void> _signUp() async {
    if (!_formKey.currentState!.validate()) return;
    HapticFeedback.lightImpact();
    setState(() => _loading = true);

    final result = await _authService.signUp(
      email: _emailController.text.trim(),
      password: _passwordController.text,
      name: _nameController.text.trim(),
      coachingName: _coachingController.text.trim(),
      phone: _phoneController.text.trim(),
    );

    if (!mounted) return;
    setState(() => _loading = false);

    if (result['success']) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.check_circle_outline_rounded,
                  color: Colors.white, size: 18),
              SizedBox(width: 10),
              Text("Account created successfully! 🎉",
                  style: TextStyle(color: Colors.white)),
            ],
          ),
          backgroundColor: const Color(0xFF00C896),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)),
        ),
      );
      // The root AuthWrapper chooses the authenticated route.
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.error_outline_rounded,
                  color: Colors.white, size: 18),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(result['message'] ?? 'Signup failed',
                      style: const TextStyle(color: Colors.white))),
            ],
          ),
          backgroundColor: const Color(0xFFFF6B6B),
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A14),
      body: Stack(
        children: [
          // ── Orb 1 ─────────────────────────────────────
          AnimatedBuilder(
            animation: _orb1Anim,
            builder: (_, __) => Positioned(
              top: -60 + (_orb1Anim.value.dy * size.height * 0.28),
              right: -80 + (_orb1Anim.value.dx * size.width * 0.28),
              child: Container(
                width: 320,
                height: 320,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF6C63FF).withOpacity(0.3),
                      const Color(0xFF6C63FF).withOpacity(0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Orb 2 ─────────────────────────────────────
          AnimatedBuilder(
            animation: _orb2Anim,
            builder: (_, __) => Positioned(
              bottom: -80 + (_orb2Anim.value.dy * size.height * 0.22),
              left: -60 + (_orb2Anim.value.dx * size.width * 0.22),
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF00C896).withOpacity(0.2),
                      const Color(0xFF00C896).withOpacity(0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Dot grid ──────────────────────────────────
          Positioned.fill(
            child: CustomPaint(painter: _DotGridPainter()),
          ),

          // ── Content ───────────────────────────────────
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: SlideTransition(
                position: _slideAnim,
                child: Column(
                  children: [
                    // Back button
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      child: Row(
                        children: [
                          GestureDetector(
                            onTap: () => Navigator.pop(context),
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color:
                                const Color(0xFF1C1C2E).withOpacity(0.8),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: Colors.white.withOpacity(0.08)),
                              ),
                              child: const Icon(
                                  Icons.arrow_back_ios_new_rounded,
                                  color: Colors.white70,
                                  size: 16),
                            ),
                          ),
                        ],
                      ),
                    ),

                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 8),
                        child: ConstrainedBox(
                          constraints:
                          const BoxConstraints(maxWidth: 420),
                          child: Column(
                            children: [
                              // Logo
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF6C63FF),
                                      Color(0xFF9B8FFF)
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF6C63FF)
                                          .withOpacity(0.5),
                                      blurRadius: 24,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: const Icon(Icons.school_rounded,
                                    color: Colors.white, size: 30),
                              ),

                              const SizedBox(height: 16),

                              const Text(
                                "Create Account",
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.6,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "Register your coaching centre",
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.4),
                                  fontSize: 13,
                                ),
                              ),

                              const SizedBox(height: 24),

                              // ── Step indicator ────────
                              _buildStepIndicator(),

                              const SizedBox(height: 24),

                              // ── Glass card ────────────
                              Container(
                                padding: const EdgeInsets.all(24),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1C1C2E)
                                      .withOpacity(0.85),
                                  borderRadius:
                                  BorderRadius.circular(28),
                                  border: Border.all(
                                    color: const Color(0xFF6C63FF)
                                        .withOpacity(0.18),
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.4),
                                      blurRadius: 40,
                                      offset: const Offset(0, 16),
                                    ),
                                  ],
                                ),
                                child: Form(
                                  key: _formKey,
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    children: [
                                      // Step title
                                      Text(
                                        _step == 0
                                            ? "Personal Info"
                                            : "Account Details",
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.4,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _step == 0
                                            ? "Tell us about your coaching"
                                            : "Set up your login credentials",
                                        style: TextStyle(
                                          color: Colors.white
                                              .withOpacity(0.4),
                                          fontSize: 13,
                                        ),
                                      ),

                                      const SizedBox(height: 24),

                                      // Step 0 fields
                                      if (_step == 0) ...[
                                        _buildLabel("Full Name"),
                                        const SizedBox(height: 8),
                                        _buildField(
                                          controller: _nameController,
                                          hint: "Your full name",
                                          icon: Icons.person_outline_rounded,
                                          validator: (v) =>
                                          (v == null ||
                                              v.trim().isEmpty)
                                              ? 'Name is required'
                                              : null,
                                        ),
                                        const SizedBox(height: 18),
                                        _buildLabel("Coaching Name"),
                                        const SizedBox(height: 8),
                                        _buildField(
                                          controller:
                                          _coachingController,
                                          hint: "e.g. Bright Future Classes",
                                          icon: Icons.school_outlined,
                                          validator: (v) =>
                                          (v == null ||
                                              v.trim().isEmpty)
                                              ? 'Coaching name is required'
                                              : null,
                                        ),
                                        const SizedBox(height: 18),
                                        _buildLabel("Phone Number"),
                                        const SizedBox(height: 8),
                                        _buildField(
                                          controller: _phoneController,
                                          hint: "10-digit mobile number",
                                          icon: Icons.phone_outlined,
                                          keyboardType:
                                          TextInputType.phone,
                                          validator: (v) {
                                            if (v == null ||
                                                v.trim().isEmpty) {
                                              return 'Phone is required';
                                            }
                                            if (!RegExp(r'^\d{10}$')
                                                .hasMatch(v.trim())) {
                                              return 'Enter a valid 10-digit number';
                                            }
                                            return null;
                                          },
                                        ),

                                        const SizedBox(height: 28),

                                        // Next button
                                        _buildPrimaryButton(
                                          label: "Next →",
                                          loading: false,
                                          onTap: () {
                                            // Validate step 0 fields only
                                            final nameOk = _nameController
                                                .text
                                                .trim()
                                                .isNotEmpty;
                                            final coachOk =
                                                _coachingController
                                                    .text
                                                    .trim()
                                                    .isNotEmpty;
                                            final phoneOk = RegExp(
                                                r'^\d{10}$')
                                                .hasMatch(_phoneController
                                                .text
                                                .trim());
                                            if (!nameOk ||
                                                !coachOk ||
                                                !phoneOk) {
                                              _formKey.currentState!
                                                  .validate();
                                              return;
                                            }
                                            HapticFeedback.lightImpact();
                                            setState(() => _step = 1);
                                          },
                                        ),
                                      ],

                                      // Step 1 fields
                                      if (_step == 1) ...[
                                        _buildLabel("Email"),
                                        const SizedBox(height: 8),
                                        _buildField(
                                          controller: _emailController,
                                          hint: "you@example.com",
                                          icon: Icons.email_outlined,
                                          keyboardType:
                                          TextInputType.emailAddress,
                                          validator: (v) {
                                            if (v == null ||
                                                v.trim().isEmpty) {
                                              return 'Email is required';
                                            }
                                            if (PortalIdentity.isManagedEmail(v)) {
                                              return 'Use your own email for an owner account';
                                            }
                                            if (!RegExp(
                                                r'^[\w-.]+@([\w-]+\.)+[\w]{2,4}')
                                                .hasMatch(v.trim())) {
                                              return 'Enter a valid email';
                                            }
                                            return null;
                                          },
                                        ),

                                        const SizedBox(height: 18),

                                        _buildLabel("Password"),
                                        const SizedBox(height: 8),
                                        _buildField(
                                          controller:
                                          _passwordController,
                                          hint: "Min. 6 characters",
                                          icon: Icons.lock_outline_rounded,
                                          obscure: _obscurePassword,
                                          suffixIcon: IconButton(
                                            icon: Icon(
                                              _obscurePassword
                                                  ? Icons
                                                  .visibility_off_outlined
                                                  : Icons
                                                  .visibility_outlined,
                                              color: Colors.white38,
                                              size: 20,
                                            ),
                                            onPressed: () => setState(
                                                    () => _obscurePassword =
                                                !_obscurePassword),
                                          ),
                                          validator: (v) {
                                            if (v == null ||
                                                v.isEmpty) {
                                              return 'Password is required';
                                            }
                                            if (v.length < 6) {
                                              return 'At least 6 characters';
                                            }
                                            return null;
                                          },
                                        ),

                                        const SizedBox(height: 18),

                                        _buildLabel("Confirm Password"),
                                        const SizedBox(height: 8),
                                        _buildField(
                                          controller:
                                          _confirmPasswordController,
                                          hint: "Re-enter password",
                                          icon: Icons.lock_outline_rounded,
                                          obscure: _obscureConfirm,
                                          suffixIcon: IconButton(
                                            icon: Icon(
                                              _obscureConfirm
                                                  ? Icons
                                                  .visibility_off_outlined
                                                  : Icons
                                                  .visibility_outlined,
                                              color: Colors.white38,
                                              size: 20,
                                            ),
                                            onPressed: () => setState(
                                                    () => _obscureConfirm =
                                                !_obscureConfirm),
                                          ),
                                          validator: (v) {
                                            if (v == null ||
                                                v.isEmpty) {
                                              return 'Please confirm your password';
                                            }
                                            if (v !=
                                                _passwordController
                                                    .text) {
                                              return 'Passwords do not match';
                                            }
                                            return null;
                                          },
                                        ),

                                        const SizedBox(height: 28),

                                        // Submit button
                                        _buildPrimaryButton(
                                          label: "Create Account",
                                          loading: _loading,
                                          onTap: _signUp,
                                        ),

                                        const SizedBox(height: 16),

                                        // Back to step 0
                                        Center(
                                          child: GestureDetector(
                                            onTap: () => setState(
                                                    () => _step = 0),
                                            child: Text(
                                              "← Back",
                                              style: TextStyle(
                                                color: Colors.white
                                                    .withOpacity(0.4),
                                                fontSize: 13,
                                                fontWeight:
                                                FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),

                              const SizedBox(height: 20),

                              // Login link
                              Row(
                                mainAxisAlignment:
                                MainAxisAlignment.center,
                                children: [
                                  Text(
                                    "Already have an account? ",
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.4),
                                      fontSize: 13,
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () => Navigator.pop(context),
                                    child: const Text(
                                      "Sign In",
                                      style: TextStyle(
                                        color: Color(0xFF9B8FFF),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 24),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Step indicator ────────────────────────────────────────
  Widget _buildStepIndicator() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(2, (i) {
        final active = i == _step;
        final done = i < _step;
        return Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
              width: active ? 32 : 10,
              height: 10,
              decoration: BoxDecoration(
                color: done
                    ? const Color(0xFF00C896)
                    : active
                    ? const Color(0xFF6C63FF)
                    : Colors.white.withOpacity(0.15),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
            if (i < 1) const SizedBox(width: 8),
          ],
        );
      }),
    );
  }

  // ── Label ─────────────────────────────────────────────────
  Widget _buildLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        color: Colors.white.withOpacity(0.65),
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
    );
  }

  // ── Text field ────────────────────────────────────────────
  Widget _buildField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? suffixIcon,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      style: const TextStyle(
          color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
      cursorColor: const Color(0xFF6C63FF),
      validator: validator,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle:
        TextStyle(color: Colors.white.withOpacity(0.25), fontSize: 14),
        prefixIcon: Icon(icon, color: const Color(0xFF6C63FF), size: 20),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: const Color(0xFF0F0F1A).withOpacity(0.6),
        contentPadding:
        const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
          BorderSide(color: Colors.white.withOpacity(0.08), width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
          const BorderSide(color: Color(0xFF6C63FF), width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
          const BorderSide(color: Color(0xFFFF6B6B), width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide:
          const BorderSide(color: Color(0xFFFF6B6B), width: 1.5),
        ),
        errorStyle:
        const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12),
      ),
    );
  }

  // ── Primary button ────────────────────────────────────────
  Widget _buildPrimaryButton({
    required String label,
    required bool loading,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: loading ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        height: 54,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: loading
                ? [
              const Color(0xFF6C63FF).withOpacity(0.5),
              const Color(0xFF9B8FFF).withOpacity(0.5)
            ]
                : [
              const Color(0xFF6C63FF),
              const Color(0xFF9B8FFF),
            ],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: loading
              ? []
              : [
            BoxShadow(
              color: const Color(0xFF6C63FF).withOpacity(0.45),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Center(
          child: loading
              ? const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
                color: Colors.white, strokeWidth: 2.5),
          )
              : Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Dot grid background painter ───────────────────────────────
class _DotGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(0.035)
      ..strokeCap = StrokeCap.round;
    const spacing = 28.0;
    for (double x = 0; x < size.width; x += spacing) {
      for (double y = 0; y < size.height; y += spacing) {
        canvas.drawCircle(Offset(x, y), 1.2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGridPainter old) => false;
}