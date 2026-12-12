import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:typed_data';
import 'package:crop_your_image/crop_your_image.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:convert';
import 'warrior_leaderboard_screen.dart';
import 'package:intl/intl.dart';
import 'package:flutter/foundation.dart';

import '../../models/child.dart';
import '../../models/event.dart';
import '../../models/family_analytics.dart';
import '../../models/notice.dart';
import 'code_detail_screen.dart';
import 'editorial_library_screen.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class _NativeCropDialog extends StatefulWidget {
  final Uint8List imageBytes;

  const _NativeCropDialog({required this.imageBytes});

  @override
  State<_NativeCropDialog> createState() => _NativeCropDialogState();
}

class _NativeCropDialogState extends State<_NativeCropDialog> {
  final CropController _cropController = CropController();
  bool _isCropping = false;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: kWarmCream,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 550),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Crop Warrior Photo',
              style: GoogleFonts.sourceSans3(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Crop(
                  image: widget.imageBytes,
                  controller: _cropController,
                  onCropped: (croppedData) {
                    Navigator.pop(context, croppedData);
                  },
                  aspectRatio: 1 / 1,
                  withCircleUi: true,
                  baseColor: kDeepOlive,
                  maskColor: kDeepOlive.withOpacity(0.6),
                  radius: 20,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _isCropping ? null : () => Navigator.pop(context, null),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.sourceSans3(color: kDeepOlive),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _isCropping
                      ? null
                      : () {
                          setState(() {
                            _isCropping = true;
                          });
                          _cropController.crop();
                        },
                  child: _isCropping
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Text('Crop'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ParentDashboardScreen extends StatefulWidget {
  const ParentDashboardScreen({super.key});

  static void showAddWarriorDialog(BuildContext context) {
    _ParentDashboardScreenState._openAddChildDialog(context);
  }

  @override
  State<ParentDashboardScreen> createState() => _ParentDashboardScreenState();
}

String _formatWarriorTenureDays(dynamic approvedAtField, {dynamic fallbackCreatedAt}) {
  DateTime? parseDate(dynamic field) {
    if (field == null) return null;
    if (field is Timestamp) return field.toDate();
    if (field is DateTime) return field;
    if (field is String) return DateTime.tryParse(field);
    return null;
  }

  final DateTime? joiningDate = parseDate(approvedAtField) ?? parseDate(fallbackCreatedAt);
  if (joiningDate == null) return 'Warrior';

  return 'Joined ${DateFormat('MMM d, yyyy').format(joiningDate)}';
}

class _ParentDashboardScreenState extends State<ParentDashboardScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  DateTime? _localLastNotificationsSeenAt;

  // Tracks dismissed level banners immediately in UI state
  final Map<String, int> _acknowledgedLevels = {};
  final Set<String> _seededInitialLevels = {};
  final Map<String, Uint8List> _decodedImageCache = {};
  final Set<String> _ageSyncedChildIds = {};

  // Tracks newly earned trophies shown in popup
  final Map<String, Set<String>> _acknowledgedTrophies = {};
  bool _isShowingTrophyPopup = false;

  late final Stream<QuerySnapshot> _noticesStream;
  late final Stream<QuerySnapshot> _warriorCodesStream;
  late final Stream<QuerySnapshot> _eventsStream;
  late final Stream<QuerySnapshot> _highlightsStream;
  Stream<DocumentSnapshot>? _userDocStream;
  Stream<QuerySnapshot>? _childrenStream;
  String? _activeUserId;

  void _ensureUserStreams(String? uid) {
    if (uid == null) {
      _activeUserId = null;
      _userDocStream = null;
      _childrenStream = null;
      return;
    }
    if (_activeUserId != uid ||
        _userDocStream == null ||
        _childrenStream == null) {
      _activeUserId = uid;
      _userDocStream = _firestore.collection('users').doc(uid).snapshots();
      _childrenStream = _firestore
          .collection('children')
          .where('parentId', isEqualTo: uid)
          .snapshots();
    }
  }

  @override
  void initState() {
    super.initState();
    _noticesStream = _firestore.collection('notices').snapshots().asBroadcastStream();
    _warriorCodesStream = _firestore.collection('warrior_codes').snapshots().asBroadcastStream();
    _eventsStream = _firestore.collection('events').snapshots().asBroadcastStream();
    _highlightsStream = _firestore.collection('highlights').snapshots().asBroadcastStream();
  }

  Uint8List? _decodeCachedBytes(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return null;
    }

    final cached = _decodedImageCache[trimmed];
    if (cached != null) return cached;

    try {
      final cleaned =
          trimmed.contains(',') ? trimmed.split(',').last.trim() : trimmed;
      final bytes = base64Decode(cleaned);
      _decodedImageCache[trimmed] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  void _scheduleAgeSyncOnce(String childId, Map<String, dynamic> childData) {
    if (_ageSyncedChildIds.contains(childId)) return;
    _ageSyncedChildIds.add(childId);
    _syncWarriorAgeIfBirthdayPassed(childId: childId, childData: childData);
  }

  int _resolveWarriorLevel(Map<String, dynamic> data) {
    final List completedCodes = (data['codesCompleted'] as List?) ?? const [];
    final int storedLevel = int.tryParse('${data['level'] ?? 0}') ?? 0;
    final int level =
        storedLevel > 0 ? storedLevel : 1 + (completedCodes.length ~/ 5);
    return level.clamp(1, 5);
  }

  ImageProvider? _decodeAvatarProvider(String? rawPhoto) {
    final bytes = _decodeCachedBytes(rawPhoto);
    if (bytes == null) return null;
    return MemoryImage(bytes);
  }

  Map<String, String> _getRankDetails(int level, String warriorName) {
    final safeName =
        warriorName.trim().isEmpty ? 'Your warrior' : warriorName.trim();
    switch (level) {
      case 1:
        return {
          'badge': '🛡️ Level 1 - Recruit',
          'description':
              '$safeName is at Recruit status—where every great Warrior begins. Complete 5 codes in total to earn Scout status.',
        };
      case 2:
        return {
          'badge': '🧭 Level 2 - Scout',
          'description':
              '$safeName has risen to Scout—learning fast and growing braver every week.',
        };
      case 3:
        return {
          'badge': '⚔️ Level 3 - Guardian',
          'description':
              '$safeName is now a Guardian—strong, patient, and looking out for others.',
        };
      case 4:
        return {
          'badge': '🏆 Level 4 - Champion',
          'description':
              '$safeName has become a Champion—one rank from the top, setting an example for peers.',
        };
      case 5:
      default:
        return {
          'badge': '🌟 Level 5 - Warrior',
          'description':
              '$safeName has reached WARRIOR—the highest rank, having lived all 20 codes.',
        };
    }
  }

  Future<void> _acknowledgeLevelChange(String childId, int newLevel) async {
    setState(() {
      _acknowledgedLevels[childId] = newLevel;
    });

    try {
      await _firestore.collection('children').doc(childId).update({
        'lastSeenParentLevel': newLevel,
      });
    } catch (e) {
      debugPrint('Failed to update lastSeenParentLevel: $e');
    }
  }

  List<String> _extractTrophyKeys(Map<String, dynamic> data) {
    final List<dynamic> rawTrophies =
        (data['trophiesEarned'] as List?) ?? const [];
    final List<String> keys = [];
    for (int i = 0; i < rawTrophies.length; i++) {
      final item = rawTrophies[i];
      if (item == null) continue;
      final String title = item is Map
          ? (item['title'] ?? item['name'] ?? item['text'] ?? '')
              .toString()
              .trim()
          : item.toString().trim();
      if (title.isEmpty) continue;
      keys.add('${i}_$title');
    }
    return keys;
  }

  String _extractTrophyTitle(dynamic item) {
    if (item is Map) {
      return (item['title'] ?? item['name'] ?? item['text'] ?? 'Trophy')
          .toString()
          .trim();
    }
    return item.toString().trim();
  }

  Future<void> _acknowledgeTrophy(String childId, String trophyKey) async {
    final updated = Set<String>.from(_acknowledgedTrophies[childId] ?? const {});
    updated.add(trophyKey);
    if (mounted) {
      setState(() {
        _acknowledgedTrophies[childId] = updated;
      });
    }

    try {
      await _firestore.collection('children').doc(childId).update({
        'lastSeenParentTrophies': FieldValue.arrayUnion([trophyKey]),
      });
    } catch (e) {
      debugPrint('Failed to update lastSeenParentTrophies: $e');
    }
  }

  void _checkAndShowNewTrophyPopup(List<QueryDocumentSnapshot> childrenDocs) {
    if (_isShowingTrophyPopup || !mounted) return;

    for (final doc in childrenDocs) {
      final data = doc.data() as Map<String, dynamic>;
      final status = (data['status'] ?? 'in_progress').toString();
      if (status == 'pending_coach_approval') continue;

      final String childId = doc.id;
      final List<dynamic> rawTrophies =
          (data['trophiesEarned'] as List?) ?? const [];
      if (rawTrophies.isEmpty) continue;

      final List<String> currentKeys = _extractTrophyKeys(data);
      if (currentKeys.isEmpty) continue;

      // Treat null lastSeenParentTrophies as empty so newly awarded trophies still show the popup

      final Set<String> seenSet = {
        ...((data['lastSeenParentTrophies'] as List?) ?? const [])
            .map((e) => e.toString()),
        ...(_acknowledgedTrophies[childId] ?? const <String>{}),
      };

      for (int i = 0; i < rawTrophies.length; i++) {
        final String title = _extractTrophyTitle(rawTrophies[i]);
        if (title.isEmpty) continue;
        final String key = '${i}_$title';
        if (!seenSet.contains(key)) {
          final String warriorName =
              (data['name'] ?? 'Your Warrior').toString().trim();
          final String? rawPhoto = (data['photoBase64'] as String?) ??
              (data['photoUrl'] as String?);
          final ImageProvider? avatarProvider = _decodeAvatarProvider(rawPhoto);

          _isShowingTrophyPopup = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) {
              _isShowingTrophyPopup = false;
              return;
            }
            _showNewTrophyPopup(
              childId: childId,
              trophyKey: key,
              warriorName: warriorName,
              trophyName: title,
              avatarProvider: avatarProvider,
            );
          });
          return;
        }
      }
    }
  }

  void _showNewTrophyPopup({
    required String childId,
    required String trophyKey,
    required String warriorName,
    required String trophyName,
    ImageProvider? avatarProvider,
  }) {
    final String safeName =
        warriorName.trim().isEmpty ? 'Your Warrior' : warriorName.trim();
    final String initial = safeName.isNotEmpty ? safeName[0].toUpperCase() : 'W';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(22, 24, 22, 16),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 34,
              backgroundColor: kDeepOlive,
              backgroundImage: avatarProvider,
              child: avatarProvider == null
                  ? Text(
                      initial,
                      style: GoogleFonts.sourceSans3(
                        color: kWarmCream,
                        fontWeight: FontWeight.bold,
                        fontSize: 25,
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '🏆 New Trophy Earned',
                style: GoogleFonts.sourceSans3(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Congratulations, $safeName!',
              textAlign: TextAlign.center,
              style: GoogleFonts.sourceSans3(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
              ),
              child: Column(
                children: [
                  Text(
                    '🏅 $trophyName',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF78350F),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Congratulations! Your child did a wonderful job earning this trophy today. We\'re so proud of their hard work and dedication, and we know you are too. Thank you for all the support you give them behind the scenes!',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 13.5,
                      height: 1.4,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () async {
                Navigator.pop(dialogCtx);
                await _acknowledgeTrophy(childId, trophyKey);
                _isShowingTrophyPopup = false;
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: kDeepOlive,
                foregroundColor: kWarmCream,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                'Awesome!',
                style: GoogleFonts.sourceSans3(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),
    ).whenComplete(() {
      _isShowingTrophyPopup = false;
    });
  }

  Widget _buildLevelChangeBannerSection(
    List<QueryDocumentSnapshot> childrenDocs,
  ) {
    final List<Widget> banners = [];

    for (final doc in childrenDocs) {
      final data = doc.data() as Map<String, dynamic>;
      final status = (data['status'] ?? 'in_progress').toString();
      if (status == 'pending_coach_approval') continue;

      final String childId = doc.id;
      final int currentLevel = _resolveWarriorLevel(data);

      // Seed existing warriors once so they only show a banner on actual level changes
      if (!_acknowledgedLevels.containsKey(childId) &&
          data['lastSeenParentLevel'] == null) {
        if (!_seededInitialLevels.contains(childId)) {
          _seededInitialLevels.add(childId);
          _firestore.collection('children').doc(childId).update({
            'lastSeenParentLevel': currentLevel,
          });
        }
        continue;
      }

      final int lastSeenLevel = _acknowledgedLevels[childId] ??
          (data['lastSeenParentLevel'] as num?)?.toInt() ??
          currentLevel;

      if (currentLevel == lastSeenLevel) continue;

      final bool leveledUp = currentLevel > lastSeenLevel;
      final String warriorName =
          (data['name'] ?? 'Your Warrior').toString().trim();
      final String initial =
          warriorName.isNotEmpty ? warriorName[0].toUpperCase() : 'W';
      final String? rawPhoto =
          (data['photoBase64'] as String?) ?? (data['photoUrl'] as String?);
      final ImageProvider? avatarProvider = _decodeAvatarProvider(rawPhoto);

      final Color bgStart =
          leveledUp ? const Color(0xFFECFDF5) : const Color(0xFFFFF7ED);
      final Color bgEnd =
          leveledUp ? const Color(0xFFFEF3C7) : const Color(0xFFFFEDD5);
      final Color borderColor =
          leveledUp ? const Color(0xFF10B981) : kTerracotta;
      final Color accentColor =
          leveledUp ? const Color(0xFF065F46) : const Color(0xFF9A3412);

      banners.add(
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [bgStart, bgEnd],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                _acknowledgeLevelChange(childId, currentLevel);
                _showNewLevelPopup(
                  warriorName: warriorName,
                  previousLevel: lastSeenLevel,
                  newLevel: currentLevel,
                  leveledUp: leveledUp,
                  avatarProvider: avatarProvider,
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: kDeepOlive,
                      backgroundImage: avatarProvider,
                      child: avatarProvider == null
                          ? Text(
                              initial,
                              style: GoogleFonts.sourceSans3(
                                color: kWarmCream,
                                fontWeight: FontWeight.bold,
                                fontSize: 17,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: borderColor.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              leveledUp
                                  ? '🎉 NEW ACCOMPLISHMENT • LEVEL UP'
                                  : '💪 WORK HARDER • LEVEL UPDATE',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                                color: accentColor,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            leveledUp
                                ? '$warriorName leveled up to Level $currentLevel!'
                                : '$warriorName dropped to Level $currentLevel — time to work harder!',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Tap to view Level $currentLevel details',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: kDeepOlive.withOpacity(0.72),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.arrow_forward_ios,
                      size: 16,
                      color: accentColor,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (banners.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(children: banners),
    );
  }

  void _showNewLevelPopup({
    required String warriorName,
    required int previousLevel,
    required int newLevel,
    required bool leveledUp,
    ImageProvider? avatarProvider,
  }) {
    final rankInfo = _getRankDetails(newLevel, warriorName);
    final String initial =
        warriorName.isNotEmpty ? warriorName[0].toUpperCase() : 'W';

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(22, 24, 22, 16),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: kDeepOlive,
              backgroundImage: avatarProvider,
              child: avatarProvider == null
                  ? Text(
                      initial,
                      style: GoogleFonts.sourceSans3(
                        color: kWarmCream,
                        fontWeight: FontWeight.bold,
                        fontSize: 24,
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: leveledUp
                    ? const Color(0xFF10B981).withOpacity(0.15)
                    : kTerracotta.withOpacity(0.15),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                'Level $previousLevel → Level $newLevel',
                style: GoogleFonts.sourceSans3(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: leveledUp ? const Color(0xFF065F46) : kTerracotta,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              leveledUp
                  ? 'Congratulations, $warriorName!'
                  : 'Keep Working Hard, $warriorName!',
              textAlign: TextAlign.center,
              style: GoogleFonts.sourceSans3(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
              ),
              child: Column(
                children: [
                  Text(
                    rankInfo['badge']!,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF78350F),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    rankInfo['description']!,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 13.5,
                      height: 1.4,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              leveledUp
                  ? 'Consistent effort and discipline paid off. Keep up the momentum!'
                  : 'A code was revoked or reset, bringing your level down. Practice consistently at home to earn your rank back!',
              textAlign: TextAlign.center,
              style: GoogleFonts.sourceSans3(
                fontSize: 13.5,
                height: 1.4,
                color: kDeepOlive.withOpacity(0.8),
              ),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(dialogCtx),
              style: ElevatedButton.styleFrom(
                backgroundColor: leveledUp ? kDeepOlive : kTerracotta,
                foregroundColor: kWarmCream,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                leveledUp ? 'Awesome!' : 'Got It, Let\'s Practice',
                style: GoogleFonts.sourceSans3(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  DateTime? _parseArticleDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  DateTime? _resolveParentStartDate(List<QueryDocumentSnapshot> childrenDocs) {
    DateTime? earliest;
    for (final doc in childrenDocs) {
      final data = doc.data() as Map<String, dynamic>;
      final candidate =
          _parseArticleDate(data['approvedAt']) ?? _parseArticleDate(data['createdAt']);
      if (candidate != null) {
        if (earliest == null || candidate.isBefore(earliest)) {
          earliest = candidate;
        }
      }
    }
    return earliest;
  }

  int _elapsedDaysSince(DateTime? startDate) {
    if (startDate == null) return 0;
    final days = DateTime.now().difference(startDate).inDays;
    return days < 0 ? 0 : days;
  }

  String _getRelativeTime(DateTime? timestamp) {
    if (timestamp == null) return '';
    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inSeconds < 60) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      final mins = difference.inMinutes;
      return '$mins ${mins == 1 ? "min" : "mins"} ago';
    } else if (difference.inHours < 24) {
      final hours = difference.inHours;
      return '$hours ${hours == 1 ? "hour" : "hours"} ago';
    } else if (difference.inDays < 7) {
      final days = difference.inDays;
      return '$days ${days == 1 ? "day" : "days"} ago';
    } else {
      final weeks = (difference.inDays / 7).floor();
      return '$weeks ${weeks == 1 ? "week" : "weeks"} ago';
    }
  }

  void _openNotificationsFeed(List<Notice> notices) {
    final uid = _auth.currentUser?.uid;
    DateTime seenTime = DateTime.now();
    for (final n in notices) {
      if (n.createdAt != null && n.createdAt!.isAfter(seenTime)) {
        seenTime = n.createdAt!;
      }
    }

    if (uid != null) {
      setState(() {
        _localLastNotificationsSeenAt = seenTime;
      });
      _firestore.collection('users').doc(uid).set({
        'lastNotificationsSeenAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NotificationsFeedScreen(notices: notices),
      ),
    );
  }

  void _openWarriorProfileSheet({
    required String childId,
    required Child fallbackChild,
    required Map<String, dynamic> fallbackData,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          initialChildSize: 0.88,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return StreamBuilder<DocumentSnapshot>(
              stream: _firestore.collection('children').doc(childId).snapshots(),
              builder: (context, snapshot) {
                Map<String, dynamic> liveData = fallbackData;
                Child liveChild = fallbackChild;

                if (snapshot.hasData && snapshot.data!.exists) {
                  liveData = snapshot.data!.data() as Map<String, dynamic>;
                  liveChild = Child.fromMap(snapshot.data!.id, liveData);
                }

                return Column(
                  children: [
                    const SizedBox(height: 10),
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kDeepOlive.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: SingleChildScrollView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        child: _buildWarriorProfileCard(liveChild, liveData),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _showAllCodesModal({
    required BuildContext context,
    required List<QueryDocumentSnapshot> docs,
    required List completedCodes,
    required Set<String> pendingCodeIds,
    required Set<String> rejectedCodeIds,
    required Set<String> approvedCodeIds,
    required int activeIndex,
    required String childId,
    required String childName,
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.75,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'All Warrior Codes ($childName)',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: kDeepOlive,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: kDeepOlive),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final codeData = doc.data() as Map<String, dynamic>;
                    final codeId = doc.id;
                    final title = codeData['title'] ?? 'Warrior Code';
                    final reward = codeData['milestoneReward'] ?? '';

                    final isCompleted = completedCodes.contains(codeId) || approvedCodeIds.contains(codeId);
                    final isPending = pendingCodeIds.contains(codeId);
                    final isRejected = rejectedCodeIds.contains(codeId);
                    final isCurrent = !isCompleted && !isRejected && !isPending && index == activeIndex;
                    final isUnlocked = isCompleted || isPending || isRejected || isCurrent;

                    Color cardBg = Colors.white;
                    Color borderColor = kDeepOlive.withOpacity(0.12);
                    Color statusBg = const Color(0xFFE8F5E9);
                    Color statusTextColor = Colors.green.shade700;
                    String statusText = 'Completed';
                    Widget leadingIcon = const CircleAvatar(
                      radius: 18,
                      backgroundColor: Color(0xFFE8F5E9),
                      child: Icon(Icons.check_circle, color: Colors.green, size: 22),
                    );

                    if (isCompleted) {
                      statusBg = const Color(0xFFE8F5E9);
                      statusTextColor = Colors.green.shade700;
                      statusText = 'Completed';
                      leadingIcon = const CircleAvatar(
                        radius: 18,
                        backgroundColor: Color(0xFFE8F5E9),
                        child: Icon(Icons.check_circle, color: Colors.green, size: 22),
                      );
                    } else if (isRejected) {
                      borderColor = Colors.red.shade300;
                      statusBg = Colors.red.withOpacity(0.12);
                      statusTextColor = Colors.red.shade800;
                      statusText = 'Rejected (Please Redo)';
                      leadingIcon = CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.red.withOpacity(0.12),
                        child: Icon(Icons.error_outline, color: Colors.red.shade800, size: 20),
                      );
                    } else if (isPending) {
                      borderColor = Colors.orange.shade300;
                      statusBg = Colors.orange.withOpacity(0.15);
                      statusTextColor = Colors.orange.shade800;
                      statusText = 'Pending Review';
                      leadingIcon = CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.orange.withOpacity(0.15),
                        child: Icon(Icons.hourglass_top, color: Colors.orange.shade800, size: 20),
                      );
                    } else if (isCurrent) {
                      borderColor = kTerracotta;
                      statusBg = const Color(0xFFFDE8E4);
                      statusTextColor = kTerracotta;
                      statusText = 'In Progress (Active)';
                      leadingIcon = const CircleAvatar(
                        radius: 18,
                        backgroundColor: Color(0xFFFDE8E4),
                        child: Icon(Icons.play_arrow_rounded, color: kTerracotta, size: 24),
                      );
                    } else {
                      statusBg = Colors.grey.shade100;
                      statusTextColor = Colors.grey.shade600;
                      statusText = 'Locked';
                      leadingIcon = CircleAvatar(
                        radius: 18,
                        backgroundColor: Colors.grey.shade100,
                        child: Icon(Icons.lock_outline, color: Colors.grey.shade500, size: 20),
                      );
                    }

                    return GestureDetector(
                      onTap: () {
                        if (!isUnlocked) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Complete previous Warrior Codes to unlock $title.'),
                              behavior: SnackBarBehavior.floating,
                              duration: const Duration(seconds: 2),
                            ),
                          );
                          return;
                        }

                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CodeDetailScreen(
                              childId: childId,
                              codeId: codeId,
                            ),
                          ),
                        );
                      },
                      child: Opacity(
                        opacity: isUnlocked ? 1.0 : 0.6,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderColor, width: isCurrent ? 1.5 : 1),
                          ),
                          child: Row(
                            children: [
                              leadingIcon,
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: GoogleFonts.sourceSans3(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: kDeepOlive,
                                      ),
                                    ),
                                    if (reward.isNotEmpty)
                                      Text(
                                        'Reward: $reward',
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 12,
                                          color: kDeepOlive.withOpacity(0.65),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: statusBg,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  statusText,
                                  style: GoogleFonts.sourceSans3(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 11,
                                    color: statusTextColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showEventDetailModal(UpcomingEvent event, {String postedDate = ''}) {
    final rawImage = (event.photoBase64 ?? '').trim();
    final hasImage = rawImage.isNotEmpty;

    Widget buildEventImage(String source) {
      if (source.startsWith('http://') || source.startsWith('https://')) {
        return Image.network(
          source,
          width: double.infinity,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        );
      }
      final bytes = _decodeCachedBytes(source);
      if (bytes == null) return const SizedBox.shrink();
      return Image.memory(
        bytes,
        width: double.infinity,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: kTerracotta.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          event.category.toUpperCase(),
                          style: GoogleFonts.sourceSans3(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: kTerracotta,
                          ),
                        ),
                      ),
                      if (postedDate.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          '• $postedDate',
                          style: GoogleFonts.sourceSans3(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: kDeepOlive.withOpacity(0.55),
                          ),
                        ),
                      ],
                    ],
                  ),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    icon: const Icon(Icons.close, color: kDeepOlive),
                    onPressed: () => Navigator.pop(context),
                  )
                ],
              ),
              if (hasImage) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: buildEventImage(rawImage),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                event.title,
                style: GoogleFonts.sourceSans3(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: kDeepOlive,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                event.description,
                style: GoogleFonts.sourceSans3(
                  fontSize: 15,
                  color: kDeepOlive.withOpacity(0.75),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Close',
                    style: GoogleFonts.sourceSans3(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showInstagramMomentsFeedModal({
    required List<QueryDocumentSnapshot> docs,
    required int initialIndex,
  }) {
    final targetKey = GlobalKey();
    bool hasScrolledToInitial = false;

    showDialog(
      context: context,
      builder: (modalCtx) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!hasScrolledToInitial && targetKey.currentContext != null) {
            hasScrolledToInitial = true;
            Scrollable.ensureVisible(
              targetKey.currentContext!,
              duration: Duration.zero,
              alignment: 0.0,
            );
          }
        });

        return Dialog(
          backgroundColor: kWarmCream,
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: 550,
              maxHeight: MediaQuery.of(context).size.height * 0.88,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: kTerracotta.withOpacity(0.12),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.photo_library_rounded,
                              color: kTerracotta,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Class Moments',
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: kDeepOlive,
                                ),
                              ),
                              Text(
                                'Scroll to view more moments',
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 11.5,
                                  color: kDeepOlive.withOpacity(0.6),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: kDeepOlive),
                        onPressed: () => Navigator.pop(modalCtx),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: kDeepOlive.withOpacity(0.12)),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      children: List.generate(docs.length, (index) {
                        final data = docs[index].data() as Map<String, dynamic>;
                        final String title =
                            (data['title'] ?? 'Class Moment').toString().trim();
                        final String caption =
                            (data['caption'] ?? '').toString().trim();
                        final String trimmedPhoto =
                            (data['photoBase64'] ?? '').toString().trim();
                        final String trimmedVideoUrl =
                            (data['videoUrl'] ?? '').toString().trim();
                        final String postedDate =
                            _formatPostedDate(data['createdAt']);

                        final bool hasImage = trimmedPhoto.isNotEmpty;
                        final bool hasVideoUrl = trimmedVideoUrl.isNotEmpty;
                        final bool isInstagramReel = hasVideoUrl &&
                            trimmedVideoUrl
                                .toLowerCase()
                                .contains('instagram.com');
                        final bool isUploadedVideo = hasVideoUrl &&
                            trimmedVideoUrl
                                .contains('firebasestorage.googleapis.com');

                        final Uint8List? imageBytes =
                            hasImage ? _decodeCachedBytes(trimmedPhoto) : null;

                        return Container(
                          key: index == initialIndex ? targetKey : null,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border(
                              bottom: BorderSide(
                                color: kDeepOlive.withOpacity(0.12),
                                width: 6,
                              ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Instagram-style Post Header
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 12, 14, 10),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 16,
                                      backgroundColor: kDeepOlive,
                                      child: Text(
                                        'JW',
                                        style: GoogleFonts.sourceSans3(
                                          color: kWarmCream,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title,
                                            style: GoogleFonts.sourceSans3(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              color: kDeepOlive,
                                            ),
                                          ),
                                          if (postedDate.isNotEmpty)
                                            Text(
                                              'Posted on $postedDate',
                                              style: GoogleFonts.sourceSans3(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: kDeepOlive
                                                    .withOpacity(0.55),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              // Full-bleed Media
                              if (hasImage && imageBytes != null)
                                GestureDetector(
                                  onTap: () =>
                                      _openFullScreenPhoto(imageBytes),
                                  child: Stack(
                                    alignment: Alignment.bottomRight,
                                    children: [
                                      Image.memory(
                                        imageBytes,
                                        width: double.infinity,
                                        fit: BoxFit.fitWidth,
                                        gaplessPlayback: true,
                                      ),
                                      Container(
                                        margin: const EdgeInsets.all(10),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withOpacity(0.6),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.fullscreen_rounded,
                                              color: Colors.white,
                                              size: 14,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Tap to zoom',
                                              style: GoogleFonts.sourceSans3(
                                                color: Colors.white,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else if (hasVideoUrl)
                                Container(
                                  width: double.infinity,
                                  color: kDeepOlive,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 28,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      InkWell(
                                        onTap: () => _downloadOrOpenVideo(
                                            trimmedVideoUrl),
                                        borderRadius: BorderRadius.circular(50),
                                        child: Container(
                                          padding: const EdgeInsets.all(16),
                                          decoration: BoxDecoration(
                                            color: isInstagramReel
                                                ? Colors.pink.shade700
                                                : kTerracotta,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            isInstagramReel
                                                ? Icons.camera_alt_outlined
                                                : Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 38,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        isInstagramReel
                                            ? 'Instagram Reel'
                                            : 'Class Highlight Video',
                                        style: GoogleFonts.sourceSans3(
                                          color: kWarmCream,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 17,
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: isInstagramReel
                                              ? Colors.pink.shade600
                                              : kTerracotta,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 20,
                                            vertical: 10,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(30),
                                          ),
                                        ),
                                        icon: Icon(
                                          isUploadedVideo
                                              ? Icons.play_circle_fill_rounded
                                              : Icons.open_in_new,
                                          size: 18,
                                        ),
                                        label: Text(
                                          isInstagramReel
                                              ? 'Open Reel on Instagram'
                                              : (isUploadedVideo
                                                  ? 'Play Class Video'
                                                  : 'Watch Video'),
                                          style: GoogleFonts.sourceSans3(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        onPressed: () => _downloadOrOpenVideo(
                                            trimmedVideoUrl),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Container(
                                  height: 180,
                                  color: kDeepOlive.withOpacity(0.08),
                                  child: Center(
                                    child: Icon(
                                      Icons.image_not_supported_outlined,
                                      color: kDeepOlive.withOpacity(0.45),
                                      size: 44,
                                    ),
                                  ),
                                ),
                              // Instagram-style Caption & Date Footer
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 12, 14, 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (caption.isNotEmpty)
                                      RichText(
                                        text: TextSpan(
                                          style: GoogleFonts.sourceSans3(
                                            fontSize: 14.5,
                                            height: 1.4,
                                            color: kDeepOlive.withOpacity(0.9),
                                          ),
                                          children: [
                                            TextSpan(
                                              text: '$title  ',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: kDeepOlive,
                                              ),
                                            ),
                                            TextSpan(text: caption),
                                          ],
                                        ),
                                      ),
                                    if (postedDate.isNotEmpty) ...[
                                      SizedBox(
                                          height: caption.isNotEmpty ? 6 : 0),
                                      Text(
                                        postedDate.toUpperCase(),
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.4,
                                          color: kDeepOlive.withOpacity(0.5),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _downloadOrOpenVideo(String videoUrl) async {
    final Uri? uri = Uri.tryParse(videoUrl.trim());
    if (uri == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid video link.')),
        );
      }
      return;
    }

    try {
      final bool launched = await launchUrl(
        uri,
        mode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open video: $videoUrl')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open video: $videoUrl')),
        );
      }
    }
  }

  void _openFullScreenPhoto(Uint8List imageBytes) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.92),
      builder: (fullCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Center(
                  child: Image.memory(
                    imageBytes,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 40,
              right: 16,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.pop(fullCtx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  
  void _showEditWarriorDialog({
    required String childId,
    required String currentName,
    required dynamic dateOfBirth,
    required String? currentPhotoBase64,
  }) {
    final nameController = TextEditingController(text: currentName);
    final DateTime? parsedDob = _parseDateOfBirth(dateOfBirth);
    final String dobDisplayText = parsedDob != null
        ? DateFormat('MMM d, yyyy').format(parsedDob)
        : 'Not set';
    String? updatedBase64 = currentPhotoBase64;
    bool isSaving = false;

    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickAndCropImage(ImageSource source) async {
            if (isSaving) return;
            try {
              final ImagePicker picker = ImagePicker();
              final XFile? image = await picker.pickImage(
                source: source,
                maxWidth: 512,
                maxHeight: 512,
                imageQuality: 75,
              );

              if (image == null) return;

              final Uint8List rawBytes = await image.readAsBytes();

              if (!dialogCtx.mounted) return;

              final Uint8List? croppedBytes = await showDialog<Uint8List>(
                context: dialogCtx,
                builder: (_) => _NativeCropDialog(imageBytes: rawBytes),
              );

              if (croppedBytes != null) {
                setDialogState(() {
                  updatedBase64 = base64Encode(croppedBytes);
                });
              }
            } catch (e) {
              if (dialogCtx.mounted) {
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  SnackBar(
                    content: Text('Failed to pick or crop image: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          }

          void showSourceSelectionSheet() {
            if (isSaving) return;
            showModalBottomSheet(
              context: dialogCtx,
              backgroundColor: kWarmCream,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              builder: (sheetCtx) => SafeArea(
                child: Wrap(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.photo_library_outlined, color: kDeepOlive),
                      title: Text(
                        'Choose from Gallery',
                        style: GoogleFonts.sourceSans3(color: kDeepOlive, fontWeight: FontWeight.bold),
                      ),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        pickAndCropImage(ImageSource.gallery);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.camera_alt_outlined, color: kDeepOlive),
                      title: Text(
                        'Take a Photo',
                        style: GoogleFonts.sourceSans3(color: kDeepOlive, fontWeight: FontWeight.bold),
                      ),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        pickAndCropImage(ImageSource.camera);
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          return AlertDialog(
            backgroundColor: kWarmCream,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Edit Warrior Profile',
                  style: GoogleFonts.sourceSans3(
                    fontWeight: FontWeight.bold,
                    color: kDeepOlive,
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: showSourceSelectionSheet,
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        CircleAvatar(
                          radius: 40,
                          backgroundColor: kDeepOlive,
                          backgroundImage: (updatedBase64 != null && updatedBase64!.isNotEmpty)
                              ? MemoryImage(base64Decode(
                                  updatedBase64!.contains(',')
                                      ? updatedBase64!.split(',').last
                                      : updatedBase64!,
                                ))
                              : null,
                          child: (updatedBase64 == null || updatedBase64!.isEmpty)
                              ? Text(
                                  nameController.text.isNotEmpty
                                      ? nameController.text[0].toUpperCase()
                                      : 'W',
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 28,
                                    fontWeight: FontWeight.bold,
                                    color: kWarmCream,
                                  ),
                                )
                              : null,
                        ),
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: kTerracotta,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.camera_alt, color: Colors.white, size: 16),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameController,
                    enabled: !isSaving,
                    decoration: InputDecoration(
                      labelText: 'Warrior Name',
                      labelStyle: GoogleFonts.sourceSans3(color: kDeepOlive),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: kTerracotta, width: 2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: kDeepOlive.withOpacity(0.3)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Date of Birth',
                      labelStyle: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7)),
                      filled: true,
                      fillColor: kDeepOlive.withOpacity(0.05),
                      suffixIcon: Icon(
                        Icons.lock_outline_rounded,
                        size: 18,
                        color: kDeepOlive.withOpacity(0.5),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      dobDisplayText,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 15,
                        color: kDeepOlive.withOpacity(0.75),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.sourceSans3(
                    color: isSaving ? kDeepOlive.withOpacity(0.3) : kDeepOlive.withOpacity(0.7),
                  ),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: kTerracotta,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: isSaving
                    ? null
                    : () async {
                        final newName = nameController.text.trim();

                        if (newName.isNotEmpty) {
                          setDialogState(() {
                            isSaving = true;
                          });

                          try {
                            await _firestore.collection('children').doc(childId).update({
                              'name': newName,
                              'photoBase64': updatedBase64 ?? '',
                              'photoUrl': updatedBase64 ?? '',
                              'updatedAt': FieldValue.serverTimestamp(),
                            });

                            if (dialogCtx.mounted) {
                              Navigator.pop(dialogCtx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Warrior profile updated successfully!'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() {
                                isSaving = false;
                              });
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to update warrior: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor: AlwaysStoppedAnimation<Color>(kWarmCream),
                        ),
                      )
                    : const Text('Save Changes'),
              ),
            ],
          );
        },
      ),
    );
  }
  

  DateTime? _parseDateOfBirth(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  static int _calculateAgeFromDob(DateTime dob, {DateTime? now}) {
    final current = now ?? DateTime.now();
    int age = current.year - dob.year;
    final bool hasHadBirthdayThisYear =
        (current.month > dob.month) ||
        (current.month == dob.month && current.day >= dob.day);
    if (!hasHadBirthdayThisYear) {
      age--;
    }
    return age < 0 ? 0 : age;
  }

  bool _isWarriorBirthdayToday(Map<String, dynamic> childData, {DateTime? now}) {
    final dob = _parseDateOfBirth(childData['dateOfBirth'] ?? childData['dob']);
    if (dob == null) return false;
    final current = now ?? DateTime.now();
    return current.month == dob.month && current.day == dob.day;
  }

  Future<void> _syncWarriorAgeIfBirthdayPassed({
    required String childId,
    required Map<String, dynamic> childData,
  }) async {
    final dob = _parseDateOfBirth(childData['dateOfBirth'] ?? childData['dob']);
    if (dob == null) return;

    final computedAge = _calculateAgeFromDob(dob);
    final storedAge = int.tryParse('${childData['age'] ?? -1}') ?? -1;

    if (computedAge != storedAge) {
      try {
        await _firestore.collection('children').doc(childId).update({
          'age': computedAge,
        });
      } catch (e) {
        debugPrint('Failed to sync age for warrior $childId: $e');
      }
    }
  }

  void _showAddChildDialog() => _openAddChildDialog(context);

  static void _openAddChildDialog(BuildContext context) {
    final auth = FirebaseAuth.instance;
    final firestore = FirebaseFirestore.instance;
    final nameController = TextEditingController();
    DateTime? selectedDob;
    bool isSubmitting = false;
    String? selectedPhotoBase64;
    Uint8List? selectedPhotoBytes;
    String errorMessage = '';

    showDialog(
      context: context,
      barrierDismissible: !isSubmitting,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickDateOfBirth() async {
            if (isSubmitting) return;
            final now = DateTime.now();
            final initialDate = selectedDob ?? DateTime(now.year - 8, now.month, now.day);

            final picked = await showDatePicker(
              context: dialogContext,
              initialDate: initialDate.isAfter(now) ? now : initialDate,
              firstDate: DateTime(now.year - 25, 1, 1),
              lastDate: now,
              builder: (pickerContext, child) {
                return Theme(
                  data: Theme.of(pickerContext).copyWith(
                    colorScheme: Theme.of(pickerContext).colorScheme.copyWith(
                          primary: kTerracotta,
                          onPrimary: Colors.white,
                          surface: kWarmCream,
                          onSurface: kDeepOlive,
                        ),
                  ),
                  child: child!,
                );
              },
            );

            if (picked != null && dialogContext.mounted) {
              setDialogState(() {
                selectedDob = DateTime(picked.year, picked.month, picked.day);
                errorMessage = '';
              });
            }
          }

          Future<void> pickAndCropChildImage(ImageSource source) async {
            try {
              final ImagePicker picker = ImagePicker();
              final XFile? pickedFile = await picker.pickImage(
                source: source,
                maxWidth: 512,
                maxHeight: 512,
                imageQuality: 80,
              );

              if (pickedFile == null) return;

              final Uint8List rawBytes = await pickedFile.readAsBytes();

              if (!dialogContext.mounted) return;

              final Uint8List? croppedBytes = await showDialog<Uint8List>(
                context: dialogContext,
                builder: (_) => _NativeCropDialog(imageBytes: rawBytes),
              );

              if (croppedBytes != null && dialogContext.mounted) {
                final base64String = base64Encode(croppedBytes);
                setDialogState(() {
                  selectedPhotoBytes = croppedBytes;
                  selectedPhotoBase64 = base64String;
                  errorMessage = '';
                });
              }
            } catch (e) {
              if (dialogContext.mounted) {
                setDialogState(() {
                  errorMessage = 'Error picking or cropping image: $e';
                });
              }
            }
          }

          void showChildImageSourceSheet() {
            showModalBottomSheet(
              context: dialogContext,
              backgroundColor: kWarmCream,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              ),
              builder: (sheetCtx) => SafeArea(
                child: Wrap(
                  children: [
                    ListTile(
                      leading: const Icon(
                        Icons.photo_library_outlined,
                        color: kDeepOlive,
                      ),
                      title: Text(
                        'Choose from Gallery',
                        style: GoogleFonts.sourceSans3(
                          color: kDeepOlive,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        pickAndCropChildImage(ImageSource.gallery);
                      },
                    ),
                    ListTile(
                      leading: const Icon(
                        Icons.camera_alt_outlined,
                        color: kDeepOlive,
                      ),
                      title: Text(
                        'Take a Photo',
                        style: GoogleFonts.sourceSans3(
                          color: kDeepOlive,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        pickAndCropChildImage(ImageSource.camera);
                      },
                    ),
                  ],
                ),
              ),
            );
          }

          final String dobLabel = selectedDob == null
              ? 'Select Date of Birth'
              : DateFormat('MMM d, yyyy').format(selectedDob!);

          return AlertDialog(
            backgroundColor: kWarmCream,
            title: Text(
              'Add New Warrior',
              style: GoogleFonts.sourceSans3(
                color: kDeepOlive,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: isSubmitting ? null : showChildImageSourceSheet,
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        CircleAvatar(
                          radius: 36,
                          backgroundColor: kDeepOlive.withOpacity(0.2),
                          backgroundImage: selectedPhotoBytes != null
                              ? MemoryImage(selectedPhotoBytes!)
                              : null,
                          child: selectedPhotoBytes == null
                              ? Icon(Icons.person, size: 40, color: kDeepOlive)
                              : null,
                        ),
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: kTerracotta,
                          child: const Icon(
                            Icons.camera_alt,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    selectedPhotoBytes == null
                        ? 'Tap to add profile picture'
                        : 'Tap to change or re-crop picture',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 12,
                      color: kDeepOlive.withOpacity(0.7),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: nameController,
                    enabled: !isSubmitting,
                    decoration: const InputDecoration(
                      labelText: 'Child Name',
                      hintText: 'Enter name',
                    ),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: isSubmitting ? null : pickDateOfBirth,
                    borderRadius: BorderRadius.circular(12),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Date of Birth',
                        suffixIcon: Icon(
                          Icons.calendar_today_rounded,
                          color: kDeepOlive.withOpacity(0.7),
                          size: 20,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: kDeepOlive.withOpacity(0.3)),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: const BorderSide(color: kTerracotta, width: 2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        dobLabel,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 15,
                          color: selectedDob == null
                              ? kDeepOlive.withOpacity(0.5)
                              : kDeepOlive,
                        ),
                      ),
                    ),
                  ),
                  if (errorMessage.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      errorMessage,
                      style: GoogleFonts.sourceSans3(
                        color: Colors.red,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed:
                    isSubmitting ? null : () => Navigator.pop(dialogContext),
                child: Text(
                  'Cancel',
                  style: GoogleFonts.sourceSans3(
                    color:
                        isSubmitting ? kDeepOlive.withOpacity(0.3) : kDeepOlive,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final name = nameController.text.trim();
                        final now = DateTime.now();

                        if (name.isEmpty ||
                            selectedDob == null ||
                            selectedDob!.isAfter(now) ||
                            selectedPhotoBase64 == null) {
                          setDialogState(() {
                            errorMessage = 'Please fill all the information';
                          });
                          return;
                        }

                        final calculatedAge =
                            _calculateAgeFromDob(selectedDob!, now: now);

                        final user = auth.currentUser;
                        if (user != null) {
                          setDialogState(() {
                            isSubmitting = true;
                            errorMessage = '';
                          });

                          try {
                            final parentDoc = await firestore
                                .collection('users')
                                .doc(user.uid)
                                .get();
                            final parentData = parentDoc.data();

                            String parentName = user.displayName ?? '';
                            if (parentName.isEmpty) {
                              parentName = parentData?['name'] ?? 'Parent';
                            }

                            final String parentPhone =
                                parentData?['parentPhone'] ??
                                    parentData?['phone'] ??
                                    parentData?['phoneNumber'] ??
                                    user.phoneNumber ??
                                    '';

                            final childDocRef =
                                firestore.collection('children').doc();
                            final String parentBranch =
                                parentData?['branch'] ?? '';

                            await childDocRef.set({
                              'id': childDocRef.id,
                              'parentId': user.uid,
                              'parentName': parentName,
                              'parentPhone': parentPhone,
                              'name': name,
                              'dateOfBirth': Timestamp.fromDate(selectedDob!),
                              'age': calculatedAge,
                              'branch': parentBranch,
                              'feeStatus': 'due',
                              'status': 'pending_coach_approval',
                              'currentCodeId': 'HrrpiYZBTzVGcipe9CSk',
                              'level': 1,
                              'lastSeenParentLevel': 1,
                              'lastSeenParentTrophies': [],
                              'codesCompleted': [],
                              'trophiesEarned': [],
                              'photoBase64': selectedPhotoBase64,
                              'lastActive': FieldValue.serverTimestamp(),
                              'createdAt': FieldValue.serverTimestamp(),
                            });

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Warrior registered! Awaiting coach approval.'),
                                  backgroundColor: kDeepOlive,
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() {
                                isSubmitting = false;
                                errorMessage = 'Failed to add warrior: $e';
                              });
                            }
                          }
                        }
                      },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kTerracotta,
                  foregroundColor: kWarmCream,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                ),
                child: isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor: AlwaysStoppedAnimation<Color>(kWarmCream),
                        ),
                      )
                    : const Text('Add Warrior'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;
    _ensureUserStreams(user?.uid);

    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: AppBar(
        backgroundColor: kWarmCream,
        elevation: 0,
        iconTheme: const IconThemeData(color: kDeepOlive),
        leading: IconButton(
          tooltip: 'Jr. Warriors Instagram',
          onPressed: () async {
            final Uri igUri = Uri.parse('https://www.instagram.com/jr.warriorpk');
            try {
              if (await canLaunchUrl(igUri)) {
                await launchUrl(igUri, mode: LaunchMode.externalApplication);
              } else {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Could not open Instagram link')),
                  );
                }
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Error launching Instagram: $e')),
                );
              }
            }
          },
          icon: SizedBox(
            width: 32,
            height: 32,
            child: Image.asset(
              'assets/images/instagram_logo.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              isAntiAlias: true,
              errorBuilder: (context, error, stackTrace) {
                return const Icon(
                  Icons.camera_alt_outlined,
                  color: kTerracotta,
                  size: 22,
                );
              },
            ),
          ),
        ),
        title: Text(
          'Parent Dashboard',
          style: GoogleFonts.sourceSans3(
            color: kDeepOlive,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          StreamBuilder<DocumentSnapshot>(
            stream: _userDocStream ?? const Stream<DocumentSnapshot>.empty(),
            builder: (context, userSnapshot) {
              final userData =
                  userSnapshot.data?.data() as Map<String, dynamic>?;
              final Timestamp? firestoreSeenTs =
                  userData?['lastNotificationsSeenAt'] as Timestamp?;
              final DateTime? firestoreSeen = firestoreSeenTs?.toDate();

              DateTime? effectiveLastSeen = firestoreSeen;
              if (_localLastNotificationsSeenAt != null &&
                  (effectiveLastSeen == null ||
                      _localLastNotificationsSeenAt!.isAfter(effectiveLastSeen))) {
                effectiveLastSeen = _localLastNotificationsSeenAt;
              }

              return StreamBuilder<QuerySnapshot>(
                stream: _noticesStream,
                builder: (context, snapshot) {
                  final notices =
                      (snapshot.hasData && snapshot.data!.docs.isNotEmpty)
                          ? snapshot.data!.docs
                              .map((d) => Notice.fromMap(
                                  d.id, d.data() as Map<String, dynamic>))
                              .toList()
                          : <Notice>[];

                  final int unreadCount = notices.where((n) {
                    if (effectiveLastSeen == null) return true;
                    if (n.createdAt == null) return false;
                    return n.createdAt!.isAfter(effectiveLastSeen);
                  }).length;

                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.notifications_none_rounded,
                          color: kDeepOlive,
                          size: 26,
                        ),
                        onPressed: () => _openNotificationsFeed(notices),
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFF3040),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: kWarmCream,
                                  width: 1.5,
                                ),
                              ),
                              constraints: const BoxConstraints(
                                minWidth: 18,
                                minHeight: 18,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                unreadCount > 9 ? '9+' : '$unreadCount',
                                style: GoogleFonts.sourceSans3(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  height: 1.1,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: user == null
          ? const Center(child: Text('Please sign in.'))
          : StreamBuilder<QuerySnapshot>(
              stream: _childrenStream,
              builder: (context, snapshot) {
                if (!snapshot.hasData &&
                    snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: kTerracotta),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return _buildEmptyState();
                }

                final childrenDocs = snapshot.data!.docs;
                _checkAndShowNewTrophyPopup(childrenDocs);

                final children = childrenDocs.map((doc) {
                  final data = doc.data() as Map<String, dynamic>;
                  return Child.fromMap(doc.id, data);
                }).toList();

                final Map<String, dynamic>? activeCoachNoteData = childrenDocs
                    .map((doc) => doc.data() as Map<String, dynamic>)
                    .firstWhere(
                      (data) {
                        final note = (data['coachNote'] ?? data['coach_note'])?.toString() ?? '';
                        return note.trim().isNotEmpty;
                      },
                      orElse: () => <String, dynamic>{},
                    );

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _buildRecentNotificationBanner(),
                    const SizedBox(height: 16),
                    _buildLeaderboardBanner(),
                    if (activeCoachNoteData != null && activeCoachNoteData.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _buildCoachNoteBanner(activeCoachNoteData),
                    ],
                    const SizedBox(height: 20),
                    _buildLevelChangeBannerSection(childrenDocs),
                    _buildWarriorsListSection(children, childrenDocs),
                    const SizedBox(height: 16),
                    _buildParentingArticlesBanner(childrenDocs),
                    const SizedBox(height: 20),
                    _buildAnalyticsCard(children),
                    const SizedBox(height: 20),
                    _buildEditorialLibraryBanner(),
                    const SizedBox(height: 20),
                    _buildEventsAndMomentsCards(),
                ],
              );
            },
          ),
    );
  }

  Widget _buildWarriorsListSection(
    List<Child> children,
    List<QueryDocumentSnapshot> childrenDocs,
  ) {
    return StreamBuilder<QuerySnapshot>(
      stream: _warriorCodesStream,
      builder: (context, codeSnapshot) {
        final Map<String, String> codeTitlesById = {};
        if (codeSnapshot.hasData) {
          for (final doc in codeSnapshot.data!.docs) {
            final data = doc.data() as Map<String, dynamic>;
            codeTitlesById[doc.id] = (data['title'] ?? 'Warrior Code').toString();
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your Warriors (${children.length})',
              style: GoogleFonts.sourceSans3(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
              ),
            ),
            const SizedBox(height: 10),
            ...List.generate(children.length, (index) {
              final child = children[index];
              final data = childrenDocs[index].data() as Map<String, dynamic>;
              final String? photoBase64 =
                  (data['photoBase64'] as String?) ?? (data['photoUrl'] as String?);
              final List completedCodes =
                  (data['codesCompleted'] as List?) ?? child.codesCompleted;
              final int storedLevel = int.tryParse('${data['level'] ?? 0}') ?? 0;
              final int level =
                  storedLevel > 0 ? storedLevel : 1 + (completedCodes.length ~/ 5);
              final bool isPendingApproval = child.status == 'pending_coach_approval';
              final String currentCodeId = (data['currentCodeId'] ?? '').toString();
              final String currentCodeLabel = isPendingApproval
                  ? 'Awaiting Coach Approval'
                  : (codeTitlesById[currentCodeId] ?? 'In Progress');
              final String tenureText = _formatWarriorTenureDays(
                data['approvedAt'],
                fallbackCreatedAt: data['createdAt'],
              );
              final String feeStatus =
                  (data['feeStatus'] ?? child.feeStatus ?? 'due').toString().toLowerCase();
              final bool isPaid = feeStatus == 'paid';
              final bool isBirthday = _isWarriorBirthdayToday(data);
              final Uint8List? warriorAvatarBytes = _decodeCachedBytes(photoBase64);

              _scheduleAgeSyncOnce(child.id, data);

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  gradient: isBirthday
                      ? const LinearGradient(
                          colors: [
                            Color(0xFFFCE7F3), // Soft pink
                            Color(0xFFE0F2FE), // Soft sky blue
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  color: isBirthday ? null : Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isBirthday
                        ? const Color(0xFFF472B6)
                        : kDeepOlive.withOpacity(0.12),
                    width: isBirthday ? 1.5 : 1,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      _openWarriorProfileSheet(
                        childId: child.id,
                        fallbackChild: child,
                        fallbackData: data,
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: kDeepOlive,
                            backgroundImage: warriorAvatarBytes != null
                                ? MemoryImage(warriorAvatarBytes)
                                : null,
                            child: warriorAvatarBytes == null
                                ? Text(
                                    child.name.isNotEmpty ? child.name[0].toUpperCase() : 'W',
                                    style: GoogleFonts.sourceSans3(
                                      color: kWarmCream,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 20,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        child.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: kDeepOlive,
                                        ),
                                      ),
                                    ),
                                    if (isBirthday) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withOpacity(0.85),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: const Color(0xFFF472B6),
                                          ),
                                        ),
                                        child: Text(
                                          '🎂 🎉',
                                          style: GoogleFonts.sourceSans3(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: const Color(0xFF9D174D),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  tenureText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 12,
                                    color: kDeepOlive.withOpacity(0.65),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isPendingApproval ? currentCodeLabel : 'Current: $currentCodeLabel',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: kTerracotta,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: level > 1 ? kTerracotta : Colors.grey.shade200,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  'Level $level',
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: level > 1 ? Colors.white : kDeepOlive,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isPaid ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isPaid ? 'Fee: PAID' : 'Fee: DUE',
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isPaid ? Colors.green.shade800 : Colors.red.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: kDeepOlive.withOpacity(0.45),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Widget _buildLeaderboardBanner() {
    return Card(
      color: const Color(0xFFFFFBEB),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFFDE68A), width: 1.5),
      ),
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const WarriorLeaderboardScreen(),
            ),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF08A),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFFACC15).withOpacity(0.5),
                      blurRadius: 8,
                      spreadRadius: 2,
                    ),
                  ],
                  border: Border.all(
                    color: const Color(0xFFEAB308),
                    width: 1.5,
                  ),
                ),
                child: const Icon(
                  Icons.emoji_events_rounded,
                  color: Color(0xFFCA8A04),
                  size: 26,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Warrior Leaderboard',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF78350F),
                      ),
                    ),
                    Text(
                      'Check rankings & top-performing warriors.',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios,
                color: Color(0xFF92400E),
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCoachNoteBanner(Map<String, dynamic> childData) {
    final String? coachNote = childData['coachNote'] ?? childData['coach_note'];

    if (coachNote == null || coachNote.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return Card(
      color: const Color(0xFFFFFBEB),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFFDE68A), width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF08A),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFEAB308), width: 1.5),
              ),
              child: const Icon(
                Icons.announcement_rounded,
                color: Color(0xFFCA8A04),
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Note From Coach!',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF78350F),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    coachNote,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 13,
                      color: const Color(0xFF92400E),
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentNotificationBanner() {
    return StreamBuilder<QuerySnapshot>(
      stream: _noticesStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          debugPrint('Notices banner stream error: ${snapshot.error}');
          return const SizedBox.shrink();
        }

        final docs = snapshot.data?.docs ?? const [];
        if (docs.isEmpty) {
          return const SizedBox.shrink();
        }

        final notices = docs
            .map((d) => Notice.fromMap(d.id, d.data() as Map<String, dynamic>))
            .toList()
          ..sort((a, b) {
            if (a.createdAt == null && b.createdAt == null) return 0;
            if (a.createdAt == null) return 1;
            if (b.createdAt == null) return -1;
            return b.createdAt!.compareTo(a.createdAt!);
          });

        final latestNotice = notices.first;
        final timeAgo = _getRelativeTime(latestNotice.createdAt);

        return Material(
          color: const Color(0xFFFFF8E1),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: () => _openNotificationsFeed(notices),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFFE082)),
              ),
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: const CircleAvatar(
                  backgroundColor: kTerracotta,
                  radius: 18,
                  child: Icon(Icons.campaign, color: Colors.white, size: 20),
                ),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: kTerracotta.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'LATEST ANNOUNCEMENT',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: kTerracotta,
                        ),
                      ),
                    ),
                    if (timeAgo.isNotEmpty)
                      Text(
                        timeAgo,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: kDeepOlive.withOpacity(0.55),
                        ),
                      ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        latestNotice.title,
                        style: GoogleFonts.sourceSans3(
                          fontWeight: FontWeight.bold,
                          color: kDeepOlive,
                          fontSize: 14,
                        ),
                      ),
                      Text(
                        latestNotice.content,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sourceSans3(
                          color: kDeepOlive.withOpacity(0.75),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                trailing: const Icon(
                  Icons.arrow_forward_ios,
                  size: 14,
                  color: kDeepOlive,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget buildWarriorRankBanner({
    required String warriorName,
    required int completedCodesCount,
  }) {
    final String safeName =
        warriorName.trim().isEmpty ? 'This warrior' : warriorName.trim();
    const int codesPerTier = 5;
    final int level = (1 + (completedCodesCount ~/ codesPerTier)).clamp(1, 5);
    final int remainder = completedCodesCount % codesPerTier;
    final int remainingInTier =
        remainder == 0 ? codesPerTier : (codesPerTier - remainder);
    final String codeWord = remainingInTier == 1 ? 'code' : 'codes';

    late final String heading;
    late final String subheading;

    switch (level) {
      case 1:
        heading = '🛡️ Level 1 - Recruit';
        subheading =
            '$safeName is a Recruit: just beginning their Warrior journey. Every great Warrior starts here. Complete $remainingInTier more $codeWord to earn Scout status.';
        break;
      case 2:
        heading = '🧭 Level 2 - Scout';
        subheading =
            '$safeName has risen to Scout: learning fast and growing braver every week. Complete $remainingInTier more $codeWord to earn Guardian status.';
        break;
      case 3:
        heading = '⚔️ Level 3 - Guardian';
        subheading =
            '$safeName is now a Guardian: strong, patient, and looking out for others. Halfway to Warrior. Complete $remainingInTier more $codeWord to earn Champion status.';
        break;
      case 4:
        heading = '🏆 Level 4 - Champion';
        subheading =
            '$safeName has become a Champion: one rank from the top, and it shows. Is regularly called for assisting in the class and cheering for their peers. Complete $remainingInTier more $codeWord to become a Jr. Warrior.';
        break;
      case 5:
      default:
        heading = '🌟 Level 5 - Warrior';
        subheading =
            '$safeName is a WARRIOR: the highest rank. They’ve lived all 20 codes. This is who they’ve become. They can stay on to learn how to be a leader and assist in classes and take on more challenges.';
        break;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFFDE68A),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: GoogleFonts.sourceSans3(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: const Color(0xFF78350F),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subheading,
            style: GoogleFonts.sourceSans3(
              fontSize: 13,
              height: 1.4,
              color: const Color(0xFF92400E),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWarriorProfileCard(Child child, Map<String, dynamic> childData) {
    final String parentName =
        childData['parentName'] ?? _auth.currentUser?.displayName ?? 'Parent';
    final String feeStatus =
        (childData['feeStatus'] ?? child.feeStatus ?? 'due').toString().toLowerCase();
    final String? photoBase64 =
        (childData['photoBase64'] as String?) ?? (childData['photoUrl'] as String?);
    final Uint8List? profilePhotoBytes = _decodeCachedBytes(photoBase64);
    final List completedCodes =
        (childData['codesCompleted'] as List?) ?? child.codesCompleted;
    final List rawTrophies =
        (childData['trophiesEarned'] as List?) ?? child.trophiesEarned;
    final isPaid = feeStatus == 'paid';
    final isPendingApproval = child.status == 'pending_coach_approval';
    final int storedLevel = int.tryParse('${childData['level'] ?? 0}') ?? 0;
    final int level =
        storedLevel > 0 ? storedLevel : 1 + (completedCodes.length ~/ 5);
    final String warriorTenureLabel = _formatWarriorTenureDays(
      childData['approvedAt'],
      fallbackCreatedAt: childData['createdAt'],
    );

    // Build coach-awarded trophies exclusively from rawTrophies (`trophiesEarned`).
    final Map<String, Map<String, String?>> uniqueTrophies = {};
    for (var item in rawTrophies) {
      if (item == null) continue;

      String title;
      String subtitle = 'Coach Award';
      String? imageUrl;

      if (item is Map) {
        title = (item['title'] ?? item['name'] ?? item['text'] ?? '')
            .toString()
            .trim();
        subtitle = (item['subtitle'] ??
                item['description'] ??
                item['subline'] ??
                'Coach Award')
            .toString()
            .trim();
        imageUrl = (item['imageUrl'] ?? item['iconUrl'])?.toString();
      } else {
        title = item.toString().trim();
      }

      if (title.isEmpty) continue;
      final key = title.toLowerCase();

      uniqueTrophies.putIfAbsent(
        key,
        () => {
          'title': title,
          'subtitle': subtitle.isNotEmpty ? subtitle : 'Coach Award',
          'imageUrl': imageUrl,
        },
      );
    }

    final trophyItems = uniqueTrophies.values.toList().reversed.toList();
    final totalTrophyCount = trophyItems.length;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: kDeepOlive.withOpacity(0.12)),
        boxShadow: [
          BoxShadow(
            color: kDeepOlive.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: kDeepOlive,
                backgroundImage: profilePhotoBytes != null
                    ? MemoryImage(profilePhotoBytes)
                    : null,
                child: profilePhotoBytes == null
                    ? Text(
                        child.name.isNotEmpty
                            ? child.name[0].toUpperCase()
                            : 'W',
                        style: GoogleFonts.sourceSans3(
                          color: kWarmCream,
                          fontWeight: FontWeight.bold,
                          fontSize: 26,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  child.name,
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                    color: kDeepOlive,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(4),
                                tooltip: 'Edit Warrior Profile',
                                icon: const Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: kTerracotta,
                                ),
                                onPressed: () => _showEditWarriorDialog(
                                  childId: child.id,
                                  currentName: child.name,
                                  dateOfBirth: childData['dateOfBirth'] ?? childData['dob'],
                                  currentPhotoBase64: photoBase64,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: level > 1
                                ? kTerracotta
                                : Colors.grey.shade300,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Level $level',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: level > 1 ? Colors.white : kDeepOlive,
                            ),
                          ),
                        ),
                        if (isPendingApproval) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: kTerracotta.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Awaiting Approval',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: kTerracotta,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      'Parent: $parentName',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        color: kDeepOlive.withOpacity(0.7),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: isPaid
                            ? const Color(0xFFE8F5E9)
                            : const Color(0xFFFFEBEE),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Fee Status: ${isPaid ? "PAID" : "DUE"}',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isPaid
                              ? Colors.green.shade800
                              : Colors.red.shade800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: kTerracotta.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        warriorTenureLabel,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: kTerracotta,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: kDeepOlive.withOpacity(0.15), height: 1),
          const SizedBox(height: 16),

          // --- WARRIOR RANK TIER BANNER ---
          buildWarriorRankBanner(
            warriorName: child.name,
            completedCodesCount: completedCodes.length,
          ),
          const SizedBox(height: 16),

          // --- COACH-AWARDED TROPHIES ONLY ---
          Text(
            'Awards & Trophies ($totalTrophyCount)',
            style: GoogleFonts.sourceSans3(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: kDeepOlive,
            ),
          ),
          const SizedBox(height: 12),
          totalTrophyCount == 0
              ? Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: Text(
                    'No coach awards earned yet.',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 13,
                      color: kDeepOlive.withOpacity(0.6),
                    ),
                  ),
                )
              : SizedBox(
                  height: 64,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: trophyItems.length,
                    itemBuilder: (context, index) {
                      final trophyItem = trophyItems[index];
                      final String trophyTitle = trophyItem['title']!;
                      final String trophySubtitle = trophyItem['subtitle']!;
                      final String? customImageUrl = trophyItem['imageUrl'];

                      return Container(
                        width: 220,
                        margin: const EdgeInsets.only(right: 10),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFFDE68A),
                            width: 1.5,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (customImageUrl != null &&
                                customImageUrl.isNotEmpty)
                              Image.network(
                                customImageUrl,
                                width: 24,
                                height: 24,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.military_tech,
                                  color: Color(0xFFD97706),
                                  size: 24,
                                ),
                              )
                            else
                              const Icon(
                                Icons.military_tech,
                                color: Color(0xFFD97706),
                                size: 24,
                              ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    trophyTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.sourceSans3(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: const Color(0xFF78350F),
                                    ),
                                  ),
                                  Text(
                                    trophySubtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 11,
                                      color: const Color(0xFF92400E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

          const SizedBox(height: 24),

          // --- CODE PROGRESS & HISTORY ---
          StreamBuilder<QuerySnapshot>(
            stream: _firestore.collection('warrior_codes').snapshots(),
            builder: (context, codesSnapshot) {
              return StreamBuilder<QuerySnapshot>(
                stream: _firestore
                    .collection('approvals_queue')
                    .where('childId', isEqualTo: child.id)
                    .snapshots(),
                builder: (context, approvalsSnapshot) {
                  final pendingCodeIds = <String>{};
                  final rejectedCodeIds = <String>{};
                  final approvedCodeIds = <String>{};

                  if (approvalsSnapshot.hasData) {
                    for (var doc in approvalsSnapshot.data!.docs) {
                      final data = doc.data() as Map<String, dynamic>;
                      final status =
                          (data['status'] ?? '').toString().toLowerCase();
                      final codeId = (data['codeId'] ?? '').toString();
                      if (codeId.isNotEmpty) {
                        if (status == 'pending') {
                          pendingCodeIds.add(codeId);
                        } else if (status == 'rejected') {
                          rejectedCodeIds.add(codeId);
                        } else if (status == 'approved') {
                          approvedCodeIds.add(codeId);
                        }
                      }
                    }
                  }

                  final List<QueryDocumentSnapshot> docs =
                      codesSnapshot.hasData
                          ? List<QueryDocumentSnapshot>.from(
                              codesSnapshot.data!.docs)
                          : <QueryDocumentSnapshot>[];

                  docs.sort((a, b) {
                    final orderA =
                        (a.data() as Map<String, dynamic>)['order'] ?? 0;
                    final orderB =
                        (b.data() as Map<String, dynamic>)['order'] ?? 0;
                    return orderA.compareTo(orderB);
                  });

                  int activeIndex = docs.indexWhere((doc) =>
                      !completedCodes.contains(doc.id) &&
                      !approvedCodeIds.contains(doc.id) &&
                      !pendingCodeIds.contains(doc.id) &&
                      !rejectedCodeIds.contains(doc.id));

                  if (activeIndex == -1 && docs.isNotEmpty) {
                    activeIndex = docs.length - 1;
                  }

                  int prevIndex = activeIndex - 1;
                  int currIndex = activeIndex;
                  int nextIndex = activeIndex + 1;

                  if (prevIndex < 0 && docs.length >= 3) {
                    prevIndex = 0;
                    currIndex = 1;
                    nextIndex = 2;
                  } else if (nextIndex >= docs.length && docs.length >= 3) {
                    nextIndex = docs.length - 1;
                    currIndex = docs.length - 2;
                    prevIndex = docs.length - 3;
                  }

                  final displayIndices = <int>[];
                  if (prevIndex >= 0 && prevIndex < docs.length) {
                    displayIndices.add(prevIndex);
                  }
                  if (currIndex >= 0 &&
                      currIndex < docs.length &&
                      !displayIndices.contains(currIndex)) {
                    displayIndices.add(currIndex);
                  }
                  if (nextIndex >= 0 &&
                      nextIndex < docs.length &&
                      !displayIndices.contains(nextIndex)) {
                    displayIndices.add(nextIndex);
                  }

                  if (displayIndices.length < 3) {
                    displayIndices.clear();
                    for (int i = 0; i < docs.length && i < 3; i++) {
                      displayIndices.add(i);
                    }
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Code Progress & History',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive,
                            ),
                          ),
                          TextButton(
                            onPressed: docs.isEmpty
                                ? null
                                : () {
                                    _showAllCodesModal(
                                      context: context,
                                      docs: docs,
                                      completedCodes: completedCodes,
                                      pendingCodeIds: pendingCodeIds,
                                      rejectedCodeIds: rejectedCodeIds,
                                      approvedCodeIds: approvedCodeIds,
                                      activeIndex: activeIndex,
                                      childId: child.id,
                                      childName: child.name,
                                    );
                                  },
                            child: Text(
                              'View All',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: kTerracotta,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (!codesSnapshot.hasData)
                        const Center(
                          child: CircularProgressIndicator(
                            color: kTerracotta,
                          ),
                        )
                      else if (docs.isEmpty)
                        const SizedBox.shrink()
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: displayIndices.length,
                          itemBuilder: (context, listIndex) {
                            final index = displayIndices[listIndex];
                            final doc = docs[index];
                            final codeData =
                                doc.data() as Map<String, dynamic>;
                            final codeId = doc.id;
                            final title =
                                codeData['title'] ?? 'Warrior Code';
                            final reward = codeData['milestoneReward'] ?? '';

                            final isCompleted =
                                completedCodes.contains(codeId) ||
                                    approvedCodeIds.contains(codeId);
                            final isPending = pendingCodeIds.contains(codeId);
                            final isRejected =
                                rejectedCodeIds.contains(codeId);
                            final isCurrent = !isCompleted &&
                                !isRejected &&
                                index == activeIndex;
                            final isUnlocked = isCompleted ||
                                isPending ||
                                isRejected ||
                                isCurrent;

                            Color cardBg = Colors.white;
                            Color borderColor = kDeepOlive.withOpacity(0.12);
                            Color statusBg = const Color(0xFFE8F5E9);
                            Color statusTextColor = Colors.green.shade700;
                            String statusText = 'Completed';
                            Widget leadingIcon = const CircleAvatar(
                              radius: 18,
                              backgroundColor: Color(0xFFE8F5E9),
                              child: Icon(
                                Icons.check_circle,
                                color: Colors.green,
                                size: 22,
                              ),
                            );

                            if (isCompleted) {
                              statusBg = const Color(0xFFE8F5E9);
                              statusTextColor = Colors.green.shade700;
                              statusText = 'Completed';
                              leadingIcon = const CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFFE8F5E9),
                                child: Icon(
                                  Icons.check_circle,
                                  color: Colors.green,
                                  size: 22,
                                ),
                              );
                            } else if (isRejected) {
                              borderColor = Colors.red.shade300;
                              statusBg = Colors.red.withOpacity(0.12);
                              statusTextColor = Colors.red.shade800;
                              statusText = 'Rejected (Please Redo)';
                              leadingIcon = CircleAvatar(
                                radius: 18,
                                backgroundColor: Colors.red.withOpacity(0.12),
                                child: Icon(
                                  Icons.error_outline,
                                  color: Colors.red.shade800,
                                  size: 20,
                                ),
                              );
                            } else if (isPending) {
                              borderColor = Colors.orange.shade300;
                              statusBg = Colors.orange.withOpacity(0.15);
                              statusTextColor = Colors.orange.shade800;
                              statusText = 'Pending Review';
                              leadingIcon = CircleAvatar(
                                radius: 18,
                                backgroundColor:
                                    Colors.orange.withOpacity(0.15),
                                child: Icon(
                                  Icons.hourglass_top,
                                  color: Colors.orange.shade800,
                                  size: 20,
                                ),
                              );
                            } else if (isCurrent) {
                              borderColor = kTerracotta;
                              statusBg = const Color(0xFFFDE8E4);
                              statusTextColor = kTerracotta;
                              statusText = 'In Progress (Active)';
                              leadingIcon = const CircleAvatar(
                                radius: 18,
                                backgroundColor: Color(0xFFFDE8E4),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  color: kTerracotta,
                                  size: 24,
                                ),
                              );
                            } else {
                              statusBg = Colors.grey.shade100;
                              statusTextColor = Colors.grey.shade600;
                              statusText = 'Locked';
                              leadingIcon = CircleAvatar(
                                radius: 18,
                                backgroundColor: Colors.grey.shade100,
                                child: Icon(
                                  Icons.lock_outline,
                                  color: Colors.grey.shade500,
                                  size: 20,
                                ),
                              );
                            }

                            return GestureDetector(
                              onTap: () {
                                if (!isUnlocked) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Complete previous Warrior Codes to unlock $title.',
                                      ),
                                      behavior: SnackBarBehavior.floating,
                                      duration: const Duration(seconds: 2),
                                    ),
                                  );
                                  return;
                                }

                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CodeDetailScreen(
                                      childId: child.id,
                                      codeId: codeId,
                                    ),
                                  ),
                                );
                              },
                              child: Opacity(
                                opacity: isUnlocked ? 1.0 : 0.6,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: borderColor,
                                      width: isCurrent ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      leadingIcon,
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              title,
                                              style: GoogleFonts.sourceSans3(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                                color: kDeepOlive,
                                              ),
                                            ),
                                            if (reward.isNotEmpty)
                                              Text(
                                                'Reward: $reward',
                                                style: GoogleFonts.sourceSans3(
                                                  fontSize: 12,
                                                  color: kDeepOlive
                                                      .withOpacity(0.65),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: statusBg,
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          statusText,
                                          style: GoogleFonts.sourceSans3(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                            color: statusTextColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEventsAndMomentsCards() {
    return StreamBuilder<QuerySnapshot>(
      stream: _eventsStream,
      builder: (context, eventsSnapshot) {
        final int eventsCount = eventsSnapshot.data?.docs.length ?? 0;

        return StreamBuilder<QuerySnapshot>(
          stream: _highlightsStream,
          builder: (context, highlightsSnapshot) {
            final int momentsCount = highlightsSnapshot.data?.docs.length ?? 0;

            return Row(
              children: [
                Expanded(
                  child: _buildDashboardFeatureCard(
                    title: 'Upcoming Events',
                    subtitle: 'Sessions & guest talks',
                    count: eventsCount,
                    icon: Icons.event_note_rounded,
                    accentColor: kDeepOlive,
                    onTap: _showUpcomingEventsSheet,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildDashboardFeatureCard(
                    title: 'Class Moments',
                    subtitle: 'Photos, clips & highlights',
                    count: momentsCount,
                    icon: Icons.photo_library_rounded,
                    accentColor: kTerracotta,
                    onTap: _showClassMomentsSheet,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDashboardFeatureCard({
    required String title,
    required String subtitle,
    required int count,
    required IconData icon,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    final bool isTerracotta = accentColor == kTerracotta;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isTerracotta
                  ? kTerracotta.withOpacity(0.28)
                  : kDeepOlive.withOpacity(0.16),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: isTerracotta
                          ? kTerracotta.withOpacity(0.12)
                          : kDeepOlive.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      icon,
                      color: accentColor,
                      size: 20,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isTerracotta
                          ? kTerracotta.withOpacity(0.12)
                          : kDeepOlive.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.sourceSans3(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  height: 1.2,
                  color: kDeepOlive,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 12,
                        color: kDeepOlive.withOpacity(0.6),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: isTerracotta
                        ? kTerracotta
                        : kDeepOlive.withOpacity(0.65),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showUpcomingEventsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (context, scrollController) {
            return StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('events').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: kTerracotta),
                  );
                }

                final docs = (snapshot.hasData && snapshot.data!.docs.isNotEmpty)
                    ? List<QueryDocumentSnapshot>.from(snapshot.data!.docs)
                    : <QueryDocumentSnapshot>[];

                docs.sort((a, b) {
                  final dataA = a.data() as Map<String, dynamic>;
                  final dataB = b.data() as Map<String, dynamic>;

                  final dateA = _parseArticleDate(
                          dataA['eventDate'] ?? dataA['createdAt']) ??
                      DateTime(0);
                  final dateB = _parseArticleDate(
                          dataB['eventDate'] ?? dataB['createdAt']) ??
                      DateTime(0);

                  return dateB.compareTo(dateA);
                });

                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: kDeepOlive.withOpacity(0.25),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Upcoming Events',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: kDeepOlive),
                            onPressed: () => Navigator.pop(sheetCtx),
                          ),
                        ],
                      ),
                      const Divider(height: 16),
                      Expanded(
                        child: docs.isEmpty
                            ? Center(
                                child: Text(
                                  'No scheduled upcoming events or guest sessions.',
                                  style: GoogleFonts.sourceSans3(
                                    color: kDeepOlive.withOpacity(0.6),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                itemCount: docs.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (context, index) {
                                  final doc = docs[index];
                                  final data =
                                      doc.data() as Map<String, dynamic>;
                                  final event =
                                      UpcomingEvent.fromMap(doc.id, data);
                                  final String postedDate = _formatPostedDate(
                                    data['eventDate'] ?? data['createdAt'],
                                  );

                                  return Material(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => _showEventDetailModal(
                                        event,
                                        postedDate: postedDate,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color:
                                                kDeepOlive.withOpacity(0.12),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                          vertical: 2,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: kTerracotta
                                                              .withOpacity(
                                                                  0.12),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                        ),
                                                        child: Text(
                                                          event.category
                                                              .toUpperCase(),
                                                          style: GoogleFonts
                                                              .sourceSans3(
                                                            fontSize: 10,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: kTerracotta,
                                                          ),
                                                        ),
                                                      ),
                                                      if (postedDate
                                                          .isNotEmpty) ...[
                                                        const SizedBox(
                                                            width: 6),
                                                        Text(
                                                          '• $postedDate',
                                                          style: GoogleFonts
                                                              .sourceSans3(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: kDeepOlive
                                                                .withOpacity(
                                                                    0.55),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    event.title,
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: kDeepOlive,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    event.description,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 13,
                                                      color: kDeepOlive
                                                          .withOpacity(0.7),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Icon(
                                              Icons.arrow_forward_ios_rounded,
                                              size: 15,
                                              color: kDeepOlive
                                                  .withOpacity(0.45),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showClassMomentsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          expand: false,
          builder: (context, scrollController) {
            return StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('highlights').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: kTerracotta),
                  );
                }

                final docs = snapshot.hasData
                    ? List<QueryDocumentSnapshot>.from(snapshot.data!.docs)
                    : <QueryDocumentSnapshot>[];

                docs.sort((a, b) {
                  final dataA = a.data() as Map<String, dynamic>;
                  final dataB = b.data() as Map<String, dynamic>;

                  final timeA = (dataA['createdAt'] is Timestamp)
                      ? (dataA['createdAt'] as Timestamp).toDate()
                      : DateTime(0);
                  final timeB = (dataB['createdAt'] is Timestamp)
                      ? (dataB['createdAt'] as Timestamp).toDate()
                      : DateTime(0);

                  return timeB.compareTo(timeA);
                });

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
                      child: Column(
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: kDeepOlive.withOpacity(0.25),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'Class Moments',
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      color: kDeepOlive,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: kDeepOlive.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      '${docs.length} posts',
                                      style: GoogleFonts.sourceSans3(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: kDeepOlive.withOpacity(0.7),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, color: kDeepOlive),
                                onPressed: () => Navigator.pop(sheetCtx),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: kDeepOlive.withOpacity(0.12)),
                    Expanded(
                      child: docs.isEmpty
                          ? Center(
                              child: Text(
                                'No class highlights or moment clips posted yet.',
                                style: GoogleFonts.sourceSans3(
                                  color: kDeepOlive.withOpacity(0.6),
                                ),
                              ),
                            )
                          : GridView.builder(
                              controller: scrollController,
                              padding: const EdgeInsets.all(2),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 2,
                                crossAxisSpacing: 2,
                                childAspectRatio: 1.0,
                              ),
                              itemCount: docs.length,
                              itemBuilder: (context, index) {
                                final data =
                                    docs[index].data() as Map<String, dynamic>;
                                final String photoBase64 =
                                    (data['photoBase64'] ?? '')
                                        .toString()
                                        .trim();
                                final String videoUrl =
                                    (data['videoUrl'] ?? '').toString().trim();

                                final bool hasVideo =
                                    (data['isVideo'] == true) ||
                                        videoUrl.isNotEmpty;
                                final bool isInstagramReel =
                                    videoUrl.isNotEmpty &&
                                        videoUrl
                                            .toLowerCase()
                                            .contains('instagram.com');

                                final Uint8List? imageBytes =
                                    _decodeCachedBytes(photoBase64);

                                return GestureDetector(
                                  onTap: () {
                                    _showInstagramMomentsFeedModal(
                                      docs: docs,
                                      initialIndex: index,
                                    );
                                  },
                                  child: Container(
                                    color: kDeepOlive.withOpacity(0.08),
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (imageBytes != null)
                                          Image.memory(
                                            imageBytes,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                            errorBuilder: (_, __, ___) =>
                                                const Center(
                                              child: Icon(
                                                Icons.broken_image,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          )
                                        else
                                          Container(
                                            color: kDeepOlive.withOpacity(0.88),
                                            child: Center(
                                              child: Icon(
                                                isInstagramReel
                                                    ? Icons.camera_alt_outlined
                                                    : Icons
                                                        .play_circle_fill_rounded,
                                                color: kWarmCream,
                                                size: 32,
                                              ),
                                            ),
                                          ),
                                        if (hasVideo)
                                          Positioned(
                                            top: 6,
                                            right: 6,
                                            child: Container(
                                              padding: const EdgeInsets.all(3),
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withOpacity(0.45),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Icon(
                                                isInstagramReel
                                                    ? Icons.movie_creation_outlined
                                                    : Icons.play_arrow_rounded,
                                                color: Colors.white,
                                                size: 16,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildEditorialLibraryBanner() {
    return Card(
      color: kDeepOlive,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const EditorialLibraryScreen(),
            ),
          );
        },
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kWarmCream.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.menu_book_rounded,
                  color: kWarmCream,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Articles & News',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kWarmCream,
                      ),
                    ),
                    Text(
                      'Read Newspapers on character, discipline & home focus.',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        color: kWarmCream.withOpacity(0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios,
                color: kWarmCream,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildParentingArticlesBanner(List<QueryDocumentSnapshot> childrenDocs) {
    final DateTime? startDate = _resolveParentStartDate(childrenDocs);

    return Card(
      color: kDeepOlive,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: InkWell(
        onTap: () => _showParentingArticlesSheet(startDate: startDate),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: kWarmCream.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.auto_stories_rounded,
                  color: kWarmCream,
                  size: 28,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Parenting a Warrior Articles',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kWarmCream,
                      ),
                    ),
                    Text(
                      'New article unlocks every 14 days as you grow with your warrior.',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        color: kWarmCream.withOpacity(0.8),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios,
                color: kWarmCream,
                size: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showParentingArticlesSheet({required DateTime? startDate}) {
    final int elapsedDays = _elapsedDaysSince(startDate);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (context, scrollController) {
            return StreamBuilder<QuerySnapshot>(
              stream: _firestore.collection('parenting_articles').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: kTerracotta),
                  );
                }

                final docs = List<QueryDocumentSnapshot>.from(snapshot.data?.docs ?? []);
                docs.sort((a, b) {
                  final mapA = a.data() as Map<String, dynamic>;
                  final mapB = b.data() as Map<String, dynamic>;
                  final orderA = int.tryParse('${mapA['order'] ?? 0}') ?? 0;
                  final orderB = int.tryParse('${mapB['order'] ?? 0}') ?? 0;
                  if (orderA != orderB) return orderA.compareTo(orderB);

                  final dateA = _parseArticleDate(mapA['createdAt']) ?? DateTime(2000);
                  final dateB = _parseArticleDate(mapB['createdAt']) ?? DateTime(2000);
                  return dateA.compareTo(dateB);
                });

                final int unlockedCount = docs.isEmpty
                    ? 0
                    : (1 + (elapsedDays ~/ 14)).clamp(1, docs.length);
                final bool allUnlocked = docs.isNotEmpty && unlockedCount >= docs.length;

                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade400,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Parenting a Warrior Articles',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: kDeepOlive),
                            onPressed: () => Navigator.pop(sheetCtx),
                          ),
                        ],
                      ),
                      Text(
                        'Article #1 starts unlocked. A new article unlocks every 14 days.',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 13,
                          color: kDeepOlive.withOpacity(0.7),
                        ),
                      ),
                      if (allUnlocked) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.emoji_events_rounded, color: kTerracotta, size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  "You're Now a True Warriors Parent",
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: const Color(0xFF78350F),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const Divider(height: 20),
                      Expanded(
                        child: docs.isEmpty
                            ? Center(
                                child: Text(
                                  'No parenting articles available yet.',
                                  style: GoogleFonts.sourceSans3(
                                    color: kDeepOlive.withOpacity(0.6),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                controller: scrollController,
                                itemCount: docs.length,
                                itemBuilder: (context, index) {
                                  final data = docs[index].data() as Map<String, dynamic>;
                                  final String title = (data['title'] ?? 'Parenting Article').toString();
                                  final String summary =
                                      (data['summary'] ?? data['subtitle'] ?? '').toString();
                                  final String body =
                                      (data['content'] ?? data['body'] ?? summary).toString();
                                    
                                  final String? photoBase64 =
                                      (data['photoBase64'] ?? data['imageBase64'] ?? data['imageUrl'])
                                          as String?;
                                  final String edition = (data['edition'] ?? '').toString();
                                  final String readTime = (data['readTime'] ?? '').toString();

                                  final bool isUnlocked = index == 0 || index < unlockedCount;
                                  final bool isNextToUnlock = !isUnlocked && index == unlockedCount;
                                  final int unlockDay = index * 14;
                                  final int daysLeft = (unlockDay - elapsedDays).clamp(1, 14);
                                  final String lockedSubtitle = isNextToUnlock
                                      ? 'Unlocks in $daysLeft ${daysLeft == 1 ? "day" : "days"}'
                                      : 'Locked';

                                  return Opacity(
                                    opacity: isUnlocked ? 1.0 : 0.65,
                                    child: Card(
                                      color: Colors.white,
                                      elevation: 0,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        side: BorderSide(
                                          color: isUnlocked
                                              ? kDeepOlive.withOpacity(0.14)
                                              : Colors.grey.shade300,
                                        ),
                                      ),
                                      child: ListTile(
                                        contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 8,
                                        ),
                                        leading: CircleAvatar(
                                          backgroundColor: isUnlocked
                                              ? kTerracotta.withOpacity(0.14)
                                              : Colors.grey.shade200,
                                          child: Icon(
                                            isUnlocked
                                                ? Icons.menu_book_rounded
                                                : Icons.lock_outline_rounded,
                                            color: isUnlocked ? kTerracotta : Colors.grey.shade600,
                                            size: 20,
                                          ),
                                        ),
                                        title: Text(
                                          'Article #${index + 1}: $title',
                                          style: GoogleFonts.sourceSans3(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            color: kDeepOlive,
                                          ),
                                        ),
                                        subtitle: Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text(
                                            isUnlocked
                                                ? (summary.isNotEmpty
                                                    ? summary
                                                    : 'Tap to read article')
                                                : lockedSubtitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.sourceSans3(
                                              fontSize: 12,
                                              fontWeight: isUnlocked
                                                  ? FontWeight.normal
                                                  : FontWeight.w600,
                                              color: isUnlocked
                                                  ? kDeepOlive.withOpacity(0.7)
                                                  : Colors.grey.shade600,
                                            ),
                                          ),
                                        ),
                                        trailing: Icon(
                                          isUnlocked
                                              ? Icons.arrow_forward_ios_rounded
                                              : Icons.lock_rounded,
                                          size: 16,
                                          color: isUnlocked
                                              ? kTerracotta
                                              : Colors.grey.shade500,
                                        ),
                                        onTap: () {
                                          if (!isUnlocked) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  isNextToUnlock
                                                      ? 'Article #${index + 1} unlocks in $daysLeft ${daysLeft == 1 ? "day" : "days"}.'
                                                      : 'Article #${index + 1} is locked.',
                                                ),
                                                behavior: SnackBarBehavior.floating,
                                                duration: const Duration(seconds: 2),
                                              ),
                                            );
                                            return;
                                          }

                                          _openArticleReaderDialog(
                                            issueNumber: index + 1,
                                            title: title,
                                            content: body,
                                            photoBase64: photoBase64,
                                            edition: edition,
                                            readTime: readTime,
                                          );
                                        },
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildParentingArticleImage(
    String? rawImage, {
    double? height,
    BoxFit fit = BoxFit.cover,
  }) {
    final cleanedSource = (rawImage ?? '').trim();
    if (cleanedSource.isEmpty) {
      return const SizedBox.shrink();
    }

    if (cleanedSource.startsWith('http://') ||
        cleanedSource.startsWith('https://')) {
      return Image.network(
        cleanedSource,
        width: double.infinity,
        height: height,
        fit: fit,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    }

    final Uint8List? bytes = _decodeCachedBytes(cleanedSource);
    if (bytes == null) return const SizedBox.shrink();
    return Image.memory(
      bytes,
      width: double.infinity,
      height: height,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }

  void _openFullScreenNetworkPhoto(String imageUrl) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.92),
      builder: (fullCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Center(
                  child: Image.network(
                    imageUrl,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.broken_image,
                      color: Colors.white,
                      size: 48,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 40,
              right: 16,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.pop(fullCtx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openArticleReaderDialog({
    required int issueNumber,
    required String title,
    required String content,
    String? photoBase64,
    String edition = '',
    String readTime = '',
  }) {
    final trimmedPhoto = (photoBase64 ?? '').trim();
    final hasPhoto = trimmedPhoto.isNotEmpty;
    final Uint8List? decodedBytes = _decodeCachedBytes(trimmedPhoto);
    final bool isNetworkUrl =
        trimmedPhoto.startsWith('http://') || trimmedPhoto.startsWith('https://');
    final bool canZoom = decodedBytes != null || isNetworkUrl;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (edition.isNotEmpty || readTime.isNotEmpty) ...[
              Text(
                [
                  if (edition.isNotEmpty) edition,
                  if (readTime.isNotEmpty) readTime,
                ].join(' • '),
                style: GoogleFonts.sourceSans3(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: kTerracotta,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Text(
              'Article #$issueNumber: $title',
              style: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
                fontSize: 19,
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hasPhoto) ...[
                GestureDetector(
                  onTap: !canZoom
                      ? null
                      : () {
                          if (decodedBytes != null) {
                            _openFullScreenPhoto(decodedBytes);
                          } else if (isNetworkUrl) {
                            _openFullScreenNetworkPhoto(trimmedPhoto);
                          }
                        },
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: _buildParentingArticleImage(
                          trimmedPhoto,
                          fit: BoxFit.fitWidth,
                        ),
                      ),
                      if (canZoom)
                        Container(
                          margin: const EdgeInsets.all(8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.65),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.zoom_in_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Zoom',
                                style: GoogleFonts.sourceSans3(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],
              Text(
                content.isNotEmpty ? content : 'No article text available.',
                style: GoogleFonts.sourceSans3(
                  fontSize: 15,
                  height: 1.5,
                  color: kDeepOlive.withOpacity(0.85),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Close',
              style: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                color: kTerracotta,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnalyticsCard(List<Child> children) {
    return StreamBuilder<QuerySnapshot>(
      stream: _warriorCodesStream,
      builder: (context, snapshot) {
        final totalAvailableCodes = snapshot.hasData ? snapshot.data!.docs.length : 1;
        final analytics = FamilyAnalytics.fromChildren(children, totalAvailableCodes);

        return Card(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: kDeepOlive.withOpacity(0.12)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Family Progress & Analytics',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: kDeepOlive,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: kTerracotta.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${(analytics.overallProgressPercentage * 100).toStringAsFixed(0)}% Mastered',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: kTerracotta,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: analytics.overallProgressPercentage,
                    minHeight: 10,
                    backgroundColor: kDeepOlive.withOpacity(0.08),
                    valueColor: const AlwaysStoppedAnimation<Color>(kTerracotta),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildStatColumn('Warriors', '${analytics.totalChildren}', Icons.groups),
                    _buildStatColumn('Codes Mastered', '${analytics.totalCodesCompleted}', Icons.verified),
                    _buildStatColumn('Trophies', '${analytics.totalTrophiesEarned}', Icons.emoji_events),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatColumn(String label, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, color: kDeepOlive, size: 22),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.sourceSans3(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: kDeepOlive,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.sourceSans3(
            fontSize: 12,
            color: kDeepOlive.withOpacity(0.65),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Color(0x14C85A32),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.face,
                size: 48,
                color: kTerracotta,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No warriors yet',
              style: GoogleFonts.sourceSans3(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Tap below to add your child to your dashboard.',
              textAlign: TextAlign.center,
              style: GoogleFonts.sourceSans3(
                fontSize: 14,
                color: kDeepOlive.withOpacity(0.65),
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _showAddChildDialog,
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Add Warrior'),
              style: ElevatedButton.styleFrom(
                backgroundColor: kDeepOlive,
                foregroundColor: kWarmCream,
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                minimumSize: const Size(180, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatPostedDate(dynamic rawTimestamp) {
  DateTime? date;
  if (rawTimestamp is Timestamp) {
    date = rawTimestamp.toDate();
  } else if (rawTimestamp is DateTime) {
    date = rawTimestamp;
  } else if (rawTimestamp is String) {
    date = DateTime.tryParse(rawTimestamp);
  }

  if (date == null) return '';

  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

class NotificationsFeedScreen extends StatelessWidget {
  final List<Notice> notices;

  const NotificationsFeedScreen({super.key, required this.notices});

  String _getRelativeTime(DateTime? timestamp) {
    if (timestamp == null) return '';

    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inSeconds < 60) {
      return 'Just now';
    } else if (difference.inMinutes < 60) {
      final mins = difference.inMinutes;
      return '$mins ${mins == 1 ? "min" : "mins"} ago';
    } else if (difference.inHours < 24) {
      final hours = difference.inHours;
      return '$hours ${hours == 1 ? "hour" : "hours"} ago';
    } else if (difference.inDays < 7) {
      final days = difference.inDays;
      return '$days ${days == 1 ? "day" : "days"} ago';
    } else {
      final weeks = (difference.inDays / 7).floor();
      return '$weeks ${weeks == 1 ? "week" : "weeks"} ago';
    }
  }

  @override
  Widget build(BuildContext context) {
    final sortedNotices = List<Notice>.from(notices)
      ..sort((a, b) {
        if (a.createdAt == null && b.createdAt == null) return 0;
        if (a.createdAt == null) return 1;
        if (b.createdAt == null) return -1;
        return b.createdAt!.compareTo(a.createdAt!);
      });

    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: AppBar(
        backgroundColor: kWarmCream,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: kDeepOlive),
          onPressed: () => Navigator.pop(context),
        ),
        centerTitle: true,
        title: Text(
          'Notifications',
          style: GoogleFonts.sourceSans3(
            fontWeight: FontWeight.bold,
            fontSize: 22,
            color: kDeepOlive,
          ),
        ),
      ),
      body: sortedNotices.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.notifications_none, size: 64, color: kDeepOlive.withOpacity(0.3)),
                  const SizedBox(height: 12),
                  Text(
                    'No notifications yet',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: kDeepOlive,
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: sortedNotices.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final notice = sortedNotices[index];
                final timeAgo = _getRelativeTime(notice.createdAt);

                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: kDeepOlive.withOpacity(0.12)),
                    boxShadow: [
                      BoxShadow(
                        color: kDeepOlive.withOpacity(0.02),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: kTerracotta.withOpacity(0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.campaign_rounded,
                          color: kTerracotta,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    notice.title,
                                    style: GoogleFonts.sourceSans3(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: kDeepOlive,
                                    ),
                                  ),
                                ),
                                if (timeAgo.isNotEmpty)
                                  Text(
                                    timeAgo,
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 12,
                                      color: kDeepOlive.withOpacity(0.5),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              notice.content,
                              style: GoogleFonts.sourceSans3(
                                fontSize: 14,
                                color: kDeepOlive.withOpacity(0.75),
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  }