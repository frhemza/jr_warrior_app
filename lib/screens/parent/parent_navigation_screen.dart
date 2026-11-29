import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../utils/fcm_service.dart';
import '../../utils/paint_splash_transition.dart';
import '../settings/account_settings_screen.dart'
    hide kDeepOlive, kTerracotta, kWarmCream;
import 'parent_dashboard_screen.dart';
import 'parent_faq_screen.dart' hide kDeepOlive, kTerracotta, kWarmCream;
import 'parent_fee_challans_screen.dart'
    hide kDeepOlive, kTerracotta, kWarmCream;

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class ParentNavigationScreen extends StatefulWidget {
  final int initialIndex;

  const ParentNavigationScreen({
    super.key,
    this.initialIndex = 0,
  });

  @override
  State<ParentNavigationScreen> createState() => _ParentNavigationScreenState();
}

class _ParentNavigationScreenState extends State<ParentNavigationScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GlobalKey _indexedStackKey = GlobalKey();

  StreamSubscription<RemoteMessage>? _fcmSubscription;
  late int _currentBottomNavIndex;

  // Separate Navigator keys for the 4 screen tabs (Home, Fee Status, FAQs, Account)
  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  late final List<Widget> _tabNavigators = [
    _buildTabNavigator(0, const ParentDashboardScreen()),
    _buildTabNavigator(1, const ParentFeeChallansScreen()),
    _buildTabNavigator(2, const ParentFaqScreen()),
    _buildTabNavigator(3, const AccountSettingsScreen()),
  ];

  @override
  void initState() {
    super.initState();
    _currentBottomNavIndex =
        (widget.initialIndex < 0 ||
                widget.initialIndex > 4 ||
                widget.initialIndex == 2)
            ? 0
            : widget.initialIndex;

    FcmService.registerDeviceToken();
    _setupForegroundPushListener();
  }

  @override
  void dispose() {
    _fcmSubscription?.cancel();
    super.dispose();
  }

  void _setupForegroundPushListener() {
    _fcmSubscription =
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final notification = message.notification;
      if (notification != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${notification.title ?? 'Jr. Warrior'}: ${notification.body ?? ''}',
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    });
  }

  int _navIndexToStackIndex(int navIndex) {
    if (navIndex == 0) return 0; // Home
    if (navIndex == 1) return 1; // Fee Status
    if (navIndex == 3) return 2; // FAQs
    return 3; // Account (navIndex == 4)
  }

  Widget _buildTabNavigator(int stackIndex, Widget rootScreen) {
    return Navigator(
      key: _navigatorKeys[stackIndex],
      onGenerateRoute: (settings) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => rootScreen,
        );
      },
    );
  }

  void _onNavTap(int index) {
    // Index 2 is the "Add Warrior" modal trigger — works on top of any active screen
    if (index == 2) {
      ParentDashboardScreen.showAddWarriorDialog(context);
      return;
    }

    final int targetStackIndex = _navIndexToStackIndex(index);

    // If tapping the already-active tab, pop any pushed sub-screens back to its root
    if (_currentBottomNavIndex == index) {
      _navigatorKeys[targetStackIndex]
          .currentState
          ?.popUntil((route) => route.isFirst);
      return;
    }

    setState(() {
      _currentBottomNavIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;
    final int activeStackIndex = _navIndexToStackIndex(_currentBottomNavIndex);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;

        final NavigatorState? currentTabNav =
            _navigatorKeys[activeStackIndex].currentState;

        if (currentTabNav != null && await currentTabNav.maybePop()) {
          return;
        }

        if (_currentBottomNavIndex != 0) {
          setState(() => _currentBottomNavIndex = 0);
        }
      },
      child: Scaffold(
        backgroundColor: kWarmCream,
        body: PaintSplashSwitcher(
          duration: const Duration(milliseconds: 950),
          child: KeyedSubtree(
            key: ValueKey<int>(activeStackIndex),
            child: IndexedStack(
              key: _indexedStackKey,
              index: activeStackIndex,
              children: _tabNavigators,
            ),
          ),
        ),
        bottomNavigationBar: StreamBuilder<QuerySnapshot>(
          stream: user == null
              ? const Stream.empty()
              : _firestore
                  .collection('fee_challans')
                  .where('parentId', isEqualTo: user.uid)
                  .snapshots(),
          builder: (context, snapshot) {
            int unpaidCount = 0;
            if (snapshot.hasData) {
              unpaidCount = snapshot.data!.docs.where((doc) {
                final data = doc.data() as Map<String, dynamic>;
                final status = (data['status'] ?? '').toString().toLowerCase();
                return status != 'paid';
              }).length;
            }

            return BottomNavigationBar(
              currentIndex: _currentBottomNavIndex,
              type: BottomNavigationBarType.fixed,
              backgroundColor: Colors.white,
              selectedItemColor: kTerracotta,
              unselectedItemColor: kDeepOlive.withOpacity(0.6),
              selectedLabelStyle: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                fontSize: 11,
              ),
              unselectedLabelStyle: GoogleFonts.sourceSans3(fontSize: 11),
              onTap: _onNavTap,
              items: [
                const BottomNavigationBarItem(
                  icon: Icon(Icons.home_outlined, color: kDeepOlive),
                  activeIcon: Icon(Icons.home, color: kTerracotta),
                  label: 'Home',
                ),
                BottomNavigationBarItem(
                  icon: _buildFeeBadgeIcon(
                    icon: Icons.receipt_long_outlined,
                    color: kDeepOlive,
                    unpaidCount: unpaidCount,
                  ),
                  activeIcon: _buildFeeBadgeIcon(
                    icon: Icons.receipt_long,
                    color: kTerracotta,
                    unpaidCount: unpaidCount,
                  ),
                  label: 'Fee Status',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.person_add_alt_1_outlined, color: kDeepOlive),
                  activeIcon: Icon(Icons.person_add_alt_1, color: kTerracotta),
                  label: 'Add Warrior',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.help_outline, color: kDeepOlive),
                  activeIcon: Icon(Icons.help, color: kTerracotta),
                  label: 'FAQs',
                ),
                const BottomNavigationBarItem(
                  icon: Icon(Icons.account_circle_outlined, color: kDeepOlive),
                  activeIcon: Icon(Icons.account_circle, color: kTerracotta),
                  label: 'Account',
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFeeBadgeIcon({
    required IconData icon,
    required Color color,
    required int unpaidCount,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, color: color),
        if (unpaidCount > 0)
          Positioned(
            right: -6,
            top: -4,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              constraints: const BoxConstraints(
                minWidth: 16,
                minHeight: 16,
              ),
              child: Text(
                '$unpaidCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}