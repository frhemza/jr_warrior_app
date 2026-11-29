import 'dart:async';
import 'dart:ui';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../utils/fcm_service.dart';
import '../../utils/firestore_live.dart';
import '../../utils/paint_splash_transition.dart';
import '../settings/account_settings_screen.dart';
import 'coach_archive_screen.dart';
import 'coach_dashboard_screen.dart';
import 'coach_fee_verification_screen.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

enum CoachPostAction {
  classMoment,
  parentingArticle,
  childDevNews,
  upcomingEvent,
  announcement,
}

class CoachNavigationScreen extends StatefulWidget {
  const CoachNavigationScreen({super.key});

  @override
  State<CoachNavigationScreen> createState() => _CoachNavigationScreenState();
}

class _CoachNavigationScreenState extends State<CoachNavigationScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GlobalKey _indexedStackKey = GlobalKey();
  StreamSubscription<RemoteMessage>? _fcmSubscription;
  int _currentIndex = 0;
  int _lastAcknowledgedFeeCount = 0;
  bool _isPostMenuOpen = false;
  late final AnimationController _postMenuController;
  final ValueNotifier<CoachPostAction?> _postActionNotifier =
      ValueNotifier<CoachPostAction?>(null);

  final List<GlobalKey<NavigatorState>> _navigatorKeys = List.generate(
    4,
    (_) => GlobalKey<NavigatorState>(),
  );

  late final List<Widget> _tabRoots = [
    CoachDashboardScreen(postActionNotifier: _postActionNotifier),
    const CoachFeeVerificationScreen(),
    const CoachArchiveScreen(),
    const AccountSettingsScreen(),
  ];

  late final List<Widget> _tabNavigators = List.generate(
    4,
    _buildTabNavigator,
  );

  @override
  void initState() {
    super.initState();
    _postMenuController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    FcmService.registerDeviceToken();
    _setupForegroundPushListener();
  }

  @override
  void dispose() {
    _fcmSubscription?.cancel();
    _postMenuController.dispose();
    _postActionNotifier.dispose();
    super.dispose();
  }

  void _togglePostMenu() {
    setState(() {
      _isPostMenuOpen = !_isPostMenuOpen;
      if (_isPostMenuOpen) {
        _postMenuController.forward();
      } else {
        _postMenuController.reverse();
      }
    });
  }

  void _handlePostOptionSelected(CoachPostAction action) {
    setState(() => _isPostMenuOpen = false);
    _postMenuController.reverse();

    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
    }

    _navigatorKeys[0].currentState?.popUntil((route) => route.isFirst);
    _postActionNotifier.value = null;
    _postActionNotifier.value = action;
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

  Widget _buildTabNavigator(int index) {
    return Navigator(
      key: _navigatorKeys[index],
      onGenerateRoute: (settings) {
        return MaterialPageRoute(
          settings: settings,
          builder: (_) => _tabRoots[index],
        );
      },
    );
  }

  Widget _buildNavBadgeIcon({
    required IconData icon,
    required Color color,
    required bool showBadge,
    required int count,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon, color: color),
        if (showBadge)
          Positioned(
            right: -6,
            top: -4,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(
                color: Colors.red,
                shape: BoxShape.circle,
              ),
              constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
              child: Text(
                '$count',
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

  Widget _buildNavSlot({
    required int index,
    required IconData outlinedIcon,
    required IconData filledIcon,
    required String label,
    required int currentFeeCount,
    bool showBadge = false,
    int badgeCount = 0,
  }) {
    final bool isSelected = _currentIndex == index;
    final Color iconColor =
        isSelected ? kTerracotta : kDeepOlive.withOpacity(0.7);
    final Color labelColor = isSelected ? kTerracotta : kDeepOlive;

    return Expanded(
      flex: 2,
      child: InkWell(
        onTap: () {
          if (_isPostMenuOpen) _togglePostMenu();
          if (index == _currentIndex) {
            _navigatorKeys[index]
                .currentState
                ?.popUntil((route) => route.isFirst);
            return;
          }
          setState(() {
            _currentIndex = index;
            if (index == 1) {
              _lastAcknowledgedFeeCount = currentFeeCount;
            }
          });
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildNavBadgeIcon(
              icon: isSelected ? filledIcon : outlinedIcon,
              color: iconColor,
              showBadge: showBadge,
              count: badgeCount,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.sourceSans3(
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 12,
                color: labelColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingPostButton() {
    return GestureDetector(
      onTap: _togglePostMenu,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: _isPostMenuOpen ? kDeepOlive : kTerracotta,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(
              color: (_isPostMenuOpen ? kDeepOlive : kTerracotta)
                  .withOpacity(0.35),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Center(
          child: AnimatedRotation(
            turns: _isPostMenuOpen ? 0.125 : 0.0,
            duration: const Duration(milliseconds: 220),
            child: const Icon(
              Icons.add_rounded,
              color: Colors.white,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPostBlurOverlay() {
    final options = [
      {
        'label': 'Class Moment & Highlight',
        'subtitle': 'Share training photos & session notes',
        'icon': Icons.photo_library_rounded,
        'color': kTerracotta,
        'action': CoachPostAction.classMoment,
      },
      {
        'label': 'Parenting Article',
        'subtitle': 'Bi-weekly Parenting a Warrior guide',
        'icon': Icons.menu_book_rounded,
        'color': kDeepOlive,
        'action': CoachPostAction.parentingArticle,
      },
      {
        'label': 'Child Dev Article & News',
        'subtitle': 'Editorial library & updates',
        'icon': Icons.article_rounded,
        'color': kTerracotta,
        'action': CoachPostAction.childDevNews,
      },
      {
        'label': 'Upcoming Event',
        'subtitle': 'Schedule a belt test, camp, or event',
        'icon': Icons.event_available_rounded,
        'color': kDeepOlive,
        'action': CoachPostAction.upcomingEvent,
      },
      {
        'label': 'Tribe Announcement',
        'subtitle': 'Broadcast a notice to parents',
        'icon': Icons.campaign_rounded,
        'color': kTerracotta,
        'action': CoachPostAction.announcement,
      },
    ];

    return Positioned.fill(
      child: GestureDetector(
        onTap: _togglePostMenu,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 220),
          builder: (context, value, child) {
            return BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 7 * value, sigmaY: 7 * value),
              child: Container(
                color: kDeepOlive.withOpacity(0.28 * value),
                child: child,
              ),
            );
          },
          child: SafeArea(
            child: Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 22, bottom: 88),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(options.length, (index) {
                    final reverseIndex = options.length - 1 - index;
                    final start = (reverseIndex * 0.09).clamp(0.0, 0.6);
                    final animation = CurvedAnimation(
                      parent: _postMenuController,
                      curve: Interval(start, 1.0, curve: Curves.easeOutBack),
                    );

                    final item = options[index];
                    final Color accent = item['color'] as Color;

                    return SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0.35, 0.25),
                        end: Offset.zero,
                      ).animate(animation),
                      child: FadeTransition(
                        opacity: animation,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: Colors.white,
                            elevation: 4,
                            shadowColor: Colors.black.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _handlePostOptionSelected(
                                item['action'] as CoachPostAction,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: accent.withOpacity(0.22),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          item['label'] as String,
                                          style: GoogleFonts.sourceSans3(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.bold,
                                            color: kDeepOlive,
                                          ),
                                        ),
                                        Text(
                                          item['subtitle'] as String,
                                          style: GoogleFonts.sourceSans3(
                                            fontSize: 11.5,
                                            color: kDeepOlive.withOpacity(0.65),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(width: 12),
                                    Container(
                                      padding: const EdgeInsets.all(9),
                                      decoration: BoxDecoration(
                                        color: accent.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        item['icon'] as IconData,
                                        color: accent,
                                        size: 20,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_isPostMenuOpen) {
          _togglePostMenu();
          return;
        }
        final currentNavigator = _navigatorKeys[_currentIndex].currentState;
        if (currentNavigator != null && await currentNavigator.maybePop()) {
          return;
        }
        if (_currentIndex != 0) {
          setState(() => _currentIndex = 0);
        }
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: kWarmCream,
            body: PaintSplashSwitcher(
              duration: const Duration(milliseconds: 950),
              child: KeyedSubtree(
                key: ValueKey<int>(_currentIndex),
                child: IndexedStack(
                  key: _indexedStackKey,
                  index: _currentIndex,
                  children: _tabNavigators,
                ),
              ),
            ),
            floatingActionButtonLocation: const _OffCenterDockedFabLocation(
              xOffsetFactor: 0.5,
              yOverlapRatio: 0.36,
            ),
            floatingActionButton: _buildFloatingPostButton(),
            bottomNavigationBar: StreamBuilder<QuerySnapshot>(
              stream: FirestoreLive.query(
                'fee_challans.pending',
                () => _firestore
                    .collection('fee_challans')
                    .where('status', isEqualTo: 'pending'),
              ),
              builder: (context, feeSnapshot) {
                final int currentFeeCount = feeSnapshot.data?.docs.length ?? 0;
                if (currentFeeCount < _lastAcknowledgedFeeCount) {
                  _lastAcknowledgedFeeCount = currentFeeCount;
                }
                if (_currentIndex == 1) {
                  _lastAcknowledgedFeeCount = currentFeeCount;
                }
                final bool showFeeBadge =
                    currentFeeCount > _lastAcknowledgedFeeCount;

                return StreamBuilder<QuerySnapshot>(
                  stream: FirestoreLive.query(
                    'children',
                    () => _firestore.collection('children'),
                  ),
                  builder: (context, childrenSnapshot) {
                    int stagnatedCount = 0;
                    if (childrenSnapshot.hasData) {
                      final now = DateTime.now();
                      stagnatedCount = childrenSnapshot.data!.docs.where((doc) {
                        final data = doc.data() as Map<String, dynamic>;
                        final status = data['status'] ?? 'in_progress';
                        if (status == 'pending_coach_approval') return false;
                        if (status == 'stagnated') return true;
                        final Timestamp? lastActive =
                            data['lastActive'] as Timestamp?;
                        if (lastActive != null &&
                            now.difference(lastActive.toDate()).inDays >= 7) {
                          return true;
                        }
                        return false;
                      }).length;
                    }
                    final bool showHistoryBadge = stagnatedCount > 0;

                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border(
                          top: BorderSide(color: kDeepOlive.withOpacity(0.12)),
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: SizedBox(
                          height: 62,
                          child: Row(
                            children: [
                              _buildNavSlot(
                                index: 0,
                                outlinedIcon: Icons.dashboard_outlined,
                                filledIcon: Icons.dashboard,
                                label: 'Dashboard',
                                currentFeeCount: currentFeeCount,
                              ),
                              _buildNavSlot(
                                index: 1,
                                outlinedIcon: Icons.payments_outlined,
                                filledIcon: Icons.payments,
                                label: 'Fees',
                                currentFeeCount: currentFeeCount,
                                showBadge: showFeeBadge,
                                badgeCount: currentFeeCount,
                              ),
                              // Center spacer matching xOffsetFactor: 0.5
                              const Expanded(flex: 2, child: SizedBox.shrink()),
                              _buildNavSlot(
                                index: 2,
                                outlinedIcon: Icons.history_edu_outlined,
                                filledIcon: Icons.history_edu,
                                label: 'Nudge',
                                currentFeeCount: currentFeeCount,
                                showBadge: showHistoryBadge,
                                badgeCount: stagnatedCount,
                              ),
                              _buildNavSlot(
                                index: 3,
                                outlinedIcon: Icons.account_circle_outlined,
                                filledIcon: Icons.account_circle,
                                label: 'Account',
                                currentFeeCount: currentFeeCount,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          if (_isPostMenuOpen) _buildPostBlurOverlay(),
          // Keep the floating button crisp & clickable above the blur overlay
          if (_isPostMenuOpen)
            Positioned(
              left: 0,
              right: 0,
              bottom: MediaQuery.of(context).padding.bottom + 62 - (52 * 0.36),
              child: Center(
                child: Material(
                  color: Colors.transparent,
                  child: _buildFloatingPostButton(),
                ),
              ),
            ),
            
        ],
      ),
    );
  }
}



class _OffCenterDockedFabLocation extends FloatingActionButtonLocation {
  final double xOffsetFactor;
  final double yOverlapRatio;

  const _OffCenterDockedFabLocation({
    this.xOffsetFactor = 0.62,
    this.yOverlapRatio = 0.36,
  });

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final double fabWidth = scaffoldGeometry.floatingActionButtonSize.width;
    final double fabHeight = scaffoldGeometry.floatingActionButtonSize.height;
    final double contentBottom = scaffoldGeometry.contentBottom;

    final double x =
        (scaffoldGeometry.scaffoldSize.width * xOffsetFactor) - (fabWidth / 2);
    final double y = contentBottom - (fabHeight * (1.0 - yOverlapRatio));

    return Offset(x, y);
  }
}