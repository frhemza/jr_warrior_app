import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/fcm_service.dart';

enum UserRole { coach, parent }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _fullNameController = TextEditingController();
  final _phoneController = TextEditingController();

  UserRole _role = UserRole.parent;
  bool _isCreateAccount = false;
  bool _isLoading = false;
  bool _obscurePassword = true;

  // Branch selection state
  String? _selectedBranch;
  final List<String> _branches = [
    'Tipu Sultan',
    'FPS Muhammad Ali Society',
    'FPS Defense Campus',
  ];

  @override
  void initState() {
    super.initState();
    _detectRoleFromUrl();
  }

  void _detectRoleFromUrl() {
    final rawUrl = Uri.base.toString().toLowerCase();
    final uri = Uri.base;

    // Also parse fragment as a URI in case Flutter web hash routing puts query params after '#'
    final fragmentUri = uri.fragment.isNotEmpty ? Uri.tryParse(uri.fragment) : null;

    final isCoachLink = uri.queryParameters['role']?.toLowerCase() == 'coach' ||
        fragmentUri?.queryParameters['role']?.toLowerCase() == 'coach' ||
        rawUrl.contains('role=coach') ||
        uri.path.toLowerCase().contains('coach');

    final isSignupLink = uri.queryParameters['mode']?.toLowerCase() == 'signup' ||
        uri.queryParameters['signup']?.toLowerCase() == 'true' ||
        fragmentUri?.queryParameters['mode']?.toLowerCase() == 'signup' ||
        rawUrl.contains('mode=signup') ||
        uri.path.toLowerCase().contains('register');

    if (isCoachLink) {
      _role = UserRole.coach;
      _isCreateAccount = true;
    } else if (isSignupLink) {
      _role = UserRole.parent;
      _isCreateAccount = true;
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _fullNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String _formatPhoneNumber(String input) {
    String clean = input.replaceAll(RegExp(r'[^\d+]'), '');
    if (clean.startsWith('0')) {
      clean = '+92${clean.substring(1)}';
    } else if (!clean.startsWith('+')) {
      clean = '+$clean';
    }
    return clean;
  }

  String _messageForAuthError(FirebaseAuthException error) {
    switch (error.code) {
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'user-not-found':
        return 'No account found for that email.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password.';
      case 'email-already-in-use':
        return 'An account already exists for that email.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait and try again.';
      default:
        return error.message ?? 'Something went wrong. Please try again.';
    }
  }

  Future<void> _requestInviteOnWhatsApp() async {
    const phoneNumber = "923312277735";
    final message = Uri.encodeComponent(
      "Assalam-o-Alaikum Sir Suhaib, I am a parent at Jr. Warrior and would like to request an invite link to create my account on the app.",
    );
    final whatsappUrl = Uri.parse("https://wa.me/$phoneNumber?text=$message");

    try {
      if (await canLaunchUrl(whatsappUrl)) {
        await launchUrl(whatsappUrl, mode: LaunchMode.externalApplication);
      } else {
        _showError('Could not open WhatsApp. Please contact your coach directly.');
      }
    } catch (_) {
      _showError('Could not open WhatsApp.');
    }
  }

  void _showForgotPasswordDialog() {
    final emailResetController = TextEditingController(text: _emailController.text.trim());

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Reset Password',
          style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter your registered email address to receive a password reset link.',
              style: GoogleFonts.sourceSans3(fontSize: 14),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: emailResetController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email Address',
                hintText: 'name@example.com',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final email = emailResetController.text.trim();
              if (email.isNotEmpty) {
                try {
                  await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
                  if (mounted) {
                    Navigator.pop(dialogContext);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Password reset link sent to $email'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    _showError('Error sending reset link: $e');
                  }
                }
              }
            },
            child: const Text('Send Link'),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final rawPhone = _phoneController.text.trim();
    final formattedPhone = _formatPhoneNumber(rawPhone);

    try {
      if (_isCreateAccount) {
        final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        final user = credential.user;
        if (user == null) {
          throw FirebaseAuthException(
            code: 'user-not-created',
            message: 'Account was created but no user was returned.',
          );
        }

        final fullName = _fullNameController.text.trim();
        final roleString = _role == UserRole.coach ? 'coach' : 'parent';

        // Write Firestore user profile immediately so auth listeners read the exact role
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'role': roleString,
          'name': fullName,
          'fullName': fullName,
          'phone': formattedPhone,
          'parentPhone': formattedPhone,
          'email': email,
          'branch': _role == UserRole.coach ? null : _selectedBranch,
          'createdAt': FieldValue.serverTimestamp(),
        });

        await user.updateDisplayName(fullName);
      } else {
        await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );

        await FcmService.registerDeviceToken();
      }
    } on FirebaseAuthException catch (error) {
      _showError(_messageForAuthError(error));
    } on FirebaseException catch (error) {
      _showError(error.message ?? 'Unable to save your profile. Please try again.');
    } catch (e) {
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _toggleMode() {
    setState(() {
      _isCreateAccount = !_isCreateAccount;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isCoachMode = _role == UserRole.coach;

    final subtitle = _isCreateAccount
        ? (isCoachMode ? 'Create a Coach account' : 'Create your parent account')
        : 'Sign in to continue';
    final actionLabel = _isCreateAccount ? 'Create Account' : 'Sign In';

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Image.asset(
                      'assets/images/jr_w_logo.png',
                      height: 110,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Jr. Warrior',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.sourceSerif4(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 16,
                        color: colors.primary.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 32),
                    if (_isCreateAccount) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: isCoachMode
                              ? const Color(0xFFC85A32).withValues(alpha: 0.12)
                              : colors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isCoachMode
                                ? const Color(0xFFC85A32)
                                : colors.primary.withValues(alpha: 0.18),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isCoachMode ? Icons.sports : Icons.family_restroom,
                              color: isCoachMode ? const Color(0xFFC85A32) : colors.primary,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                isCoachMode
                                    ? 'Secret Coach Registration Active'
                                    : 'Parent Account Registration',
                                textAlign: TextAlign.left,
                                style: GoogleFonts.sourceSans3(
                                  fontWeight: FontWeight.bold,
                                  color: isCoachMode ? const Color(0xFFC85A32) : colors.primary,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _fullNameController,
                        enabled: !_isLoading,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        decoration: InputDecoration(
                          labelText: 'Full name',
                          prefixIcon: Icon(Icons.person_outline, color: colors.primary),
                        ),
                        validator: (value) {
                          if (!_isCreateAccount) return null;
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your full name';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _phoneController,
                        enabled: !_isLoading,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [AutofillHints.telephoneNumber],
                        decoration: InputDecoration(
                          labelText: 'Phone Number (e.g. 03001234567)',
                          prefixIcon: Icon(Icons.phone_outlined, color: colors.primary),
                        ),
                        validator: (value) {
                          if (!_isCreateAccount) return null;
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your phone number';
                          }
                          if (value.trim().length < 10) {
                            return 'Enter a valid phone number';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      // Show Branch Dropdown ONLY for parent registration
                      if (!isCoachMode) ...[
                        DropdownButtonFormField<String>(
                          value: _selectedBranch,
                          decoration: InputDecoration(
                            labelText: 'Branch',
                            prefixIcon: Icon(Icons.location_city_outlined, color: colors.primary),
                          ),
                          hint: const Text('Select your branch'),
                          items: _branches.map((String branch) {
                            return DropdownMenuItem<String>(
                              value: branch,
                              child: Text(branch),
                            );
                          }).toList(),
                          onChanged: _isLoading
                              ? null
                              : (String? newValue) {
                                  setState(() {
                                    _selectedBranch = newValue;
                                  });
                                },
                          validator: (value) {
                            if (!_isCreateAccount || isCoachMode) return null;
                            if (value == null || value.isEmpty) {
                              return 'Please select a branch';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),
                      ],
                    ],
                    TextFormField(
                      controller: _emailController,
                      enabled: !_isLoading,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.mail_outline, color: colors.primary),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter your email';
                        }
                        if (!value.contains('@')) {
                          return 'Enter a valid email';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      enabled: !_isLoading,
                      obscureText: _obscurePassword,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: Icon(Icons.lock_outline, color: colors.primary),
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              _obscurePassword = !_obscurePassword;
                            });
                          },
                          icon: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            color: colors.primary,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Enter your password';
                        }
                        if (value.length < 6) {
                          return 'Password must be at least 6 characters';
                        }
                        return null;
                      },
                    ),
                    if (!_isCreateAccount) ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _isLoading ? null : _showForgotPasswordDialog,
                          child: Text(
                            'Forgot Password?',
                            style: GoogleFonts.sourceSans3(
                              fontWeight: FontWeight.bold,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: _isLoading ? null : _submit,
                      child: _isLoading
                          ? SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.onPrimary,
                              ),
                            )
                          : Text(actionLabel),
                    ),
                    const SizedBox(height: 12),
                    if (_isCreateAccount)
                      TextButton(
                        onPressed: _isLoading ? null : _toggleMode,
                        child: const Text('Already have an account? Sign In'),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'New here? ',
                            style: GoogleFonts.sourceSans3(
                              color: colors.primary.withValues(alpha: 0.7),
                              fontSize: 14,
                            ),
                          ),
                          GestureDetector(
                            onTap: _isLoading ? null : _requestInviteOnWhatsApp,
                            child: Text(
                              'Ask your coach for an invite',
                              style: GoogleFonts.sourceSans3(
                                color: const Color(0xFFC85A32),
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}