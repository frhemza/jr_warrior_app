import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'firebase_options.dart';
import 'screens/coach/coach_navigation_screen.dart';
import 'screens/login_screen.dart';
import 'screens/parent/parent_navigation_screen.dart';
import 'screens/splash_screen.dart';
import 'utils/fcm_service.dart';
import 'utils/firestore_live.dart';
import 'utils/paint_splash_transition.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

// Global variable to hold an incoming invite code from web deep links
String? globalInviteCode;

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Capture web invite code from URL parameters upon startup
  if (kIsWeb) {
    final uri = Uri.base;
    if (uri.queryParameters.containsKey('invite')) {
      globalInviteCode = uri.queryParameters['invite'];
    }
  }

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  runApp(const JrWarriorApp());
}

Future<void> saveParentFcmToken(String userId) async {
  await FcmService.registerDeviceToken();
}

class JrWarriorApp extends StatelessWidget {
  const JrWarriorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Jr. Warrior',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: kWarmCream,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PaintSplashPageTransitionsBuilder(),
            TargetPlatform.iOS: PaintSplashPageTransitionsBuilder(),
            TargetPlatform.windows: PaintSplashPageTransitionsBuilder(),
            TargetPlatform.macOS: PaintSplashPageTransitionsBuilder(),
            TargetPlatform.linux: PaintSplashPageTransitionsBuilder(),
          },
        ),
        colorScheme: const ColorScheme.light(
          primary: kDeepOlive,
          onPrimary: kWarmCream,
          secondary: kTerracotta,
          onSecondary: kWarmCream,
          surface: kWarmCream,
          onSurface: kDeepOlive,
          error: Color(0xFF8C2F1B),
          onError: kWarmCream,
        ),
        fontFamily: GoogleFonts.sourceSans3().fontFamily,
        appBarTheme: AppBarTheme(
          backgroundColor: kWarmCream,
          foregroundColor: kDeepOlive,
          elevation: 0,
          centerTitle: true,
          titleTextStyle: GoogleFonts.sourceSans3(
            color: kDeepOlive,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      home: const SplashScreen(
        nextScreen: AuthWrapper(),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  late final Stream<User?> _authStream = FirebaseAuth.instance.authStateChanges();
  String? _fcmUid;
  String? _cachedUserUid;
  Stream<DocumentSnapshot>? _userDocStream;

  void _ensureFcmToken(String uid) {
    if (_fcmUid == uid) return;
    _fcmUid = uid;
    saveParentFcmToken(uid);
  }

  Stream<DocumentSnapshot> _getUserDocStream(String uid) {
    if (_cachedUserUid != uid || _userDocStream == null) {
      _cachedUserUid = uid;
      _userDocStream = FirestoreLive.doc('users/$uid');
    }
    return _userDocStream!;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authStream,
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const PaintSplashSwitcher(
            child: _BrandedLoadingScaffold(key: ValueKey('auth_loading')),
          );
        }

        final user = authSnapshot.data;
        if (user == null) {
          _fcmUid = null;
          _cachedUserUid = null;
          _userDocStream = null;
          return const PaintSplashSwitcher(
            child: LoginScreen(key: ValueKey('login_screen')),
          );
        }

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _ensureFcmToken(user.uid);
        });

        return StreamBuilder<DocumentSnapshot>(
          stream: _getUserDocStream(user.uid),
          builder: (context, docSnapshot) {
            final Widget activeScreen;

            if (docSnapshot.connectionState == ConnectionState.waiting) {
              activeScreen = const _BrandedLoadingScaffold(
                key: ValueKey('role_loading'),
              );
            } else {
              final data = docSnapshot.hasData && docSnapshot.data!.exists
                  ? docSnapshot.data!.data() as Map<String, dynamic>?
                  : null;
              final role =
                  (data?['role'] ?? '').toString().toLowerCase().trim();

              activeScreen = role == 'coach'
                  ? const CoachNavigationScreen(key: ValueKey('coach_nav'))
                  : const ParentNavigationScreen(key: ValueKey('parent_nav'));
            }

            return PaintSplashSwitcher(child: activeScreen);
          },
        );
      },
    );
  }
}

class _BrandedLoadingScaffold extends StatelessWidget {
  const _BrandedLoadingScaffold({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kWarmCream,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ClipOval(
                child: Image.asset(
                  'web/icons/Icon-512.png',
                  width: 96,
                  height: 96,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    color: kDeepOlive,
                    child: const Icon(
                      Icons.shield_rounded,
                      color: kWarmCream,
                      size: 46,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Jr. Warrior',
              style: GoogleFonts.sourceSans3(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
                letterSpacing: 0.3,
              ),
            ),
            const SizedBox(height: 24),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: kTerracotta,
              ),
            ),
          ],
        ),
      ),
    );
  }
}