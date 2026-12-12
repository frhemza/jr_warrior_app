import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../models/child.dart';
import '../../utils/base64_image_cache.dart';
import '../../utils/fcm_service.dart';
import '../../utils/firestore_live.dart';
import '../../widgets/cached_base64_image.dart';
import 'AdminWarriorLeaderboardScreen.dart';
import 'coach_invite_screen.dart';
import 'coach_navigation_screen.dart';
import 'coach_sent_notifications_screen.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);



class CoachDashboardScreen extends StatefulWidget {
  final ValueNotifier<CoachPostAction?>? postActionNotifier;

  const CoachDashboardScreen({super.key, this.postActionNotifier});

  @override
  State<CoachDashboardScreen> createState() => _CoachDashboardScreenState();
}

class _CoachDashboardScreenState extends State<CoachDashboardScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  final Map<String, ImageProvider> _avatarCache = {};

  static final TextStyle _sectionTitleStyle = GoogleFonts.sourceSans3(
    fontSize: 18,
    fontWeight: FontWeight.bold,
    color: kDeepOlive,
  );
  static final TextStyle _cardTitleStyle = GoogleFonts.sourceSans3(
    fontWeight: FontWeight.bold,
    fontSize: 16,
    height: 1.15,
    color: kDeepOlive,
  );
  static final TextStyle _cardSubStyle = GoogleFonts.sourceSans3(
    fontSize: 13,
    height: 1.2,
    color: kDeepOlive.withOpacity(0.7),
  );
  static final TextStyle _cardCodeStyle = GoogleFonts.sourceSans3(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: kTerracotta,
  );
  static final TextStyle _badgeStyle = GoogleFonts.sourceSans3(
    fontSize: 11,
    fontWeight: FontWeight.bold,
  );
  static final TextStyle _feeBadgeStyle = GoogleFonts.sourceSans3(
    fontSize: 10,
    fontWeight: FontWeight.bold,
  );

  DateTime? _parseWarriorDob(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  int _calculateAgeFromDob(DateTime dob, {DateTime? now}) {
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

  Future<void> _syncWarriorAgeIfBirthdayPassed({
    required String childId,
    required Map<String, dynamic> childData,
  }) async {
    final dob = _parseWarriorDob(childData['dateOfBirth'] ?? childData['dob']);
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

  bool _isWarriorBirthdayToday(Map<String, dynamic> childData, {DateTime? now}) {
    final dob = _parseWarriorDob(childData['dateOfBirth'] ?? childData['dob']);
    if (dob == null) return false;
    final current = now ?? DateTime.now();
    return current.month == dob.month && current.day == dob.day;
  }



  String? _filterBranch;
  int? _filterLevel;
  String _filterStagnation = 'all'; // 'all', 'stagnated', 'active'
  String? _filterCodeId;

  StreamSubscription<QuerySnapshot>? _codesSubscription;
  Map<String, String> _codeTitlesById = {};
  bool _isLoadingCodes = true;

  void _onPostActionChanged() {
    final action = widget.postActionNotifier?.value;
    if (action == null || !mounted) return;

    widget.postActionNotifier?.value = null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      switch (action) {
        case CoachPostAction.classMoment:
          _showAddHighlightDialog();
          break;
        case CoachPostAction.parentingArticle:
          _showPublishBiWeeklyArticleDialog();
          break;
        case CoachPostAction.childDevNews:
          _showPublishArticleDialog();
          break;
        case CoachPostAction.upcomingEvent:
          _showAddEventDialog();
          break;
        case CoachPostAction.announcement:
          _showPostNoticeDialog();
          break;
      }
    });
  }

  Future<void> _cleanupExpiredHighlights() async {
    try {
      final cutoff = Timestamp.fromDate(
        DateTime.now().subtract(const Duration(days: 30)),
      );
      final expiredSnap = await _firestore
          .collection('highlights')
          .where('createdAt', isLessThan: cutoff)
          .get();

      if (expiredSnap.docs.isEmpty) return;

      final batch = _firestore.batch();
      for (final doc in expiredSnap.docs) {
        final data = doc.data();
        final videoUrl = (data['videoUrl'] ?? '').toString().trim();
        if (videoUrl.contains('firebasestorage.googleapis.com')) {
          try {
            await FirebaseStorage.instance.refFromURL(videoUrl).delete();
          } catch (e) {
            debugPrint('Storage video cleanup skipped for ${doc.id}: $e');
          }
        }
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      debugPrint('Failed to clean up expired highlights: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _cleanupExpiredHighlights();
    widget.postActionNotifier?.addListener(_onPostActionChanged);
    _codesSubscription = _firestore
        .collection('warrior_codes')
        .snapshots()
        .listen(
      (snapshot) {
        final titles = <String, String>{};
        for (final doc in snapshot.docs) {
          final data = doc.data();
          final title = (data['title'] ?? '').toString().trim();
          if (title.isNotEmpty) {
            titles[doc.id.trim()] = title;
          }
        }
        if (mounted) {
          setState(() {
            _codeTitlesById = titles;
            _isLoadingCodes = false;
          });
        }
      },
      onError: (_) {
        if (mounted) {
          setState(() => _isLoadingCodes = false);
        }
      },
    );
  }

  @override
  void dispose() {
    widget.postActionNotifier?.removeListener(_onPostActionChanged);
    _codesSubscription?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String _getRelativeTime(DateTime? timestamp) {
    if (timestamp == null) return '';
    final now = DateTime.now();
    final difference = now.difference(timestamp);

    if (difference.inSeconds < 60) return 'Just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes}m ago';
    if (difference.inHours < 24) return '${difference.inHours}h ago';
    if (difference.inDays < 7) return '${difference.inDays}d ago';
    return '${(difference.inDays / 7).floor()}w ago';
  }

  void _showFullScreenImage(BuildContext context, String base64Image, String heroTag) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Dialog(
          backgroundColor: Colors.black,
          insetPadding: EdgeInsets.zero,
          child: Stack(
            alignment: Alignment.center,
            children: [
              InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Hero(
                  tag: heroTag,
                  child: CachedBase64Image(
                    source: base64Image,
                    fit: BoxFit.contain,
                    decodeWidth: 1080,
                    errorBuilder: (context, error, stackTrace) => const Center(
                      child: Text(
                        'Failed to load image',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 40,
                right: 20,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 30),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showNeedsANudgePopup() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          maxChildSize: 0.85,
          minChildSize: 0.4,
          expand: false,
          builder: (context, scrollController) {
            return FutureBuilder<List<QuerySnapshot>>(
              future: Future.wait([
                _firestore.collection('warrior_codes').get(),
                _firestore.collection('children').get(),
              ]),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: kTerracotta),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.isEmpty) {
                  return Center(
                    child: Text(
                      'No data available.',
                      style: GoogleFonts.sourceSans3(
                        color: kDeepOlive.withOpacity(0.6),
                      ),
                    ),
                  );
                }

                final codeDocs = snapshot.data![0].docs;
                final childDocs = snapshot.data![1].docs;

                final Map<String, List<String>> codeWarriors = {};
                for (var childDoc in childDocs) {
                  final data = childDoc.data() as Map<String, dynamic>;
                  final status = data['status'] ?? 'in_progress';
                  if (status == 'pending_coach_approval') continue;

                  final currentCodeId = (data['currentCodeId'] ?? '').toString();
                  final warriorName = (data['name'] ?? 'Warrior').toString();

                  if (currentCodeId.isNotEmpty) {
                    codeWarriors.putIfAbsent(currentCodeId, () => []).add(warriorName);
                  }
                }

                final sortedCodes = List<QueryDocumentSnapshot>.from(codeDocs);
                sortedCodes.sort((a, b) {
                  final orderA = (a.data() as Map<String, dynamic>)['order'] ?? 0;
                  final orderB = (b.data() as Map<String, dynamic>)['order'] ?? 0;
                  return orderA.compareTo(orderB);
                });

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
                      Text(
                        'Code Progress',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: kDeepOlive,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'See which warriors are currently on each code.',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 13,
                          color: kDeepOlive.withOpacity(0.7),
                        ),
                      ),
                      const Divider(height: 24),
                      Expanded(
                        child: sortedCodes.isEmpty
                            ? Center(
                                child: Text(
                                  'No warrior codes found.',
                                  style: GoogleFonts.sourceSans3(
                                    color: kDeepOlive.withOpacity(0.6),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                controller: scrollController,
                                itemCount: sortedCodes.length,
                                itemBuilder: (context, index) {
                                  final codeDoc = sortedCodes[index];
                                  final codeData =
                                      codeDoc.data() as Map<String, dynamic>;
                                  final codeId = codeDoc.id;
                                  final title = codeData['title'] ?? 'Warrior Code';

                                  final warriorsAtCode =
                                      codeWarriors[codeId] ?? const <String>[];
                                  final warriorCount = warriorsAtCode.length;

                                  return Card(
                                    color: Colors.white,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                        color: kDeepOlive.withOpacity(0.12),
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  title,
                                                  style: GoogleFonts.sourceSans3(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                    color: kDeepOlive,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: warriorCount > 0
                                                      ? kTerracotta.withOpacity(0.1)
                                                      : Colors.grey.withOpacity(0.1),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  '$warriorCount ${warriorCount == 1 ? "warrior" : "warriors"}',
                                                  style: GoogleFonts.sourceSans3(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                    color: warriorCount > 0
                                                        ? kTerracotta
                                                        : Colors.grey.shade700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          if (warriorCount == 0)
                                            Text(
                                              'No warriors currently at this code.',
                                              style: GoogleFonts.sourceSans3(
                                                fontSize: 13,
                                                color: kDeepOlive.withOpacity(0.5),
                                                fontStyle: FontStyle.italic,
                                              ),
                                            )
                                          else ...[
                                            Text(
                                              'Warriors at this Code:',
                                              style: GoogleFonts.sourceSans3(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: kTerracotta,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            ...warriorsAtCode.map(
                                              (warriorName) => Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 12,
                                                  bottom: 3,
                                                ),
                                                child: Text(
                                                  warriorName,
                                                  style: GoogleFonts.sourceSans3(
                                                    fontSize: 13,
                                                    color: kDeepOlive
                                                        .withOpacity(0.85),
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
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

  void _showCoachEditWarriorDialog({
    required String childId,
    required String currentName,
    required dynamic currentAge,
    required String currentStatus,
    required String currentBranch,
  }) {
    final nameController = TextEditingController(text: currentName);
    final ageController = TextEditingController(text: currentAge?.toString() ?? '');
    String selectedStatus = currentStatus;
    
    // Define available branches or retrieve them dynamically if needed
    final List<String> availableBranches = ['Tipu Sultan', 'FPS Muhammad Ali Society', 'FPS Defense'];
    String selectedBranch = availableBranches.contains(currentBranch) 
        ? currentBranch 
        : (availableBranches.isNotEmpty ? availableBranches.first : '');

    bool isSaving = false;
  
    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return PopScope(
            canPop: !isSaving,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(
                'Edit Warrior Profile',
                style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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
                    const SizedBox(height: 12),
                    TextField(
                      controller: ageController,
                      enabled: !isSaving,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Age',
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
                    const SizedBox(height: 12),
                    // Branch Dropdown Selector
                    DropdownButtonFormField<String>(
                      value: availableBranches.contains(selectedBranch) ? selectedBranch : null,
                      dropdownColor: kWarmCream,
                      decoration: InputDecoration(
                        labelText: 'Branch',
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
                      items: availableBranches.map((branch) {
                        return DropdownMenuItem(
                          value: branch,
                          child: Text(branch, style: GoogleFonts.sourceSans3(color: kDeepOlive)),
                        );
                      }).toList(),
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) setDialogState(() => selectedBranch = val);
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: ['in_progress', 'pending_coach_approval', 'stagnated'].contains(selectedStatus)
                          ? selectedStatus
                          : 'in_progress',
                      dropdownColor: kWarmCream,
                      decoration: InputDecoration(
                        labelText: 'Status',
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
                      items: const [
                        DropdownMenuItem(value: 'in_progress', child: Text('Active (In Progress)')),
                        DropdownMenuItem(value: 'pending_coach_approval', child: Text('Pending Approval')),
                        DropdownMenuItem(value: 'stagnated', child: Text('Stagnated')),
                      ],
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) setDialogState(() => selectedStatus = val);
                            },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                  child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final newName = nameController.text.trim();
                          final newAge = int.tryParse(ageController.text.trim()) ?? 0;

                          if (newName.isNotEmpty) {
                            setDialogState(() => isSaving = true);
                            try {
                              await _firestore.collection('children').doc(childId).update({
                                'name': newName,
                                'age': newAge,
                                'branch': selectedBranch, // Updated branch saved to Firestore
                                'status': selectedStatus,
                                'updatedAt': FieldValue.serverTimestamp(),
                              });
                              if (dialogCtx.mounted) {
                                Navigator.pop(dialogCtx);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Warrior profile updated successfully!')),
                                );
                              }
                            } catch (e) {
                              if (dialogCtx.mounted) {
                                setDialogState(() => isSaving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Failed to update: $e'), backgroundColor: Colors.red),
                                );
                              }
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: kWarmCream),
                        )
                      : const Text('Save Changes'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showAssignParentDialog({
    required String childId,
  }) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Assign / Change Parent',
          style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: StreamBuilder<QuerySnapshot>(
            stream: FirestoreLive.query(
              'users.role.parent',
              () => _firestore.collection('users').where('role', isEqualTo: 'parent'),
            ),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator(color: kTerracotta));
              }

              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'No registered parent accounts found in system.',
                    style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7)),
                  ),
                );
              }

              final parents = snapshot.data!.docs;

              return ListView.separated(
                shrinkWrap: true,
                itemCount: parents.length,
                separatorBuilder: (_, __) => Divider(color: kDeepOlive.withOpacity(0.1)),
                itemBuilder: (context, index) {
                  final parentDoc = parents[index];
                  final pData = parentDoc.data() as Map<String, dynamic>;
                  final pName = pData['name'] ?? pData['email'] ?? 'Parent';
                  final pUid = parentDoc.id;

                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      pName,
                      style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
                    ),
                    subtitle: Text(
                      pData['email'] ?? '',
                      style: GoogleFonts.sourceSans3(fontSize: 12, color: kDeepOlive.withOpacity(0.6)),
                    ),
                    trailing: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: kTerracotta.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.person_add_alt_1, color: kTerracotta, size: 20),
                    ),
                    onTap: () async {
                      await _firestore.collection('children').doc(childId).update({
                        'parentId': pUid,
                        'parentName': pName,
                        'updatedAt': FieldValue.serverTimestamp(),
                      });
                      if (dialogCtx.mounted) {
                        Navigator.pop(dialogCtx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Assigned warrior to $pName!')),
                        );
                      }
                    },
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive)),
          ),
        ],
      ),
    );
  }

  void _confirmRemoveWarrior({
    required String childId,
    required String warriorName,
  }) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Remove Warrior?',
          style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: Colors.red.shade800),
        ),
        content: Text(
          'Are you sure you want to remove "$warriorName" from the tribe? This operation cannot be undone.',
          style: GoogleFonts.sourceSans3(color: kDeepOlive, fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade800,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              await _firestore.collection('children').doc(childId).delete();
              if (dialogCtx.mounted) {
                Navigator.pop(dialogCtx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Removed $warriorName from Tribe.')),
                );
              }
            },
            child: const Text('Remove'),
          ),
        ],
      ),
    );
  }

  void _approveWarriorRegistration(String childId) async {
    try {
      await _firestore.collection('children').doc(childId).update({
        'status': 'in_progress',
        'approvedAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Warrior approved and added to Tribe!'),
            backgroundColor: kDeepOlive,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error approving warrior: $e'),
            backgroundColor: kTerracotta,
          ),
        );
      }
    }
  }

  void _rejectWarriorRegistration(String childId) async {
    try {
      await _firestore.collection('children').doc(childId).delete();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Warrior registration declined.'),
            backgroundColor: kTerracotta,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error declining registration: $e'),
            backgroundColor: kTerracotta,
          ),
        );
      }
    }
  }

  Future<void> _revokeApprovedCode({
    required String childId,
    required String codeId,
    required String codeTitle,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: kWarmCream,
        title: Text(
          'Revoke Approved Code?',
          style: GoogleFonts.sourceSans3(
            color: kDeepOlive,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          'Are you sure you want to revoke "$codeTitle" for this warrior? It will lock the code again for the warrior until re-submitted.',
          style: GoogleFonts.sourceSans3(color: kDeepOlive),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade800),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Revoke Code', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      final childRef = _firestore.collection('children').doc(childId);
      String parentId = '';
      String childName = 'Warrior';
      int? previousLevel;
      int? nextLevel;

      await _firestore.runTransaction((transaction) async {
        final childSnap = await transaction.get(childRef);
        if (!childSnap.exists) return;

        final data = childSnap.data() as Map<String, dynamic>;
        parentId = (data['parentId'] ?? '').toString().trim();
        final rawName = (data['name'] ?? '').toString().trim();
        if (rawName.isNotEmpty) childName = rawName;
        previousLevel = (data['level'] as num?)?.toInt() ?? 1;

        final targetId = codeId.trim();

        final Set<String> uniqueCompletedCodes = (data['codesCompleted'] as List? ?? [])
            .map((e) => e.toString().trim())
            .where((id) => id.isNotEmpty && id != targetId)
            .toSet();

        final List<String> updatedCodes = uniqueCompletedCodes.toList();
        final int updatedLevel = 1 + (updatedCodes.length ~/ 5);
        nextLevel = updatedLevel;

        transaction.update(childRef, {
          'codesCompleted': updatedCodes,
          'level': updatedLevel,
          'currentCodeId': codeId,
          'lastActive': FieldValue.serverTimestamp(),
        });
      });

      if (parentId.isNotEmpty &&
          previousLevel != null &&
          nextLevel != null &&
          previousLevel != nextLevel) {
        try {
          await FcmService.sendLevelChangeNotification(
            parentId: parentId,
            childName: childName,
            oldLevel: 'Level $previousLevel',
            newLevel: 'Level $nextLevel',
          );
        } catch (e) {
          debugPrint('Error sending level change push on revoke: $e');
        }
      }

      final approvalDocs = await _firestore
          .collection('approvals_queue')
          .where('childId', isEqualTo: childId)
          .where('codeId', isEqualTo: codeId)
          .get();

      for (final doc in approvalDocs.docs) {
        await doc.reference.update({
          'status': 'rejected',
          'revokedAt': FieldValue.serverTimestamp(),
          'rejectionReason': 'Revoked by coach from warrior profile dialog',
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Revoked "$codeTitle". Code is now relocked.'),
            backgroundColor: kTerracotta,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error revoking code: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showFilterDialog() {
    String? tempBranch = _filterBranch;
    int? tempLevel = _filterLevel;
    String tempStagnation = _filterStagnation;
    String? tempCodeId = _filterCodeId;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Filter Warriors',
                          style: GoogleFonts.sourceSans3(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: kDeepOlive,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _filterBranch = null;
                              _filterLevel = null;
                              _filterStagnation = 'all';
                              _filterCodeId = null;
                            });
                            Navigator.pop(context);
                          },
                          child: Text(
                            'Reset All',
                            style: GoogleFonts.sourceSans3(color: kTerracotta),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    
                    // Branch Filter
                    Text('Branch', style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: tempBranch,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                      hint: const Text('All Branches'),
                      items: const [
                        DropdownMenuItem(value: null, child: Text('All Branches')),
                        DropdownMenuItem(value: 'Tipu Sultan', child: Text('Tipu Sultan')),
                        DropdownMenuItem(value: 'FPS Muhammad Ali Society', child: Text('FPS Muhammad Ali Society')),
                        DropdownMenuItem(value: 'FPS Defense', child: Text('FPS Defense')),
                      ],
                      onChanged: (val) => setModalState(() => tempBranch = val),
                    ),
                    const SizedBox(height: 16),

                    // Level Filter
                    Text('Level', style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      value: tempLevel,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                      hint: const Text('All Levels'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('All Levels')),
                        ...List.generate(10, (index) => DropdownMenuItem(value: index, child: Text('Level $index'))),
                      ],
                      onChanged: (val) => setModalState(() => tempLevel = val),
                    ),
                    const SizedBox(height: 16),

                    // Stagnation Status Filter
                    Text('Activity Status', style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: tempStagnation,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All Warriors')),
                        DropdownMenuItem(value: 'stagnated', child: Text('Stagnated / Inactive (7+ days)')),
                        DropdownMenuItem(value: 'active', child: Text('Active Only')),
                      ],
                      onChanged: (val) => setModalState(() => tempStagnation = val ?? 'all'),
                    ),
                    const SizedBox(height: 24),

                    // Apply Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kTerracotta,
                          foregroundColor: kWarmCream,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          setState(() {
                            _filterBranch = tempBranch;
                            _filterLevel = tempLevel;
                            _filterStagnation = tempStagnation;
                            _filterCodeId = tempCodeId;
                          });
                          Navigator.pop(context);
                        },
                        child: Text('Apply Filters', style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showWarriorProfileDialog(Child child, Map<String, dynamic> childData) {
    final String? photoBase64 = childData['photoBase64'] as String?;
    final String parentName = childData['parentName'] ?? 'Parent';
    final List completedCodes = (childData['codesCompleted'] as List?) ?? [];
    final List customTrophies = (childData['trophiesEarned'] as List?) ?? [];
    final String currentCodeId = childData['currentCodeId'] ?? '';
    final branch = childData['branch'] ?? 'No Branch Assigned';
    final bool isBirthday = _isWarriorBirthdayToday(childData);
    final DateTime? dob =
        _parseWarriorDob(childData['dateOfBirth'] ?? childData['dob']);
    final int displayAge = dob != null ? _calculateAgeFromDob(dob) : child.age;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          expand: false,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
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
                  Container(
                    padding:
                        isBirthday ? const EdgeInsets.all(14) : EdgeInsets.zero,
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
                      borderRadius: BorderRadius.circular(18),
                      border: isBirthday
                          ? Border.all(
                              color: const Color(0xFFF472B6),
                              width: 1.5,
                            )
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isBirthday) ...[
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.85),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFF472B6),
                              ),
                            ),
                            child: Text(
                              '🎂 Its ${child.name} \'s Birthday! 🎉',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF9D174D),
                              ),
                            ),
                          ),
                        ],
                        Row(
                          children: [
                            GestureDetector(
                              onTap: (photoBase64 != null &&
                                      photoBase64.isNotEmpty)
                                  ? () => _showFullScreenImage(
                                        context,
                                        photoBase64,
                                        'profile_${child.id}',
                                      )
                                  : null,
                              child: Hero(
                                tag: 'profile_${child.id}',
                                child: CircleAvatar(
                                  radius: 36,
                                  backgroundColor: kDeepOlive,
                                  backgroundImage:
                                      Base64ImageCache.provider(photoBase64),
                                  child: (photoBase64 == null ||
                                          photoBase64.isEmpty)
                                      ? Text(
                                          child.name.isNotEmpty
                                              ? child.name[0].toUpperCase()
                                              : 'W',
                                          style: GoogleFonts.sourceSans3(
                                            color: kWarmCream,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 28,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          child.name,
                                          style: GoogleFonts.sourceSans3(
                                            fontSize: 22,
                                            fontWeight: FontWeight.bold,
                                            color: kDeepOlive,
                                          ),
                                        ),
                                      ),
                                      if (isBirthday) ...[
                                        const SizedBox(width: 6),
                                        const Text(
                                          '🎂 🎉',
                                          style: TextStyle(fontSize: 16),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    'Parent: $parentName',
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 14,
                                      color: kDeepOlive.withOpacity(0.75),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Age: $displayAge years old',
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 13,
                                      color: const Color(0xFF1A2F25)
                                          .withOpacity(0.7),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Branch: $branch',
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 13,
                                      color: const Color(0xFFC85A32),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  ElevatedButton.icon(
                                    onPressed: () async {
                                      final parentPhone =
                                          childData['parentPhone']?.toString() ??
                                              '';
                                      if (parentPhone.isEmpty) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Parent phone number not available',
                                            ),
                                          ),
                                        );
                                        return;
                                      }
                                      final cleanPhone = parentPhone
                                          .replaceAll(RegExp(r'[^\d+]'), '');
                                      final whatsappUrl =
                                          Uri.parse('https://wa.me/$cleanPhone');

                                      if (await canLaunchUrl(whatsappUrl)) {
                                        await launchUrl(
                                          whatsappUrl,
                                          mode: LaunchMode.externalApplication,
                                        );
                                      } else {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Could not open WhatsApp',
                                              ),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                    icon: const Icon(Icons.chat, size: 16),
                                    label: const Text('Contact Parent'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kDeepOlive,
                                      foregroundColor: kWarmCream,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: child.feeStatus.toLowerCase() ==
                                              'paid'
                                          ? Colors.green.withOpacity(0.15)
                                          : kTerracotta.withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Fee Status: ${child.feeStatus.toUpperCase()}',
                                      style: GoogleFonts.sourceSans3(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: child.feeStatus.toLowerCase() ==
                                                'paid'
                                            ? Colors.green.shade800
                                            : kTerracotta,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  buildWarriorRankBanner(
                    warriorName: child.name,
                    completedCodesCount: completedCodes.length,
                  ),
                  const Divider(height: 32),
                  Text(
                    'Awards & Trophies (${customTrophies.length})',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: kDeepOlive,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (customTrophies.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kDeepOlive.withOpacity(0.12)),
                      ),
                      child: Text(
                        'No awards earned yet.',
                        style: GoogleFonts.sourceSans3(
                          color: kDeepOlive.withOpacity(0.6),
                          fontSize: 13,
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      height: 70,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        itemCount: customTrophies.length,
                        itemBuilder: (context, index) {
                          final trophyName =
                              customTrophies.reversed.toList()[index].toString();
                          return Container(
                            width: 170,
                            margin: const EdgeInsets.only(right: 10),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: Colors.amber.shade400,
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.military_tech,
                                  color: Colors.amber,
                                  size: 22,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        trophyName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.sourceSans3(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: Colors.brown.shade900,
                                        ),
                                      ),
                                      Text(
                                        'Coach Award',
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 11,
                                          color: Colors.brown.shade700,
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
                  Text(
                    'Code Progress & History',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: kDeepOlive,
                    ),
                  ),
                  const SizedBox(height: 10),
                  StreamBuilder<QuerySnapshot>(
                    stream: FirestoreLive.query(
                      'warrior_codes',
                      () => _firestore.collection('warrior_codes'),
                    ),
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return const Center(
                          child: CircularProgressIndicator(color: kTerracotta),
                        );
                      }

                      final docs = List<QueryDocumentSnapshot>.from(snapshot.data!.docs);
                      docs.sort((a, b) {
                        final orderA = ((a.data() as Map<String, dynamic>)['order'] as num?) ?? 0;
                        final orderB = ((b.data() as Map<String, dynamic>)['order'] as num?) ?? 0;
                        return orderA.compareTo(orderB);
                      });

                      return ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final doc = docs[index];
                          final data = doc.data() as Map<String, dynamic>;
                          final codeId = doc.id;
                          final title = data['title'] ?? 'Warrior Code';
                          final isCompleted = completedCodes.contains(codeId);
                          final isCurrent = codeId == currentCodeId;

                          Color statusColor = Colors.grey;
                          IconData statusIcon = Icons.lock_outline;
                          String statusLabel = 'Locked';

                          if (isCompleted) {
                            statusColor = Colors.green;
                            statusIcon = Icons.check_circle;
                            statusLabel = 'Completed';
                          } else if (isCurrent) {
                            statusColor = kTerracotta;
                            statusIcon = Icons.play_circle_fill;
                            statusLabel = 'In Progress (Active)';
                          }

                          return Card(
                            color: Colors.white,
                            margin: const EdgeInsets.only(bottom: 8),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isCurrent
                                    ? kTerracotta
                                    : kDeepOlive.withOpacity(0.12),
                                width: isCurrent ? 1.5 : 1,
                              ),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: statusColor.withOpacity(0.15),
                                child: Icon(
                                  statusIcon,
                                  color: statusColor,
                                  size: 22,
                                ),
                              ),
                              title: Text(
                                title,
                                style: GoogleFonts.sourceSans3(
                                  fontWeight: FontWeight.bold,
                                  color: kDeepOlive,
                                ),
                              ),
                              subtitle: Text(
                                'Reward: ${data['milestoneReward'] ?? "Stripe"}',
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 12,
                                  color: kDeepOlive.withOpacity(0.7),
                                ),
                              ),
                              trailing: isCompleted
                                  ? TextButton.icon(
                                      style: TextButton.styleFrom(
                                        foregroundColor: Colors.red,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                      ),
                                      icon: const Icon(
                                        Icons.undo_rounded,
                                        size: 16,
                                        color: Colors.red,
                                      ),
                                      label: Text(
                                        'Revoke',
                                        style: GoogleFonts.sourceSans3(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                          color: Colors.red,
                                        ),
                                      ),
                                      onPressed: () {
                                        Navigator.pop(sheetCtx);
                                        _revokeApprovedCode(
                                          childId: child.id,
                                          codeId: codeId,
                                          codeTitle: title,
                                        );
                                      },
                                    )
                                  : Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: statusColor.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        statusLabel,
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: statusColor,
                                        ),
                                      ),
                                    ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showPostOptionsModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Create & Post',
                style: GoogleFonts.sourceSans3(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: kDeepOlive,
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.campaign, color: kTerracotta),
                title: Text(
                  'Announcement',
                  style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
                ),
                subtitle: Text('Post notice to parent dashboard', style: GoogleFonts.sourceSans3()),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showPostNoticeDialog();
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.article, color: kTerracotta),
                title: Text(
                  'Articles & News',
                  style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
                ),
                subtitle: Text('Publish Newspapers to Parenting Editorial Library', style: GoogleFonts.sourceSans3()),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showPublishArticleDialog();
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.menu_book_rounded, color: kTerracotta),
                title: Text(
                  'Parenting a Warrior Article',
                  style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
                ),
                subtitle: Text('Publish parenting a warrior articles (every 2 weeks)', style: GoogleFonts.sourceSans3()),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showPublishBiWeeklyArticleDialog();
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.video_library, color: kTerracotta),
                title: Text(
                  'Class Moment / Highlight',
                  style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
                ),
                subtitle: Text('Share training video or media moment', style: GoogleFonts.sourceSans3()),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showAddHighlightDialog();
                },
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.event, color: kTerracotta),
                title: Text(
                  'Upcoming Event / Guest Session',
                  style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
                ),
                subtitle: Text('Schedule special sessions or guest coaches', style: GoogleFonts.sourceSans3()),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showAddEventDialog();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPostNoticeDialog() {
    final titleController = TextEditingController();
    final contentController = TextEditingController();
    bool isPosting = false;
    String? validationError;

    showDialog(
      context: context,
      barrierDismissible: !isPosting,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return PopScope(
            canPop: !isPosting,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Post Announcement',
                style: GoogleFonts.sourceSans3(color: kDeepOlive, fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: titleController,
                    enabled: !isPosting,
                    onChanged: (_) {
                      if (validationError != null) {
                        setDialogState(() => validationError = null);
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Title',
                      hintText: 'e.g., Schedule Adjustment',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: contentController,
                    enabled: !isPosting,
                    maxLines: 3,
                    onChanged: (_) {
                      if (validationError != null) {
                        setDialogState(() => validationError = null);
                      }
                    },
                    decoration: const InputDecoration(
                      labelText: 'Content',
                      hintText: 'Announcement details...',
                    ),
                  ),
                  if (validationError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      validationError!,
                      style: GoogleFonts.sourceSans3(
                        color: Colors.red.shade700,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isPosting ? null : () => Navigator.pop(dialogContext),
                  child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isPosting
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final content = contentController.text.trim();

                          final missing = <String>[];
                          if (title.isEmpty) missing.add('Title');
                          if (content.isEmpty) missing.add('Content');

                          if (missing.isNotEmpty) {
                            setDialogState(() {
                              validationError =
                                  'Please fill in the missing field(s): ${missing.join(', ')}';
                            });
                            return;
                          }

                          setDialogState(() {
                            validationError = null;
                            isPosting = true;
                          });
                          try {
                            final docRef = await _firestore.collection('notices').add({
                              'title': title,
                              'content': content,
                              'createdAt': FieldValue.serverTimestamp(),
                            });

                            await FcmService.sendAnnouncementNotification(
                              title: title,
                              body: content,
                              announcementId: docRef.id,
                            );

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isPosting = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to publish: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isPosting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kWarmCream,
                          ),
                        )
                      : const Text('Publish Notice'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showPublishArticleDialog() {
    final titleController = TextEditingController();
    final summaryController = TextEditingController();
    final contentController = TextEditingController();
    bool isPublishing = false;
    String? validationError;
    String? articlePhotoBase64;
    final ImagePicker picker = ImagePicker();

    Future<void> pickArticleImage(StateSetter setDialogState) async {
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1080,
        imageQuality: 70,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        setDialogState(() {
          articlePhotoBase64 = base64Encode(bytes);
        });
      }
    }

    showDialog(
      context: context,
      barrierDismissible: !isPublishing,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return PopScope(
            canPop: !isPublishing,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(
                'Publish Parenting Newspaper',
                style: GoogleFonts.sourceSans3(
                  color: kDeepOlive,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleController,
                      enabled: !isPublishing,
                      onChanged: (_) {
                        if (validationError != null) {
                          setDialogState(() => validationError = null);
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Headline',
                        hintText: 'Discipline must grown from within',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: summaryController,
                      enabled: !isPublishing,
                      decoration: const InputDecoration(
                        labelText: 'Subheading / Age Group',
                        hintText: 'Best for 5-12 Years',
                      ),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: isPublishing ? null : () => pickArticleImage(setDialogState),
                      child: Container(
                        height: 120,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: kDeepOlive.withOpacity(0.3)),
                          image: articlePhotoBase64 != null
                              ? DecorationImage(
                                  image: Base64ImageCache.provider(articlePhotoBase64)!,
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: articlePhotoBase64 == null
                            ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.add_photo_alternate_outlined,
                                    color: kTerracotta,
                                    size: 32,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Add Newspaper Cover Image',
                                    style: GoogleFonts.sourceSans3(
                                      color: kDeepOlive.withOpacity(0.7),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              )
                            : Align(
                                alignment: Alignment.topRight,
                                child: IconButton(
                                  icon: const CircleAvatar(
                                    backgroundColor: Colors.black54,
                                    child: Icon(Icons.close, color: Colors.white, size: 18),
                                  ),
                                  onPressed: isPublishing
                                      ? null
                                      : () => setDialogState(() => articlePhotoBase64 = null),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: contentController,
                      enabled: !isPublishing,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Newspaper Body (Optional)',
                        hintText: 'Write the full parenting newspaper issue...',
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          validationError!,
                          style: GoogleFonts.sourceSans3(
                            color: Colors.red.shade700,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isPublishing ? null : () => Navigator.pop(dialogContext),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7)),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isPublishing
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final summary = summaryController.text.trim();
                          final content = contentController.text.trim();

                          if (title.isEmpty) {
                            setDialogState(() {
                              validationError = 'Please enter the missing field: Headline';
                            });
                            return;
                          }

                          setDialogState(() {
                            validationError = null;
                            isPublishing = true;
                          });
                          try {
                            final wordCount = content.isEmpty
                                ? 0
                                : content.split(RegExp(r'\s+')).length;
                            final readMins = content.isEmpty
                                ? 1
                                : (wordCount / 200).ceil().clamp(1, 30);

                              await _firestore.collection('articles').add({
                                'title': title,
                                'summary': summary,
                                'content': content,
                                'photoBase64': articlePhotoBase64,
                                'readTime': '$readMins min read',
                                'createdAt': FieldValue.serverTimestamp(),
                                'updatedAt': FieldValue.serverTimestamp(),
                              });
                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                              }
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Parenting Newspaper published!'),
                                    backgroundColor: kDeepOlive,
                                  ),
                                );
                              }
                            } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isPublishing = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to publish newspaper: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isPublishing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: kWarmCream),
                        )
                      : const Text('Publish Newspaper'),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      titleController.dispose();
      summaryController.dispose();
      contentController.dispose();
    });
  }

  void _showPublishBiWeeklyArticleDialog() {
    final titleController = TextEditingController();
    final editionController = TextEditingController();
    final summaryController = TextEditingController();
    final contentController = TextEditingController();
    bool isPublishing = false;
    String? validationError;
    String? articlePhotoBase64;
    final ImagePicker picker = ImagePicker();

    Future<void> pickImage(StateSetter setDialogState) async {
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1080,
        imageQuality: 70,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        setDialogState(() {
          articlePhotoBase64 = base64Encode(bytes);
        });
      }
    }

    showDialog(
      context: context,
      barrierDismissible: !isPublishing,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          return PopScope(
            canPop: !isPublishing,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(
                'Publish Parenting Article',
                style: GoogleFonts.sourceSans3(
                  color: kDeepOlive,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: editionController,
                      enabled: !isPublishing,
                      decoration: const InputDecoration(
                        labelText: 'Bi-Weekly Issue / Tag',
                        hintText: 'e.g., Issue #1 • Focus & Screen Time',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleController,
                      enabled: !isPublishing,
                      onChanged: (_) {
                        if (validationError != null) {
                          setDialogState(() => validationError = null);
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Article Title',
                        hintText: 'e.g., Building Patience Through Martial Arts',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: summaryController,
                      enabled: !isPublishing,
                      decoration: const InputDecoration(
                        labelText: 'Short Summary / Age Group',
                        hintText: 'e.g., Practical habits for ages 6–12',
                      ),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: isPublishing ? null : () => pickImage(setDialogState),
                      child: Container(
                        height: 120,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: kDeepOlive.withOpacity(0.3)),
                          image: articlePhotoBase64 != null
                              ? DecorationImage(
                                  image: Base64ImageCache.provider(articlePhotoBase64)!,
                                  fit: BoxFit.cover,
                                )
                              : null,
                        ),
                        child: articlePhotoBase64 == null
                            ? Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.add_photo_alternate_outlined,
                                    color: kTerracotta,
                                    size: 32,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Add Article Cover Image',
                                    style: GoogleFonts.sourceSans3(
                                      color: kDeepOlive.withOpacity(0.7),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              )
                            : Align(
                                alignment: Alignment.topRight,
                                child: IconButton(
                                  icon: const CircleAvatar(
                                    backgroundColor: Colors.black54,
                                    child: Icon(Icons.close, color: Colors.white, size: 18),
                                  ),
                                  onPressed: isPublishing
                                      ? null
                                      : () => setDialogState(() => articlePhotoBase64 = null),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: contentController,
                      enabled: !isPublishing,
                      maxLines: 6,
                      decoration: const InputDecoration(
                        labelText: 'Article Body (Optional)',
                        hintText: 'Write the full Parenting a warrior article...',
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          validationError!,
                          style: GoogleFonts.sourceSans3(
                            color: Colors.red.shade700,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isPublishing ? null : () => Navigator.pop(dialogContext),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7)),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isPublishing
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final edition = editionController.text.trim();
                          final summary = summaryController.text.trim();
                          final content = contentController.text.trim();

                          if (title.isEmpty) {
                            setDialogState(() {
                              validationError =
                                  'Please enter the missing field: Article Title';
                            });
                            return;
                          }

                          setDialogState(() {
                            validationError = null;
                            isPublishing = true;
                          });
                          try {
                            final wordCount = content.isEmpty
                                ? 0
                                : content.split(RegExp(r'\s+')).length;
                            final readMins = content.isEmpty
                                ? 1
                                : (wordCount / 200).ceil().clamp(1, 30);

                              await _firestore.collection('parenting_articles').add({
                                'title': title,
                                'edition': edition.isNotEmpty ? edition : 'Bi-Weekly Release',
                                'summary': summary,
                                'content': content,
                                'photoBase64': articlePhotoBase64,
                                'readTime': '$readMins min read',
                                'releaseIntervalDays': 14,
                                'createdAt': FieldValue.serverTimestamp(),
                                'updatedAt': FieldValue.serverTimestamp(),
                              });

                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Parenting a warrior article published!'),
                                    backgroundColor: kDeepOlive,
                                  ),
                                );
                              }
                            } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isPublishing = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to publish article: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isPublishing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: kWarmCream),
                        )
                      : const Text('Publish Article'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showAddHighlightDialog() {
    final titleController = TextEditingController();
    final captionController = TextEditingController();
    final urlController = TextEditingController();

    String? selectedBase64Image;
    String? selectedFileName;
    XFile? selectedVideoFile;
    String? selectedVideoName;
    bool isPosting = false;
    String? validationError;

    final ImagePicker picker = ImagePicker();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (builderContext, setDialogState) {
          Future<void> pickImage(ImageSource source) async {
            if (isPosting) return;
            try {
              final XFile? file = await picker.pickImage(
                source: source,
                maxWidth: 800,
                maxHeight: 800,
                imageQuality: 70,
              );

              if (file != null) {
                final bytes = await file.readAsBytes();
                final base64Str = base64Encode(bytes);

                setDialogState(() {
                  selectedBase64Image = base64Str;
                  selectedFileName = file.name;
                  selectedVideoFile = null;
                  selectedVideoName = null;
                  urlController.clear();
                });
              }
            } catch (e) {
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(builderContext).showSnackBar(
                  SnackBar(
                    content: Text('Failed to pick picture: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          }

          Future<void> pickVideo(ImageSource source) async {
            if (isPosting) return;
            try {
              final XFile? file = await picker.pickVideo(
                source: source,
                maxDuration: const Duration(minutes: 3),
              );

              if (file != null) {
                setDialogState(() {
                  selectedVideoFile = file;
                  selectedVideoName = file.name;
                  selectedBase64Image = null;
                  selectedFileName = null;
                  urlController.clear();
                });
              }
            } catch (e) {
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(builderContext).showSnackBar(
                  SnackBar(
                    content: Text('Failed to pick video: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          }

          Future<String> uploadHighlightVideo(XFile videoFile) async {
            final bytes = await videoFile.readAsBytes();
            const int maxBytes = 50 * 1024 * 1024; // 50 MB limit
            if (bytes.lengthInBytes > maxBytes) {
              throw Exception('Video must be under 50 MB.');
            }

            final fileName =
                '${DateTime.now().millisecondsSinceEpoch}_${videoFile.name}';
            final storageRef = FirebaseStorage.instance
                .ref()
                .child('highlights_videos')
                .child(fileName);

            final uploadTask = await storageRef.putData(
              bytes,
              SettableMetadata(contentType: 'video/mp4'),
            );
            return uploadTask.ref.getDownloadURL();
          }

          final bool hasPhoto = selectedBase64Image != null;
          final bool hasGalleryVideo = selectedVideoFile != null;

          return PopScope(
            canPop: !isPosting,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Post Class Moment',
                style: GoogleFonts.sourceSans3(
                  color: kDeepOlive,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleController,
                      enabled: !isPosting,
                      onChanged: (_) {
                        if (validationError != null) {
                          setDialogState(() => validationError = null);
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Highlight Title',
                        hintText: 'e.g., Sparring Drills',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: captionController,
                      enabled: !isPosting,
                      decoration: const InputDecoration(
                        labelText: 'Caption',
                        hintText: 'e.g., Excellent speed today!',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Upload Photo or Video',
                      style: GoogleFonts.sourceSans3(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: kDeepOlive,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: (isPosting || hasGalleryVideo)
                            ? null
                            : () => pickImage(ImageSource.gallery),
                        icon: const Icon(
                          Icons.add_a_photo_outlined,
                          size: 18,
                          color: kTerracotta,
                        ),
                        label: Text(
                          'Select Picture from Gallery',
                          style: GoogleFonts.sourceSans3(
                            color: kDeepOlive,
                            fontSize: 13,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: (isPosting || hasPhoto)
                            ? null
                            : () => pickVideo(ImageSource.gallery),
                        icon: const Icon(
                          Icons.video_library_outlined,
                          size: 18,
                          color: kTerracotta,
                        ),
                        label: Text(
                          'Select Video from Gallery',
                          style: GoogleFonts.sourceSans3(
                            color: kDeepOlive,
                            fontSize: 13,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    if (hasPhoto) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade400),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.image,
                              color: Colors.green.shade800,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                selectedFileName ?? 'Picture Selected',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green.shade900,
                                ),
                              ),
                            ),
                            if (!isPosting)
                              GestureDetector(
                                onTap: () {
                                  setDialogState(() {
                                    selectedBase64Image = null;
                                    selectedFileName = null;
                                  });
                                },
                                child: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: Colors.red,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (hasGalleryVideo) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.green.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.green.shade400),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.videocam,
                              color: Colors.green.shade800,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                selectedVideoName ?? 'Video Selected',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green.shade900,
                                ),
                              ),
                            ),
                            if (!isPosting)
                              GestureDetector(
                                onTap: () {
                                  setDialogState(() {
                                    selectedVideoFile = null;
                                    selectedVideoName = null;
                                  });
                                },
                                child: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: Colors.red,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            'OR LINK VIDEO / REEL',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive.withOpacity(0.5),
                            ),
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: urlController,
                      enabled: !isPosting && !hasPhoto && !hasGalleryVideo,
                      decoration: InputDecoration(
                        labelText: 'Video or Instagram Reel URL',
                        hintText: 'https://instagram.com/reel/... or video link',
                        prefixIcon: const Icon(
                          Icons.link,
                          color: kTerracotta,
                          size: 20,
                        ),
                        disabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Colors.grey.shade300),
                        ),
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        validationError!,
                        style: GoogleFonts.sourceSans3(
                          color: Colors.red.shade700,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isPosting ? null : () => Navigator.pop(dialogContext),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.sourceSans3(color: kDeepOlive),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isPosting
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final caption = captionController.text.trim();
                          String finalVideoUrl = urlController.text.trim();

                          if (title.isEmpty) {
                            setDialogState(() {
                              validationError =
                                  'Please enter the missing field: Highlight Title';
                            });
                            return;
                          }

                          setDialogState(() {
                            validationError = null;
                            isPosting = true;
                          });
                          try {
                            if (selectedVideoFile != null) {
                              finalVideoUrl =
                                  await uploadHighlightVideo(selectedVideoFile!);
                            }

                            await _firestore.collection('highlights').add({
                              'title': title,
                              'caption': caption,
                              'videoUrl': finalVideoUrl,
                              'photoBase64': selectedBase64Image ?? '',
                              'isVideo': finalVideoUrl.isNotEmpty,
                              'createdAt': FieldValue.serverTimestamp(),
                            });

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Class moment posted!'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isPosting = false);
                              ScaffoldMessenger.of(builderContext).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to post: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isPosting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kWarmCream,
                          ),
                        )
                      : const Text('Post Moment'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showAddEventDialog() {
    final titleController = TextEditingController();
    final descController = TextEditingController();
    final headingController = TextEditingController(text: 'Event');
    bool isPublishing = false;
    String? validationError;
    Uint8List? selectedImageBytes;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          Future<void> pickEventImage() async {
            final picker = ImagePicker();
            final pickedFile = await picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: 720,
              imageQuality: 65,
            );
            if (pickedFile != null) {
              final bytes = await pickedFile.readAsBytes();
              if (bytes.lengthInBytes > 700 * 1024) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Image is too large. Please pick an image under 700 KB.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
                return;
              }
              if (dialogCtx.mounted) {
                setDialogState(() => selectedImageBytes = bytes);
              }
            }
          }

          return PopScope(
            canPop: !isPublishing,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(
                'Schedule Event',
                style: GoogleFonts.sourceSans3(color: kDeepOlive, fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // --- Image Picker / Preview ---
                    GestureDetector(
                      onTap: isPublishing ? null : pickEventImage,
                      child: Container(
                        height: 140,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: kDeepOlive.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: kDeepOlive.withOpacity(0.3)),
                        ),
                        child: selectedImageBytes != null
                            ? Stack(
                                fit: StackFit.expand,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(11),
                                    child: CachedBase64Image(
                                      bytes: selectedImageBytes,
                                      fit: BoxFit.cover,
                                      decodeWidth: 640,
                                    ),
                                  ),
                                  if (!isPublishing)
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: GestureDetector(
                                        onTap: () => setDialogState(() => selectedImageBytes = null),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: const BoxDecoration(
                                            color: Colors.black54,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.close, color: Colors.white, size: 18),
                                        ),
                                      ),
                                    ),
                                ],
                              )
                            : Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_photo_alternate_outlined, size: 32, color: kDeepOlive.withOpacity(0.7)),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Tap to add event cover image',
                                    style: GoogleFonts.sourceSans3(
                                      color: kDeepOlive.withOpacity(0.8),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // --- Heading Field ---
                    TextField(
                      controller: headingController,
                      enabled: !isPublishing,
                      decoration: InputDecoration(
                        labelText: 'Heading',
                        hintText: 'e.g. Event, Competition, Workshop',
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
                    const SizedBox(height: 12),

                    // --- Title Field ---
                    TextField(
                      controller: titleController,
                      enabled: !isPublishing,
                      onChanged: (_) {
                        if (validationError != null) {
                          setDialogState(() => validationError = null);
                        }
                      },
                      decoration: const InputDecoration(
                        labelText: 'Event Title',
                        hintText: 'e.g., Advanced Sparring & Tech...',
                      ),
                    ),
                    const SizedBox(height: 12),

                    // --- Description Field ---
                    TextField(
                      controller: descController,
                      enabled: !isPublishing,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                        hintText: 'Details about the session...',
                      ),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          validationError!,
                          style: GoogleFonts.sourceSans3(
                            color: Colors.red.shade700,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isPublishing ? null : () => Navigator.pop(dialogContext),
                  child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isPublishing
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final desc = descController.text.trim();
                          final rawHeading = headingController.text.trim();
                          final heading = rawHeading.isNotEmpty ? rawHeading : 'Event';

                          if (title.isEmpty) {
                            setDialogState(() {
                              validationError =
                                  'Please enter the missing field: Event Title';
                            });
                            return;
                          }

                          setDialogState(() {
                            validationError = null;
                            isPublishing = true;
                          });
                          try {
                            final String? base64Image = selectedImageBytes != null
                                ? base64Encode(selectedImageBytes!)
                                : null;

                            await _firestore.collection('events').add({
                              'title': title,
                              'description': desc,
                              'category': heading,
                              'badgeTitle': heading.toUpperCase(),
                              'eventDate': FieldValue.serverTimestamp(),
                              if (base64Image != null) 'imageUrl': base64Image,
                            });

                            if (dialogContext.mounted) {
                              Navigator.pop(dialogContext);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Event scheduled successfully!'),
                                  backgroundColor: kDeepOlive,
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() => isPublishing = false);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Failed to publish event: $e'), backgroundColor: Colors.red),
                              );
                            }
                          }
                        },
                  child: isPublishing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: kWarmCream),
                        )
                      : const Text('Publish Event'),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      titleController.dispose();
      descController.dispose();
      headingController.dispose();
    });
  }

  void _showWarriorCodesManagementDialog() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          minChildSize: 0.5,
          expand: false,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Warrior Codes',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: kDeepOlive,
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () {
                          _showWarriorCodeEditorDialog();
                        },
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('New Code'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kTerracotta,
                          foregroundColor: kWarmCream,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: FirestoreLive.query(
                      'warrior_codes',
                      () => _firestore.collection('warrior_codes'),
                    ),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const Center(child: CircularProgressIndicator(color: kTerracotta));
                        }

                        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                          return Center(
                            child: Text(
                              'No Warrior Codes created yet.',
                              style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.6)),
                            ),
                          );
                        }

                        final docs = snapshot.data!.docs;
                        docs.sort((a, b) {
                          final orderA = (a.data() as Map<String, dynamic>)['order'] ?? 0;
                          final orderB = (b.data() as Map<String, dynamic>)['order'] ?? 0;
                          return orderA.compareTo(orderB);
                        });

                        return ListView.builder(
                          controller: scrollController,
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final data = doc.data() as Map<String, dynamic>;
                            final docId = doc.id;
                            final title = data['title'] ?? 'Warrior Code';
                            final description = data['description'] ?? '';
                            final whyItMatters = data['whyItMatters'] ?? '';
                            final waysToPractise = data['waysToPractiseAtHome'] ?? data['parentInstructions'] ?? '';
                            final reward = data['milestoneReward'] ?? '';
                            final imageUrl = data['imageUrl'] as String? ?? '';

                            return Card(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 12),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(color: kDeepOlive.withOpacity(0.12)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(12.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: kDeepOlive,
                                          child: Text(
                                            '${data['order'] ?? (index + 1)}',
                                            style: GoogleFonts.sourceSans3(color: kWarmCream, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive, fontSize: 16),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                'Reward: $reward',
                                                style: GoogleFonts.sourceSans3(fontSize: 12, color: kDeepOlive.withOpacity(0.7), fontWeight: FontWeight.w600),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(Icons.edit_outlined, color: kDeepOlive),
                                              tooltip: 'Edit Code',
                                              onPressed: () {
                                                _showWarriorCodeEditorDialog(codeDoc: doc);
                                              },
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                                              tooltip: 'Delete Code',
                                              onPressed: () => _confirmDeleteCode(docId, title),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    // 1. Code Image
                                    if (imageUrl.isNotEmpty) ...[
                                      GestureDetector(
                                        onTap: () => _showFullScreenImage(
                                          context,
                                          imageUrl,
                                          'warrior_code_$docId',
                                        ),
                                        child: Hero(
                                          tag: 'warrior_code_$docId',
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(8),
                                            child: CachedBase64Image(
                                              source: imageUrl,
                                              width: double.infinity,
                                              fit: BoxFit.fitWidth,
                                              decodeWidth: 720,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    // 2. Statement (Description)
                                    if (description.isNotEmpty) ...[
                                      Text(
                                        'Statement:',
                                        style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, fontSize: 12, color: kTerracotta),
                                      ),
                                      Text(
                                        description,
                                        style: GoogleFonts.sourceSans3(fontSize: 13, color: kDeepOlive),
                                      ),
                                      const SizedBox(height: 6),
                                    ],
                                    // 3. Why it matters
                                    if (whyItMatters.isNotEmpty) ...[
                                      Text(
                                        'Why it matters:',
                                        style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, fontSize: 12, color: kTerracotta),
                                      ),
                                      Text(
                                        whyItMatters,
                                        style: GoogleFonts.sourceSans3(fontSize: 13, color: kDeepOlive),
                                      ),
                                      const SizedBox(height: 6),
                                    ],
                                    // 4. Ways to practise at home
                                    if (waysToPractise.isNotEmpty) ...[
                                      Text(
                                        'Ways to practise at home:',
                                        style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, fontSize: 12, color: kTerracotta),
                                      ),
                                      Text(
                                        waysToPractise,
                                        style: GoogleFonts.sourceSans3(fontSize: 13, color: kDeepOlive),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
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
  }

  void _showWarriorCodeEditorDialog({DocumentSnapshot? codeDoc}) {
    final isEditing = codeDoc != null;
    final data = isEditing ? codeDoc.data() as Map<String, dynamic> : {};

    final instructionsList = data['instructions'] as List?;
    final initialParentInst = data['parentInstructions'] ??
        ((instructionsList != null && instructionsList.isNotEmpty)
            ? instructionsList.first
            : '');

    final titleController = TextEditingController(text: data['title'] ?? '');
    final descController =
        TextEditingController(text: data['description'] ?? '');
    final whyItMattersController =
        TextEditingController(text: data['whyItMatters'] ?? '');
    final parentInstController = TextEditingController(
        text: data['waysToPractiseAtHome'] ?? initialParentInst);

    final orderController = TextEditingController(text: '${data['order'] ?? 1}');

    String? selectedBase64Image = data['imageUrl'] as String?;
    Uint8List? cachedImageBytes;
    if (selectedBase64Image != null &&
        selectedBase64Image.isNotEmpty &&
        !selectedBase64Image.startsWith('http')) {
      try {
        final cleaned = selectedBase64Image.contains(',')
            ? selectedBase64Image.split(',').last
            : selectedBase64Image;
        cachedImageBytes = base64Decode(cleaned);
      } catch (_) {
        cachedImageBytes = null;
      }
    }

    bool isSaving = false;
    String? validationError;
    final ImagePicker picker = ImagePicker();

    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickCodeImage() async {
            if (isSaving) return;
            try {
              final XFile? file = await picker.pickImage(
                source: ImageSource.gallery,
                maxWidth: 1920,
                maxHeight: 1920,
                imageQuality: 85,
              );

              if (file != null) {
                final bytes = await file.readAsBytes();
                final base64Str = base64Encode(bytes);

                setDialogState(() {
                  cachedImageBytes = bytes;
                  selectedBase64Image = base64Str;
                });
              }
            } catch (e) {
              if (dialogContext.mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text('Failed to pick picture: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          }

          return PopScope(
            canPop: !isSaving,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Text(
                isEditing ? 'Edit Warrior Code' : 'Create Warrior Code',
                style: GoogleFonts.sourceSans3(
                    color: kDeepOlive, fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleController,
                      enabled: !isSaving,
                      onChanged: (_) {
                        if (validationError != null) {
                          setDialogState(() => validationError = null);
                        }
                      },
                      decoration: const InputDecoration(
                          labelText: 'Code Title',
                          hintText: 'Code #1: Focus & Respect'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descController,
                      enabled: !isSaving,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Statement / Description'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: whyItMattersController,
                      enabled: !isSaving,
                      maxLines: 2,
                      decoration:
                          const InputDecoration(labelText: 'Why It Matters'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: parentInstController,
                      enabled: !isSaving,
                      maxLines: 2,
                      decoration: const InputDecoration(
                          labelText: 'Ways to Practise at Home'),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Code Image',
                      style: GoogleFonts.sourceSans3(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: kDeepOlive,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: isSaving ? null : pickCodeImage,
                        icon: const Icon(Icons.add_a_photo_outlined,
                            size: 18, color: kTerracotta),
                        label: Text(
                          selectedBase64Image != null &&
                                  selectedBase64Image!.isNotEmpty
                              ? 'Change Image from Gallery'
                              : 'Select Image from Gallery',
                          style: GoogleFonts.sourceSans3(
                              color: kDeepOlive, fontSize: 13),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                    if (selectedBase64Image != null &&
                        selectedBase64Image!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: CachedBase64Image(
                                    source: selectedBase64Image,
                                    bytes: cachedImageBytes,
                                    width: double.infinity,
                                    fit: BoxFit.fitWidth,
                                    decodeWidth: 720,
                                  ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: GestureDetector(
                              onTap: isSaving
                                  ? null
                                  : () {
                                      setDialogState(() {
                                        selectedBase64Image = '';
                                        cachedImageBytes = null;
                                      });
                                    },
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close,
                                    size: 16, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: orderController,
                      enabled: !isSaving,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Sequence Order Number'),
                    ),
                    if (validationError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        validationError!,
                        style: GoogleFonts.sourceSans3(
                          color: Colors.red.shade700,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed:
                      isSaving ? null : () => Navigator.pop(dialogContext),
                  child: Text('Cancel',
                      style: GoogleFonts.sourceSans3(
                          color: kDeepOlive.withOpacity(0.7))),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                    disabledBackgroundColor: kTerracotta.withOpacity(0.6),
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          final desc = descController.text.trim();
                          final whyItMatters =
                              whyItMattersController.text.trim();
                          final parentInst = parentInstController.text.trim();
                          final order =
                              int.tryParse(orderController.text.trim()) ?? 1;

                          if (title.isEmpty) {
                            setDialogState(() {
                              validationError =
                                  'Please enter the missing field: Code Title';
                            });
                            return;
                          }

                          setDialogState(() {
                            validationError = null;
                            isSaving = true;
                          });
                            try {
                              final payload = {
                                'title': title,
                                'description': desc,
                                'whyItMatters': whyItMatters,
                                'waysToPractiseAtHome': parentInst,
                                'parentInstructions': parentInst,
                                'instructions':
                                    parentInst.isNotEmpty ? [parentInst] : [],
                                'milestoneReward': '',
                                'order': order,
                                'imageUrl': selectedBase64Image ?? '',
                              };

                              if (isEditing) {
                                await _firestore
                                    .collection('warrior_codes')
                                    .doc(codeDoc.id)
                                    .update(payload);
                              } else {
                                payload['createdAt'] =
                                    FieldValue.serverTimestamp();
                                await _firestore
                                    .collection('warrior_codes')
                                    .add(payload);
                              }

                              if (dialogContext.mounted) {
                                Navigator.pop(dialogContext);
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text(isEditing
                                        ? 'Warrior Code updated!'
                                        : 'Warrior Code published!'),
                                    backgroundColor: kDeepOlive,
                                  ),
                                );
                              }
                            } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isSaving = false);
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                    content: Text('Failed to save code: $e'),
                                    backgroundColor: Colors.red),
                              );
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: kWarmCream),
                        )
                      : Text(isEditing ? 'Save Changes' : 'Publish Code'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _confirmDeleteCode(String docId, String title) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Delete Warrior Code', style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to delete "$title"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              await _firestore.collection('warrior_codes').doc(docId).delete();
              if (mounted) Navigator.pop(dialogCtx);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _toggleFeeStatus(Child child) async {
    final newStatus = child.feeStatus.toLowerCase() == 'due' ? 'paid' : 'due';

    await _firestore.collection('children').doc(child.id).update({
      'feeStatus': newStatus,
    });

    if (newStatus == 'due' && child.parentId.isNotEmpty) {
      try {
        final parentDoc = await _firestore.collection('users').doc(child.parentId).get();
        final fcmToken = parentDoc.data()?['fcmToken'] ?? '';

        final parentId = child.parentId.trim();
        final parentToken = fcmToken.trim();

        if (parentToken.isNotEmpty || parentId.isNotEmpty) {
          await FcmService.sendFeeChallanNotification(
            parentFcmToken: parentToken,
            childName: child.name,
            parentId: parentId.isNotEmpty ? parentId : null,
          );
        }
              } catch (e) {
        debugPrint('Error sending fee notification: $e');
      }
    }
  }

  final Set<String> _approvingSubmissionIds = {};

  Future<void> _approveSubmission(
    String approvalId,
    String childId,
    String codeId, {
    VoidCallback? onStateChanged,
  }) async {
    if (codeId.isEmpty || _approvingSubmissionIds.contains(approvalId)) return;

    setState(() => _approvingSubmissionIds.add(approvalId));
    onStateChanged?.call();

    try {
      // 1. Fetch current code details and child document
    final currentCodeSnap = await _firestore.collection('warrior_codes').doc(codeId).get();
    final childDocSnap = await _firestore.collection('children').doc(childId).get();

    String? nextCodeId;
    int pointsEarned = 100;

    if (currentCodeSnap.exists) {
      final codeData = currentCodeSnap.data() as Map<String, dynamic>;
      final currentOrder = (codeData['order'] as num?)?.toInt() ?? 1;
      pointsEarned = (codeData['points'] as num?)?.toInt() ?? 100;

      final nextCodeQuery = await _firestore
          .collection('warrior_codes')
          .where('order', isGreaterThan: currentOrder)
          .orderBy('order')
          .limit(1)
          .get();

      if (nextCodeQuery.docs.isNotEmpty) {
        nextCodeId = nextCodeQuery.docs.first.id;
      }
    }

    // 2. Read child fields, deduplicate completed codes, and recalculate level (increments every 5 completed codes)
    String parentId = '';
    String childName = 'Warrior';
    int previousLevel = 1;
    final Set<String> uniqueCompletedCodes = {};

    if (childDocSnap.exists) {
      final childData = childDocSnap.data() as Map<String, dynamic>;
      parentId = (childData['parentId'] ?? '').toString().trim();
      final rawName = (childData['name'] ?? '').toString().trim();
      if (rawName.isNotEmpty) childName = rawName;
      previousLevel = (childData['level'] as num?)?.toInt() ?? 1;

      for (final id in (childData['codesCompleted'] as List? ?? [])) {
        final trimmed = id.toString().trim();
        if (trimmed.isNotEmpty) uniqueCompletedCodes.add(trimmed);
      }
    }
    uniqueCompletedCodes.add(codeId.trim());

    final List<String> updatedCompletedCodes = uniqueCompletedCodes.toList();
    final int updatedLevel = 1 + (updatedCompletedCodes.length ~/ 5);

    // 3. Build child updates map
    final Map<String, dynamic> childUpdates = {
      'codesCompleted': updatedCompletedCodes,
      'level': updatedLevel,
      'lastActive': FieldValue.serverTimestamp(),
      'points': FieldValue.increment(pointsEarned),
    };

    if (nextCodeId != null) {
      childUpdates['currentCodeId'] = nextCodeId;
    } else {
      childUpdates['status'] = 'completed';
    }

    // 4. Update Firestore (Child document & Approvals queue)
    await _firestore.collection('children').doc(childId).update(childUpdates);

    if (parentId.isNotEmpty && previousLevel != updatedLevel) {
      try {
        await FcmService.sendLevelChangeNotification(
          parentId: parentId,
          childName: childName,
          oldLevel: 'Level $previousLevel',
          newLevel: 'Level $updatedLevel',
        );
      } catch (e) {
        debugPrint('Error sending level change push: $e');
      }
    }

    await _firestore.collection('approvals_queue').doc(approvalId).update({
      'status': 'approved',
      'approvedAt': FieldValue.serverTimestamp(),
    });

    // 5. Update Leaderboard
    final updatedChildDoc = await _firestore.collection('children').doc(childId).get();
    if (updatedChildDoc.exists) {
      final childData = updatedChildDoc.data() as Map<String, dynamic>;
      final updatedTotalPoints = (childData['points'] as num?)?.toInt() ?? pointsEarned;
      final warriorName = childData['name'] ?? 'Warrior';
      final parentName = childData['parentName'] ?? '';
      final photoBase64 = childData['photoBase64'] ?? '';

      final leaderboardRef = _firestore.collection('leaderboard').doc(childId);
        await leaderboardRef.set({
          'childId': childId,
          'name': warriorName,
          'parentName': parentName,
          'points': updatedTotalPoints,
          'photoBase64': photoBase64,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } finally {
      if (mounted) {
        setState(() => _approvingSubmissionIds.remove(approvalId));
        onStateChanged?.call();
      }
    }
  }

  Future<void> _rejectSubmission(String approvalId, String childId, String codeId) async {
    try {
      await _firestore.collection('approvals_queue').doc(approvalId).update({
        'status': 'rejected',
        'rejectedAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Practice submission rejected.'),
            backgroundColor: kTerracotta,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error rejecting submission: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  void _showSendBackNoteDialog(String approvalId, String childId, String codeId, String warriorName) {
    final TextEditingController noteController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Send Back: $warriorName',
          style: GoogleFonts.sourceSans3(
            fontWeight: FontWeight.bold,
            color: kDeepOlive,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Write a note explaining what needs to be fixed or updated:',
              style: GoogleFonts.sourceSans3(
                fontSize: 14,
                color: kDeepOlive.withOpacity(0.8),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteController,
              maxLines: 4,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'e.g., Please retake the photo showing correct posture...',
                hintStyle: TextStyle(color: kDeepOlive.withOpacity(0.4)),
                focusedBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: kTerracotta, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                  borderRadius: BorderRadius.circular(12),
                ),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'Cancel',
              style: GoogleFonts.sourceSans3(color: kDeepOlive),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              final note = noteController.text.trim();
              if (note.isEmpty) return;

              Navigator.pop(context); // Close the popup

              // Update Firebase: Rejects the code submission and saves the coach's note
              await _firestore.collection('approvals_queue').doc(approvalId).update({
                'status': 'rejected',
                'coachNote': note,
                'updatedAt': FieldValue.serverTimestamp(),
              });

              await _firestore.collection('children').doc(childId).collection('codes').doc(codeId).update({
              'status': 'needs_revision',
              'coachNote': note,
              });

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Sent back to warrior with note.'),
                  backgroundColor: kDeepOlive,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: kTerracotta,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Send'),
          ),
        ],
      ),
    );
  }
  
  

  @override
  Widget build(BuildContext context) {
    final childrenStream = FirestoreLive.query(
      'children',
      () => _firestore.collection('children'),
    );

    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: _buildAppBar(context),
      body: StreamBuilder<QuerySnapshot>(
        stream: childrenStream,
        builder: (context, childrenSnapshot) {
          final allChildDocs =
              childrenSnapshot.data?.docs ?? const <QueryDocumentSnapshot>[];

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildPendingWarriorsSection(allChildDocs),
                      _buildApprovalsSection(),
                      const SizedBox(height: 24),
                      _buildBirthdayBannerSection(allChildDocs),
                      _buildCoachPostsSection(),
                      const SizedBox(height: 16),
                      _buildLeaderboardManagementCard(context),
                      const SizedBox(height: 12),
                      _buildNeedsANudgeBanner(context, allChildDocs),
                      const SizedBox(height: 20),
                      _buildEventsAndMomentsBannersRow(),
                      const SizedBox(height: 12),
                      _buildArticlesBannersRow(),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
              ..._buildWarriorRosterSlivers(childrenSnapshot),
              const SliverPadding(padding: EdgeInsets.only(bottom: 90)),
            ],
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    return AppBar(
      leading: IconButton(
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
        tooltip: 'Jr. Warriors Instagram',
        onPressed: () async {
          final Uri igUri = Uri.parse('https://www.instagram.com/jr.warriorpk');
          try {
            if (await canLaunchUrl(igUri)) {
              await launchUrl(igUri, mode: LaunchMode.externalApplication);
            } else if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Could not open Instagram link')),
              );
            }
          } catch (e) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Error launching Instagram: $e')),
              );
            }
          }
        },
      ),
      title: const Text('Coach Portal'),
      actions: [
        IconButton(
          icon: const Icon(Icons.person_add_alt_1_outlined),
          tooltip: 'Invite Parents / Coaches',
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CoachInviteScreen()),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8.0),
          child: IconButton(
            icon: const Icon(Icons.shield_outlined),
            tooltip: 'Warrior Codes',
            onPressed: _showWarriorCodesManagementDialog,
          ),
        ),
      ],
    );
  }


  Widget _buildEventsAndMomentsBannersRow() {
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirestoreLive.query(
                'events',
                () => _firestore.collection('events'),
              ),
              builder: (context, snapshot) {
                final int count = snapshot.data?.docs.length ?? 0;
                return _buildArticleBannerCard(
                  title: 'Upcoming\nEvents',
                  subtitle: 'Workshops & guest sessions',
                  count: count,
                  icon: Icons.event_rounded,
                  accentColor: kTerracotta,
                  badgeBgColor: kTerracotta.withOpacity(0.1),
                  onTap: _showEventsBottomSheet,
                );
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirestoreLive.query(
                'highlights.desc',
                () => _firestore
                    .collection('highlights')
                    .orderBy('createdAt', descending: true),
              ),
              builder: (context, snapshot) {
                final int count = snapshot.data?.docs.length ?? 0;
                return _buildArticleBannerCard(
                  title: 'Class\nMoments',
                  subtitle: 'Training photos & highlights',
                  count: count,
                  icon: Icons.video_library_rounded,
                  accentColor: kDeepOlive,
                  badgeBgColor: kDeepOlive.withOpacity(0.08),
                  onTap: _showClassMomentsBottomSheet,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showEventsBottomSheet() {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    DateTime extractSortTime(Map<String, dynamic> data) {
      final dynamic ts =
          data['updatedAt'] ?? data['createdAt'] ?? data['eventDate'];
      if (ts is Timestamp) return ts.toDate();
      if (ts is String) {
        return DateTime.tryParse(ts) ?? DateTime.fromMillisecondsSinceEpoch(0);
      }
      return DateTime.fromMillisecondsSinceEpoch(0);
    }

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
          maxChildSize: 0.95,
          minChildSize: 0.45,
          expand: false,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: kTerracotta.withOpacity(0.12),
                        child: const Icon(
                          Icons.event_rounded,
                          color: kTerracotta,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Upcoming Events & Guests',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: kDeepOlive,
                              ),
                            ),
                            Text(
                              'Scheduled workshops, bootcamps & sessions',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 13,
                                color: kDeepOlive.withOpacity(0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _showAddEventDialog();
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Post'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kTerracotta,
                          foregroundColor: kWarmCream,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _firestore.collection('events').snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(
                              color: kTerracotta,
                            ),
                          );
                        }

                        if (snapshot.hasError) {
                          return Center(
                            child: Text(
                              'Failed to load events: ${snapshot.error}',
                              style: GoogleFonts.sourceSans3(
                                color: Colors.red.shade700,
                              ),
                            ),
                          );
                        }

                        final docs = List<QueryDocumentSnapshot>.from(
                          snapshot.data?.docs ?? [],
                        );

                        docs.sort((a, b) {
                          final aData = a.data() as Map<String, dynamic>;
                          final bData = b.data() as Map<String, dynamic>;
                          return extractSortTime(bData)
                              .compareTo(extractSortTime(aData));
                        });

                        if (docs.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.event_rounded,
                                  size: 42,
                                  color: kDeepOlive.withOpacity(0.28),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No upcoming events scheduled.',
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: kDeepOlive.withOpacity(0.6),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.builder(
                          controller: scrollController,
                          physics: const BouncingScrollPhysics(),
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final data = doc.data() as Map<String, dynamic>;
                            final category = (data['category'] ?? 'EVENT')
                                .toString()
                                .toUpperCase();
                            final title =
                                (data['title'] ?? 'Upcoming Event').toString();
                            final description =
                                (data['description'] ?? '').toString().trim();

                            String formattedDate = '';
                            final rawDate = data['eventDate'];
                            if (rawDate is Timestamp) {
                              final dt = rawDate.toDate();
                              formattedDate =
                                  '${dt.day} ${months[dt.month - 1]} ${dt.year}';
                            } else if (rawDate != null &&
                                rawDate.toString().isNotEmpty) {
                              formattedDate = rawDate.toString();
                            }

                            return Card(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 12),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: kDeepOlive.withOpacity(0.12),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _showEventPopup(data, doc.id),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    category,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      letterSpacing: 0.7,
                                                      color: kTerracotta,
                                                    ),
                                                  ),
                                                ),
                                                if (formattedDate
                                                    .isNotEmpty) ...[
                                                  Text(
                                                    ' • $formattedDate',
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: kDeepOlive
                                                          .withOpacity(0.55),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 4),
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
                                            if (description.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                description,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.sourceSans3(
                                                  fontSize: 13,
                                                  height: 1.3,
                                                  color: kDeepOlive
                                                      .withOpacity(0.72),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: kDeepOlive.withOpacity(0.45),
                                        ),
                                        onPressed: () => _confirmDeleteItem(
                                          collection: 'events',
                                          docId: doc.id,
                                          title: title,
                                        ),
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
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showClassMomentsBottomSheet() {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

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
          maxChildSize: 0.95,
          minChildSize: 0.45,
          expand: false,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: kDeepOlive.withOpacity(0.12),
                        child: const Icon(
                          Icons.video_library_rounded,
                          color: kDeepOlive,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Class Moments & Highlights',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: kDeepOlive,
                              ),
                            ),
                            Text(
                              'Training videos & class media highlights',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 13,
                                color: kDeepOlive.withOpacity(0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _showAddHighlightDialog();
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Post'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kDeepOlive,
                          foregroundColor: kWarmCream,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _firestore
                          .collection('highlights')
                          .orderBy('createdAt', descending: true)
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return const Center(
                            child: CircularProgressIndicator(
                              color: kDeepOlive,
                            ),
                          );
                        }

                        if (snapshot.hasError) {
                          return Center(
                            child: Text(
                              'Failed to load class moments: ${snapshot.error}',
                              style: GoogleFonts.sourceSans3(
                                color: Colors.red.shade700,
                              ),
                            ),
                          );
                        }

                        final docs = snapshot.data?.docs ??
                            const <QueryDocumentSnapshot>[];

                        if (docs.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.video_library_rounded,
                                  size: 42,
                                  color: kDeepOlive.withOpacity(0.28),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No class moments posted yet.',
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: kDeepOlive.withOpacity(0.6),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.builder(
                          controller: scrollController,
                          physics: const BouncingScrollPhysics(),
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final data = doc.data() as Map<String, dynamic>;
                            final title =
                                (data['title'] ?? 'Class Highlight').toString();
                            final caption =
                                (data['caption'] ?? '').toString().trim();
                            final videoUrl =
                                (data['videoUrl'] ?? '').toString().trim();
                            final isVideo =
                                (data['isVideo'] == true) || videoUrl.isNotEmpty;
                            final rawBase64 =
                                (data['photoBase64'] ?? '').toString().trim();

                            String formattedDate = '';
                            final rawDate =
                                data['createdAt'] ?? data['updatedAt'];
                            if (rawDate is Timestamp) {
                              final dt = rawDate.toDate();
                              formattedDate =
                                  '${dt.day} ${months[dt.month - 1]} ${dt.year}';
                            } else if (rawDate != null &&
                                rawDate.toString().isNotEmpty) {
                              formattedDate = rawDate.toString();
                            }

                            Widget buildPlaceholder() {
                              return Container(
                                width: 78,
                                height: 78,
                                color: kDeepOlive.withOpacity(0.08),
                                child: Icon(
                                  isVideo
                                      ? Icons.videocam_outlined
                                      : Icons.image_outlined,
                                  color: kDeepOlive.withOpacity(0.45),
                                  size: 26,
                                ),
                              );
                            }

                            return Card(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 12),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: kDeepOlive.withOpacity(0.12),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () =>
                                    _showClassMomentPopup(data, doc.id),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      ClipRRect(
                                        borderRadius:
                                            BorderRadius.circular(12),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            rawBase64.isNotEmpty
                                                ? CachedBase64Image(
                                                    source: rawBase64,
                                                    width: 78,
                                                    height: 78,
                                                    fit: BoxFit.cover,
                                                    decodeWidth: 160,
                                                    decodeHeight: 160,
                                                    errorBuilder: (_, __, ___) =>
                                                        buildPlaceholder(),
                                                  )
                                                : buildPlaceholder(),
                                            if (isVideo)
                                              Container(
                                                padding:
                                                    const EdgeInsets.all(5),
                                                decoration: BoxDecoration(
                                                  color: Colors.black
                                                      .withOpacity(0.55),
                                                  shape: BoxShape.circle,
                                                ),
                                                child: const Icon(
                                                  Icons.play_arrow,
                                                  color: Colors.white,
                                                  size: 18,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    isVideo
                                                        ? 'VIDEO HIGHLIGHT'
                                                        : 'CLASS MOMENT',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      letterSpacing: 0.7,
                                                      color: kTerracotta,
                                                    ),
                                                  ),
                                                ),
                                                if (formattedDate
                                                    .isNotEmpty) ...[
                                                  Text(
                                                    ' • $formattedDate',
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: kDeepOlive
                                                          .withOpacity(0.55),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 4),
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
                                            if (caption.isNotEmpty ||
                                                isVideo) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                caption.isNotEmpty
                                                    ? caption
                                                    : 'Video highlight',
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.sourceSans3(
                                                  fontSize: 13,
                                                  height: 1.3,
                                                  color: kDeepOlive
                                                      .withOpacity(0.72),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: kDeepOlive.withOpacity(0.45),
                                        ),
                                        onPressed: () => _confirmDeleteItem(
                                          collection: 'highlights',
                                          docId: doc.id,
                                          title: title,
                                          videoUrl: videoUrl,
                                        ),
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
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildArticlesBannersRow() {
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirestoreLive.query(
                'parenting_articles',
                () => _firestore.collection('parenting_articles'),
              ),
              builder: (context, snapshot) {
                final int count = snapshot.data?.docs.length ?? 0;
                return _buildArticleBannerCard(
                  title: 'Parenting\nArticles',
                  subtitle: 'Bi-weekly guides for parents',
                  count: count,
                  icon: Icons.menu_book_rounded,
                  accentColor: kDeepOlive,
                  badgeBgColor: kDeepOlive.withOpacity(0.08),
                  onTap: () => _showArticlesBottomSheet(
                    sheetTitle: 'Parenting Articles',
                    sheetSubtitle: 'Posted Parenting a Warrior articles',
                    collection: 'parenting_articles',
                    accentColor: kDeepOlive,
                    headerIcon: Icons.menu_book_rounded,
                    isChildDevNews: false,
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirestoreLive.query(
                'articles',
                () => _firestore.collection('articles'),
              ),
              builder: (context, snapshot) {
                final int count = snapshot.data?.docs.length ?? 0;
                return _buildArticleBannerCard(
                  title: 'Child Development\nArticles & News',
                  subtitle: 'Editorial library & updates',
                  count: count,
                  icon: Icons.article_rounded,
                  accentColor: kTerracotta,
                  badgeBgColor: kTerracotta.withOpacity(0.1),
                  onTap: () => _showArticlesBottomSheet(
                    sheetTitle: 'Child Development Articles & News',
                    sheetSubtitle: 'Published parenting newspapers & updates',
                    collection: 'articles',
                    accentColor: kTerracotta,
                    headerIcon: Icons.article_rounded,
                    isChildDevNews: true,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArticleBannerCard({
    required String title,
    required String subtitle,
    required int count,
    required IconData icon,
    required Color accentColor,
    required Color badgeBgColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accentColor.withOpacity(0.22)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: badgeBgColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: accentColor, size: 20),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBgColor,
                      borderRadius: BorderRadius.circular(8),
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
              const SizedBox(height: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      height: 1.2,
                      color: kDeepOlive,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sourceSans3(
                            fontSize: 12,
                            color: kDeepOlive.withOpacity(0.65),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 12,
                        color: accentColor,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showArticlesBottomSheet({
    required String sheetTitle,
    required String sheetSubtitle,
    required String collection,
    required Color accentColor,
    required IconData headerIcon,
    required bool isChildDevNews,
  }) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    DateTime extractSortTime(Map<String, dynamic> data) {
      final dynamic ts = data['createdAt'] ?? data['updatedAt'];
      if (ts is Timestamp) return ts.toDate();
      if (ts is String) {
        return DateTime.tryParse(ts) ?? DateTime.fromMillisecondsSinceEpoch(0);
      }
      return DateTime.fromMillisecondsSinceEpoch(0);
    }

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
          maxChildSize: 0.95,
          minChildSize: 0.45,
          expand: false,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: accentColor.withOpacity(0.12),
                        child: Icon(headerIcon, color: accentColor, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sheetTitle,
                              style: GoogleFonts.sourceSans3(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                color: kDeepOlive,
                              ),
                            ),
                            Text(
                              sheetSubtitle,
                              style: GoogleFonts.sourceSans3(
                                fontSize: 13,
                                color: kDeepOlive.withOpacity(0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          if (isChildDevNews) {
                            _showPublishArticleDialog();
                          } else {
                            _showPublishBiWeeklyArticleDialog();
                          }
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Post'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentColor,
                          foregroundColor: kWarmCream,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Expanded(
                    child: StreamBuilder<QuerySnapshot>(
                      stream: _firestore.collection(collection).snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData) {
                          return Center(
                            child: CircularProgressIndicator(
                              color: accentColor,
                            ),
                          );
                        }

                        if (snapshot.hasError) {
                          return Center(
                            child: Text(
                              'Failed to load posts: ${snapshot.error}',
                              style: GoogleFonts.sourceSans3(
                                color: Colors.red.shade700,
                              ),
                            ),
                          );
                        }

                        final docs = List<QueryDocumentSnapshot>.from(
                          snapshot.data?.docs ?? [],
                        );

                        docs.sort((a, b) {
                          final aData = a.data() as Map<String, dynamic>;
                          final bData = b.data() as Map<String, dynamic>;
                          return extractSortTime(bData)
                              .compareTo(extractSortTime(aData));
                        });

                        if (docs.isEmpty) {
                          return Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  headerIcon,
                                  size: 42,
                                  color: kDeepOlive.withOpacity(0.28),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No posts published here yet.',
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: kDeepOlive.withOpacity(0.6),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }

                        return ListView.builder(
                          controller: scrollController,
                          physics: const BouncingScrollPhysics(),
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final data = doc.data() as Map<String, dynamic>;
                            final title =
                                (data['title'] ?? 'Untitled Article').toString();
                            final summary =
                                (data['summary'] ?? '').toString().trim();
                            final content =
                                (data['content'] ?? '').toString().trim();
                            final edition =
                                (data['edition'] ?? '').toString().trim();
                            final readTime =
                                (data['readTime'] ?? '').toString().trim();
                            final photoBase64 =
                                (data['photoBase64'] ?? '').toString().trim();

                            String formattedDate = '';
                            final rawDate =
                                data['createdAt'] ?? data['updatedAt'];
                            if (rawDate is Timestamp) {
                              final dt = rawDate.toDate();
                              formattedDate =
                                  '${dt.day} ${months[dt.month - 1]} ${dt.year}';
                            }

                            final String tagLabel = edition.isNotEmpty
                                ? edition
                                : (isChildDevNews
                                    ? 'CHILD DEVELOPMENT'
                                    : 'PARENTING GUIDE');

                            return Card(
                              color: Colors.white,
                              margin: const EdgeInsets.only(bottom: 12),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: kDeepOlive.withOpacity(0.12),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _showArticleReaderPopup(
                                  data: data,
                                  docId: doc.id,
                                  collection: collection,
                                  accentColor: accentColor,
                                  defaultTag: tagLabel,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (photoBase64.isNotEmpty) ...[
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          child: CachedBase64Image(
                                            source: photoBase64,
                                            width: 78,
                                            height: 78,
                                            fit: BoxFit.cover,
                                            decodeWidth: 160,
                                            decodeHeight: 160,
                                            errorBuilder: (_, __, ___) =>
                                                Container(
                                              width: 78,
                                              height: 78,
                                              color:
                                                  accentColor.withOpacity(0.1),
                                              child: Icon(
                                                headerIcon,
                                                color: accentColor,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                      ],
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    tagLabel.toUpperCase(),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      letterSpacing: 0.7,
                                                      color: accentColor,
                                                    ),
                                                  ),
                                                ),
                                                if (formattedDate
                                                    .isNotEmpty) ...[
                                                  Text(
                                                    ' • $formattedDate',
                                                    style:
                                                        GoogleFonts.sourceSans3(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: kDeepOlive
                                                          .withOpacity(0.55),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 4),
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
                                            if (summary.isNotEmpty ||
                                                content.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                summary.isNotEmpty
                                                    ? summary
                                                    : content,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.sourceSans3(
                                                  fontSize: 13,
                                                  height: 1.3,
                                                  color: kDeepOlive
                                                      .withOpacity(0.72),
                                                ),
                                              ),
                                            ],
                                            if (readTime.isNotEmpty) ...[
                                              const SizedBox(height: 6),
                                              Text(
                                                readTime,
                                                style: GoogleFonts.sourceSans3(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: kDeepOlive
                                                      .withOpacity(0.5),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: kDeepOlive.withOpacity(0.45),
                                        ),
                                        onPressed: () => _confirmDeleteItem(
                                          collection: collection,
                                          docId: doc.id,
                                          title: title,
                                        ),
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
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showArticleReaderPopup({
    required Map<String, dynamic> data,
    required String docId,
    required String collection,
    required Color accentColor,
    required String defaultTag,
  }) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    final title = (data['title'] ?? 'Untitled Article').toString();
    final summary = (data['summary'] ?? '').toString().trim();
    final content = (data['content'] ?? '').toString().trim();
    final readTime = (data['readTime'] ?? '').toString().trim();
    final photoBase64 = (data['photoBase64'] ?? '').toString().trim();

    String formattedDate = '';
    final rawDate = data['createdAt'] ?? data['updatedAt'];
    if (rawDate is Timestamp) {
      final dt = rawDate.toDate();
      formattedDate = '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    }

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    defaultTag.toUpperCase(),
                    style: GoogleFonts.sourceSans3(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: accentColor,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  title,
                  style: GoogleFonts.sourceSans3(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    height: 1.25,
                    color: kDeepOlive,
                  ),
                ),
                if (formattedDate.isNotEmpty || readTime.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (formattedDate.isNotEmpty) formattedDate,
                      if (readTime.isNotEmpty) readTime,
                    ].join(' • '),
                    style: GoogleFonts.sourceSans3(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: kDeepOlive.withOpacity(0.6),
                    ),
                  ),
                ],
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    summary,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontStyle: FontStyle.italic,
                      color: kDeepOlive.withOpacity(0.8),
                    ),
                  ),
                ],
                if (photoBase64.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: () => _showFullScreenImage(
                      context,
                      photoBase64,
                      'article_$docId',
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Hero(
                        tag: 'article_$docId',
                        child: CachedBase64Image(
                          source: photoBase64,
                          width: double.infinity,
                          fit: BoxFit.fitWidth,
                          decodeWidth: 720,
                        ),
                      ),
                    ),
                  ),
                ],
                const Divider(height: 24),
                Text(
                  content,
                  style: GoogleFonts.sourceSans3(
                    fontSize: 15,
                    height: 1.55,
                    color: kDeepOlive.withOpacity(0.9),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              _confirmDeleteItem(
                collection: collection,
                docId: docId,
                title: title,
              );
            },
            child: Text(
              'Delete',
              style: GoogleFonts.sourceSans3(
                color: Colors.red.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogCtx),
            style: ElevatedButton.styleFrom(
              backgroundColor: kDeepOlive,
              foregroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildWarriorRosterSlivers(
    AsyncSnapshot<QuerySnapshot> snapshot,
  ) {
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: Builder(
          builder: (context) {
            if (snapshot.hasError) {
              return SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Unable to load warrior roster: ${snapshot.error}',
                    style: GoogleFonts.sourceSans3(
                      color: Colors.red.shade700,
                      fontSize: 13,
                    ),
                  ),
                ),
              );
            }

            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const SliverToBoxAdapter(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: CircularProgressIndicator(color: kTerracotta),
                  ),
                ),
              );
            }

            final now = DateTime.now();
            final searchLower = _searchQuery.toLowerCase();
            final docs =
                snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];

            final filteredDocs = docs.where((doc) {
              final data = doc.data() as Map<String, dynamic>;
              final status = data['status'] ?? 'in_progress';
              if (status == 'pending_coach_approval') return false;

              final warriorName =
                  (data['name'] ?? '').toString().toLowerCase();
              if (searchLower.isNotEmpty &&
                  !warriorName.contains(searchLower)) {
                return false;
              }

              final branch = (data['branch'] ?? '').toString();
              if (_filterBranch != null && branch != _filterBranch) {
                return false;
              }

              final List completedCodes =
                  (data['codesCompleted'] as List?) ?? const [];
              final int level = 1 + (completedCodes.length ~/ 5);
              if (_filterLevel != null && level != _filterLevel) {
                return false;
              }

              final currentCodeId =
                  (data['currentCodeId'] ?? data['currentCode'] ?? '')
                      .toString();
              if (_filterCodeId != null && currentCodeId != _filterCodeId) {
                return false;
              }

              bool isStagnated = false;
              final lastActive = data['lastActive'];
              if (lastActive is Timestamp) {
                isStagnated = now.difference(lastActive.toDate()).inDays >= 7;
              }
              if (_filterStagnation == 'stagnated' && !isStagnated) {
                return false;
              }
              if (_filterStagnation == 'active' && isStagnated) {
                return false;
              }

              return true;
            }).toList();

            return SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Here\'s your tribe at a glance (${filteredDocs.length})',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive,
                            ),
                          ),
                          Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  _isSearching ? Icons.close : Icons.search,
                                  color: kDeepOlive,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _isSearching = !_isSearching;
                                    if (!_isSearching) {
                                      _searchQuery = '';
                                      _searchController.clear();
                                    }
                                  });
                                },
                              ),
                              Container(
                                margin: const EdgeInsets.only(left: 4),
                                decoration: BoxDecoration(
                                  color: kTerracotta.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Stack(
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.filter_list,
                                        color: kTerracotta,
                                      ),
                                      tooltip: 'Filter Warriors',
                                      onPressed: _showFilterDialog,
                                    ),
                                    if (_filterBranch != null ||
                                        _filterLevel != null ||
                                        _filterStagnation != 'all' ||
                                        _filterCodeId != null)
                                      Positioned(
                                        right: 8,
                                        top: 8,
                                        child: Container(
                                          width: 8,
                                          height: 8,
                                          decoration: const BoxDecoration(
                                            color: kTerracotta,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (_isSearching) ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: _searchController,
                          autofocus: true,
                          onChanged: (val) =>
                              setState(() => _searchQuery = val.trim()),
                          decoration: InputDecoration(
                            hintText: 'Search by warrior name...',
                            prefixIcon:
                                const Icon(Icons.search, color: kTerracotta),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: kDeepOlive.withOpacity(0.2),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(
                                color: kDeepOlive.withOpacity(0.2),
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                color: kTerracotta,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 10),
                      if (filteredDocs.isEmpty)
                        Text(
                          'No warriors match your search or filters.',
                          style: GoogleFonts.sourceSans3(
                            color: kDeepOlive.withOpacity(0.6),
                          ),
                        ),
                    ],
                  ),
                ),
                if (filteredDocs.isNotEmpty)
                  SliverFixedExtentList.builder(
                    itemExtent: 116.0,
                    itemCount: filteredDocs.length,
                    itemBuilder: (context, index) {
                      final doc = filteredDocs[index];
                      final data = doc.data() as Map<String, dynamic>;
                      final child = Child.fromMap(doc.id, data);

                      final warriorName = data['name'] ?? child.name;
                      final initial = warriorName.toString().isNotEmpty
                          ? warriorName.toString()[0].toUpperCase()
                          : 'W';

                      final List completedCodes =
                          (data['codesCompleted'] as List?) ?? const [];
                      final int level = 1 + (completedCodes.length ~/ 5);
                      final parentName =
                          data['parentName'] ?? 'No Parent Assigned';
                      final String branch =
                          (data['branch'] ?? '').toString().trim();
                      final String branchLabel =
                          branch.isNotEmpty ? branch : 'No Branch';
                      final currentCodeId =
                          data['currentCodeId'] ?? data['currentCode'];
                      final String feeStatus =
                          (data['feeStatus'] ?? child.feeStatus)
                              .toString()
                              .toLowerCase();
                      final bool isPaid = feeStatus == 'paid';
                      final bool isBirthday =
                          _isWarriorBirthdayToday(data, now: now);

                      bool isStagnated = false;
                      final lastActive = data['lastActive'];
                      if (lastActive is Timestamp) {
                        if (now.difference(lastActive.toDate()).inDays >= 7) {
                          isStagnated = true;
                        }
                      }

                      final rawPhotoData = data['photoBase64'] ??
                          data['photoUrl'] ??
                          data['pfpUrl'];
                      final String photoStr =
                          rawPhotoData?.toString().trim() ?? '';
                      ImageProvider? imageProvider;
                      if (photoStr.isNotEmpty) {
                        final cacheKey = '${doc.id}_${photoStr.hashCode}';
                        imageProvider = _avatarCache[cacheKey];
                        if (imageProvider == null) {
                          final baseProvider =
                              Base64ImageCache.provider(photoStr);
                          if (baseProvider != null) {
                            imageProvider = ResizeImage(
                              baseProvider,
                              width: 96,
                              height: 96,
                            );
                            _avatarCache[cacheKey] = imageProvider;
                          }
                        }
                      }
                      final bool hasValidImage = imageProvider != null;

                      return RepaintBoundary(
                        key: ValueKey(doc.id),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            gradient: isBirthday
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFFFCE7F3),
                                      Color(0xFFE0F2FE),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  )
                                : null,
                            color: isBirthday
                                ? null
                                : (isStagnated
                                    ? Colors.red.shade50.withOpacity(0.7)
                                    : Colors.white),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isBirthday
                                  ? const Color(0xFFF472B6)
                                  : (isStagnated
                                      ? Colors.red.withOpacity(0.3)
                                      : kDeepOlive.withOpacity(0.12)),
                              width: isBirthday ? 1.5 : 1,
                            ),
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () =>
                                  _showWarriorProfileDialog(child, data),
                              child: Stack(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        CircleAvatar(
                                          radius: 24,
                                          backgroundColor: kDeepOlive,
                                          backgroundImage: hasValidImage
                                              ? imageProvider
                                              : null,
                                          child: !hasValidImage
                                              ? Text(
                                                  initial,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Flexible(
                                                          child: Text(
                                                            warriorName
                                                                .toString(),
                                                            style:
                                                                _cardTitleStyle,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                          ),
                                                        ),
                                                        if (isBirthday) ...[
                                                          const SizedBox(
                                                              width: 6),
                                                          Container(
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                              horizontal: 7,
                                                              vertical: 2,
                                                            ),
                                                            decoration:
                                                                BoxDecoration(
                                                              color: Colors
                                                                  .white
                                                                  .withOpacity(
                                                                      0.85),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          10),
                                                              border:
                                                                  Border.all(
                                                                color: const Color(
                                                                    0xFFF472B6),
                                                              ),
                                                            ),
                                                            child: Text(
                                                              '🎂 🎉',
                                                              style: _badgeStyle
                                                                  .copyWith(
                                                                color: const Color(
                                                                    0xFF9D174D),
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 1),
                                                    Text(
                                                      'Parent: $parentName',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: _cardSubStyle,
                                                    ),
                                                    const SizedBox(height: 1),
                                                    Text(
                                                      'Branch: $branchLabel',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: _cardSubStyle,
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                              right: 28),
                                                      child:
                                                          _buildCurrentCodeTitle(
                                                        currentCodeId,
                                                        _codeTitlesById,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: level > 1
                                                          ? kTerracotta
                                                          : Colors
                                                              .grey.shade300,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              10),
                                                    ),
                                                    child: Text(
                                                      'Level $level',
                                                      style:
                                                          _badgeStyle.copyWith(
                                                        color: level > 1
                                                            ? Colors.white
                                                            : kDeepOlive,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: isPaid
                                                          ? const Color(
                                                              0xFFE8F5E9)
                                                          : const Color(
                                                              0xFFFFEBEE),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: Text(
                                                      isPaid
                                                          ? 'Fee: PAID'
                                                          : 'Fee: DUE',
                                                      style: _feeBadgeStyle
                                                          .copyWith(
                                                        color: isPaid
                                                            ? Colors
                                                                .green.shade800
                                                            : Colors
                                                                .red.shade800,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Positioned(
                                    right: 6,
                                    bottom: 6,
                                    child: SizedBox(
                                      height: 28,
                                      width: 28,
                                      child: PopupMenuButton<String>(
                                        padding: EdgeInsets.zero,
                                        iconSize: 20,
                                        icon: Icon(
                                          Icons.more_vert,
                                          color: kDeepOlive.withOpacity(0.7),
                                        ),
                                        onSelected: (val) {
                                          if (val == 'edit') {
                                            _showCoachEditWarriorDialog(
                                              childId: child.id,
                                              currentName:
                                                  warriorName.toString(),
                                              currentAge: child.age,
                                              currentStatus: data['status'] ??
                                                  'in_progress',
                                              currentBranch:
                                                  data['branch'] ?? '',
                                            );
                                          } else if (val == 'parent') {
                                            _showAssignParentDialog(
                                                childId: child.id);
                                          } else if (val == 'remove') {
                                            _confirmRemoveWarrior(
                                              childId: child.id,
                                              warriorName:
                                                  warriorName.toString(),
                                            );
                                          }
                                        },
                                        itemBuilder: (context) => [
                                          const PopupMenuItem(
                                            value: 'edit',
                                            child: Text('Edit Profile'),
                                          ),
                                          const PopupMenuItem(
                                            value: 'parent',
                                            child: Text('Assign Parent'),
                                          ),
                                          const PopupMenuItem(
                                            value: 'remove',
                                            child: Text('Remove Warrior'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            );
          },
        ),
      ),
    ];
  }

  Widget _buildCurrentCodeTitle(
    dynamic codeId,
    Map<String, String> codeTitlesById,
  ) {
    final id = codeId?.toString().trim() ?? '';
    final String displayTitle;

    if (id.isEmpty) {
      displayTitle = 'Code #1: Focus & Discipline';
    } else if (codeTitlesById.containsKey(id)) {
      displayTitle = codeTitlesById[id]!;
    } else if (_isLoadingCodes) {
      displayTitle = 'Loading...';
    } else {
      displayTitle = id;
    }

    return Text(
      'Current: $displayTitle',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _cardCodeStyle,
    );
  }

  Widget _buildBirthdayBannerSection(List<QueryDocumentSnapshot> allDocs) {
    if (allDocs.isEmpty) {
      return const SizedBox.shrink();
    }

    final now = DateTime.now();
    final birthdayDocs = allDocs.where((doc) {
          final data = doc.data() as Map<String, dynamic>;
          final status = data['status'] ?? 'in_progress';
          if (status == 'pending_coach_approval') return false;
          return _isWarriorBirthdayToday(data, now: now);
        }).toList();

        if (birthdayDocs.isEmpty) {
          return const SizedBox.shrink();
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 20),
          child: Column(
            children: birthdayDocs.map((doc) {
              final data = doc.data() as Map<String, dynamic>;
              final child = Child.fromMap(doc.id, data);
              final warriorName =
                  (data['name'] ?? child.name).toString().trim();
              final initial = warriorName.isNotEmpty
                  ? warriorName[0].toUpperCase()
                  : 'W';

              final rawPhotoData =
                  data['photoBase64'] ?? data['photoUrl'] ?? data['pfpUrl'];
              final ImageProvider? avatarProvider = (rawPhotoData != null &&
                      rawPhotoData.toString().trim().isNotEmpty)
                  ? Base64ImageCache.provider(rawPhotoData.toString())
                  : null;

              return Container(
                margin: EdgeInsets.only(
                  bottom: doc == birthdayDocs.last ? 0 : 10,
                ),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [
                      Color(0xFFFCE7F3),
                      Color(0xFFE0F2FE),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFF472B6),
                    width: 1.5,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _showWarriorProfileDialog(child, data),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: kDeepOlive,
                            backgroundImage: avatarProvider,
                            child: avatarProvider == null
                                ? Text(
                                    initial,
                                    style: GoogleFonts.sourceSans3(
                                      color: kWarmCream,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "🎂 It's $warriorName's Birthday! 🎉",
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: const Color(0xFF9D174D),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  "Tap to open $warriorName's warrior profile",
                                  style: GoogleFonts.sourceSans3(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: kDeepOlive.withOpacity(0.75),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.arrow_forward_ios,
                            size: 16,
                            color: Color(0xFF9D174D),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
  }

  Widget _buildLeaderboardManagementCard(BuildContext context) {
    return Card(
      color: const Color(0xFFFFF8E1),
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFFFE082)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: Colors.amber.shade700,
          radius: 18,
          child: const Icon(Icons.emoji_events, color: Colors.white, size: 20),
        ),
        title: Text(
          'Leaderboard Management',
          style: GoogleFonts.sourceSans3(
            fontWeight: FontWeight.bold,
            color: kDeepOlive,
            fontSize: 15,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Manage rankings, points, and badge awards',
            style: GoogleFonts.sourceSans3(
              color: kDeepOlive.withOpacity(0.75),
              fontSize: 13,
            ),
          ),
        ),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16, color: kDeepOlive),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => AdminWarriorLeaderboardScreen()),
          );
        },
      ),
    );
  }

  Widget _buildNeedsANudgeBanner(
    BuildContext context,
    List<QueryDocumentSnapshot> allDocs,
  ) {
    String subtitleText =
        'See which warriors are currently stuck on each code.';

    if (allDocs.isNotEmpty && _codeTitlesById.isNotEmpty) {
      final Map<String, int> codeStuckCounts = {};
      for (final childDoc in allDocs) {
            final data = childDoc.data() as Map<String, dynamic>;
            final status = data['status'] ?? 'in_progress';
            if (status == 'pending_coach_approval') continue;

            final currentCodeId =
                (data['currentCodeId'] ?? '').toString().trim();
            if (currentCodeId.isNotEmpty) {
              codeStuckCounts[currentCodeId] =
                  (codeStuckCounts[currentCodeId] ?? 0) + 1;
            }
          }

          if (codeStuckCounts.isNotEmpty) {
            final int maxCount =
                codeStuckCounts.values.reduce((a, b) => a > b ? a : b);
            if (maxCount > 0) {
              final List<String> tiedCodeNames = [];
              codeStuckCounts.forEach((codeId, count) {
                if (count == maxCount) {
                  tiedCodeNames.add(_codeTitlesById[codeId] ?? 'Code');
                }
              });

              if (tiedCodeNames.isNotEmpty) {
                subtitleText =
                    '$maxCount warriors stuck on: ${tiedCodeNames.join(', ')}';
              }
            }
          }
        }

        return Card(
          color: const Color(0xFFFFEBEE),
          margin: EdgeInsets.zero,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: Colors.red.shade200),
          ),
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: CircleAvatar(
              backgroundColor: Colors.red.shade700,
              radius: 18,
              child: const Icon(Icons.notification_important,
                  color: Colors.white, size: 20),
            ),
            title: Text(
              'Code Progress',
              style: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
                fontSize: 15,
              ),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                subtitleText,
                style: GoogleFonts.sourceSans3(
                  color: kDeepOlive.withOpacity(0.75),
                  fontSize: 13,
                ),
              ),
            ),
            trailing: const Icon(Icons.arrow_forward_ios,
                size: 16, color: kDeepOlive),
            onTap: _showNeedsANudgePopup,
          ),
        );
  }

  Widget _buildCoachPostsSection() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirestoreLive.query(
        'notices.latest',
        () => _firestore
            .collection('notices')
            .orderBy('createdAt', descending: true)
            .limit(1),
      ),
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const SizedBox.shrink();
        }

        final doc = snapshot.data!.docs.first;
        final data = doc.data() as Map<String, dynamic>;
        final title = data['title'] ?? 'Announcement';
        final content = data['content'] ?? '';
        final Timestamp? createdTimestamp = data['createdAt'] as Timestamp?;
        final timeAgo = _getRelativeTime(createdTimestamp?.toDate());

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Latest Announcement Sent',
                  style: GoogleFonts.sourceSans3(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: kDeepOlive,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CoachSentNotificationsScreen(),
                      ),
                    );
                  },
                  child: Text(
                    'View All History',
                    style: GoogleFonts.sourceSans3(
                      color: kTerracotta,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Card(
              color: const Color(0xFFFFF8E1),
              margin: EdgeInsets.zero,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: Color(0xFFFFE082)),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: const CircleAvatar(
                  backgroundColor: kTerracotta,
                  radius: 18,
                  child: Icon(Icons.campaign, color: Colors.white, size: 20),
                ),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: GoogleFonts.sourceSans3(
                          fontWeight: FontWeight.bold,
                          color: kDeepOlive,
                          fontSize: 15,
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
                  child: Text(
                    content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.sourceSans3(
                      color: kDeepOlive.withOpacity(0.75),
                      fontSize: 13,
                    ),
                  ),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline, color: Colors.grey, size: 20),
                  onPressed: () async {
                    await _firestore.collection('notices').doc(doc.id).delete();
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildApprovalsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Code Approval Queue',
          style: GoogleFonts.sourceSans3(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: kDeepOlive,
          ),
        ),
        const SizedBox(height: 10),
        StreamBuilder<QuerySnapshot>(
          stream: FirestoreLive.query(
            'approvals_queue.pending',
            () => _firestore
                .collection('approvals_queue')
                .where('status', isEqualTo: 'pending'),
          ),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator(color: kTerracotta));
            }

            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: kDeepOlive.withOpacity(0.12)),
                ),
                child: Text(
                  'No pending code approvals in queue.',
                  style: GoogleFonts.sourceSans3(
                    color: kDeepOlive.withOpacity(0.6),
                    fontSize: 13,
                  ),
                ),
              );
            }

            final pendingDocs = snapshot.data!.docs;

            return Column(
              children: List.generate(pendingDocs.length, (index) {
                final doc = pendingDocs[index];
                final data = doc.data() as Map<String, dynamic>;
                final approvalId = doc.id;
                final childId = data['childId'] ?? '';
                final codeId = data['codeId'] ?? '';
                final childName = data['childName'] ?? 'Warrior';
                final codeTitle = data['codeTitle'] ?? 'Code Submission';
                final note = data['note'] ?? '';
                final base64Image = data['photoBase64'] ?? '';
                final Timestamp? submittedAt = data['submittedAt'] as Timestamp?;
                final timeAgo = _getRelativeTime(submittedAt?.toDate());

                return Card(
                  color: Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: kDeepOlive.withOpacity(0.12)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              childName,
                              style: GoogleFonts.sourceSans3(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color: kDeepOlive,
                              ),
                            ),
                            if (timeAgo.isNotEmpty)
                              Text(
                                timeAgo,
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 12,
                                  color: kDeepOlive.withOpacity(0.5),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          codeTitle,
                          style: GoogleFonts.sourceSans3(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: kTerracotta,
                          ),
                        ),
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            '"$note"',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 13,
                              fontStyle: FontStyle.italic,
                              color: kDeepOlive.withOpacity(0.8),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        if (base64Image.isNotEmpty) ...[
                          GestureDetector(
                            onTap: () => _showFullScreenImage(context, base64Image, 'approval_$approvalId'),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Hero(
                                tag: 'approval_$approvalId',
                                child: CachedBase64Image(
                                  source: base64Image,
                                  height: 160,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                  decodeWidth: 720,
                                  decodeHeight: 160,
                                  errorBuilder: (_, __, ___) => const Text('Failed to load proof image'),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Builder(
                          builder: (context) {
                            final bool isApproving =
                                _approvingSubmissionIds.contains(approvalId);

                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.end,
                              children: [
                                OutlinedButton.icon(
                                  onPressed: isApproving
                                      ? null
                                      : () => _showSendBackNoteDialog(
                                            approvalId,
                                            childId,
                                            codeId,
                                            childName,
                                          ),
                                  icon: const Icon(
                                    Icons.close,
                                    size: 16,
                                    color: kTerracotta,
                                  ),
                                  label: const Text('Send Back'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: kTerracotta,
                                    side: const BorderSide(color: kTerracotta),
                                  ),
                                ),

                                // Approve Button
                                ElevatedButton(
                                  onPressed: isApproving
                                      ? null
                                      : () => _approveSubmission(
                                            approvalId,
                                            childId,
                                            codeId,
                                          ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: kDeepOlive,
                                    foregroundColor: kWarmCream,
                                    disabledBackgroundColor:
                                        kDeepOlive.withOpacity(0.75),
                                  ),
                                  child: isApproving
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                              kWarmCream,
                                            ),
                                          ),
                                        )
                                      : const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.check, size: 16),
                                            SizedBox(width: 6),
                                            Text('Approve'),
                                          ],
                                        ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ],
    );
  }

  Widget _buildPendingWarriorsSection(List<QueryDocumentSnapshot> allDocs) {
    final pendingDocs = allDocs.where((doc) {
      final data = doc.data() as Map<String, dynamic>;
      return (data['status'] ?? 'in_progress') == 'pending_coach_approval';
    }).toList();

    if (pendingDocs.isEmpty) {
      return const SizedBox.shrink();
    }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'New Registration Requests (${pendingDocs.length})',
              style: GoogleFonts.sourceSans3(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kTerracotta,
              ),
            ),
            const SizedBox(height: 8),
            ...List.generate(pendingDocs.length, (index) {
                final doc = pendingDocs[index];
                final data = doc.data() as Map<String, dynamic>;
                final childName = data['name'] ?? 'Warrior';
                final age = data['age'] ?? 0;
                final parentName = data['parentName'] ?? 'Parent';

                return Card(
                  color: Colors.white,
                  margin: const EdgeInsets.only(bottom: 12),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: kTerracotta, width: 1.5),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              childName,
                              style: GoogleFonts.sourceSans3(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: kDeepOlive,
                              ),
                            ),
                            Text(
                              'Age: $age',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: kDeepOlive.withOpacity(0.7),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Parent: $parentName',
                          style: GoogleFonts.sourceSans3(
                            fontSize: 13,
                            color: kDeepOlive.withOpacity(0.75),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _rejectWarriorRegistration(doc.id),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.red,
                                  side: const BorderSide(color: Colors.red),
                                ),
                                child: const Text('Decline'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => _approveWarriorRegistration(doc.id),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: kDeepOlive,
                                  foregroundColor: kWarmCream,
                                ),
                                child: const Text('Approve Warrior'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            const SizedBox(height: 20),
          ],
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


  

  void _showEventPopup(Map<String, dynamic> data, String docId) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    final category = (data['category'] ?? 'EVENT').toString().toUpperCase();
    final title = (data['title'] ?? 'Upcoming Event').toString();
    final description =
        (data['description'] ?? 'No details provided.').toString();

    String formattedDate = 'Date TBA';
    final rawDate = data['eventDate'];
    if (rawDate is Timestamp) {
      final dt = rawDate.toDate();
      formattedDate = '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } else if (rawDate != null && rawDate.toString().isNotEmpty) {
      formattedDate = rawDate.toString();
    }

    String? eventPhotoBase64 =
        (data['photoBase64'] ?? data['imageUrl']) as String?;
    Uint8List? cachedImageBytes;

    if (eventPhotoBase64 != null &&
        eventPhotoBase64.isNotEmpty &&
        !eventPhotoBase64.startsWith('http')) {
      try {
        final cleaned = eventPhotoBase64.contains(',')
            ? eventPhotoBase64.split(',').last
            : eventPhotoBase64;
        cachedImageBytes = base64Decode(cleaned);
      } catch (_) {
        cachedImageBytes = null;
      }
    }

    bool isUpdatingImage = false;
    final ImagePicker picker = ImagePicker();

    showDialog(
      context: context,
      barrierDismissible: !isUpdatingImage,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickAndSaveEventImage() async {
            if (isUpdatingImage) return;
            try {
              final XFile? file = await picker.pickImage(
                source: ImageSource.gallery,
                maxWidth: 1440,
                maxHeight: 1440,
                imageQuality: 80,
              );

              if (file == null) return;

              final bytes = await file.readAsBytes();
              final base64Str = base64Encode(bytes);

              setDialogState(() {
                isUpdatingImage = true;
                cachedImageBytes = bytes;
                eventPhotoBase64 = base64Str;
              });

              await _firestore.collection('events').doc(docId).update({
                'photoBase64': base64Str,
                'updatedAt': FieldValue.serverTimestamp(),
              });

              if (dialogCtx.mounted) {
                setDialogState(() => isUpdatingImage = false);
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  const SnackBar(
                    content: Text('Event image updated!'),
                    backgroundColor: kDeepOlive,
                  ),
                );
              }
            } catch (e) {
              if (dialogCtx.mounted) {
                setDialogState(() => isUpdatingImage = false);
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text('Failed to update image: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          }

          Future<void> removeEventImage() async {
            if (isUpdatingImage) return;
            setDialogState(() => isUpdatingImage = true);
            try {
              await _firestore.collection('events').doc(docId).update({
                'photoBase64': '',
                'imageUrl': '',
                'updatedAt': FieldValue.serverTimestamp(),
              });

              if (dialogCtx.mounted) {
                setDialogState(() {
                  eventPhotoBase64 = '';
                  cachedImageBytes = null;
                  isUpdatingImage = false;
                });
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  const SnackBar(
                    content: Text('Event image removed.'),
                    backgroundColor: kDeepOlive,
                  ),
                );
              }
            } catch (e) {
              if (dialogCtx.mounted) {
                setDialogState(() => isUpdatingImage = false);
              }
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text('Failed to remove image: $e'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            }
          }

          final bool hasImage = eventPhotoBase64 != null &&
              eventPhotoBase64!.isNotEmpty &&
              (eventPhotoBase64!.startsWith('http') ||
                  cachedImageBytes != null);

          return PopScope(
            canPop: !isUpdatingImage,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              contentPadding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: kTerracotta.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        category,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.9,
                          color: kTerracotta,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      title,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: kDeepOlive,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.event_outlined,
                          size: 16,
                          color: kTerracotta,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formattedDate,
                          style: GoogleFonts.sourceSans3(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: kDeepOlive.withOpacity(0.75),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Full-aspect Event Image Display & Picker
                    if (hasImage) ...[
                      Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: CachedBase64Image(
                                    source: eventPhotoBase64,
                                    bytes: cachedImageBytes,
                                    width: double.infinity,
                                    fit: BoxFit.fitWidth,
                                    decodeWidth: 720,
                                  ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: GestureDetector(
                              onTap:
                                  isUpdatingImage ? null : removeEventImage,
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: const BoxDecoration(
                                  color: Colors.black54,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed:
                            isUpdatingImage ? null : pickAndSaveEventImage,
                        icon: isUpdatingImage
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: kTerracotta,
                                ),
                              )
                            : const Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 18,
                                color: kTerracotta,
                              ),
                        label: Text(
                          isUpdatingImage
                              ? 'Saving Image...'
                              : (hasImage
                                  ? 'Change Event Image'
                                  : 'Add Event Image'),
                          style: GoogleFonts.sourceSans3(
                            color: kDeepOlive,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(
                            color: kDeepOlive.withOpacity(0.22),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ),

                    const Divider(height: 24),
                    Text(
                      description,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 15,
                        height: 1.45,
                        color: kDeepOlive.withOpacity(0.88),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isUpdatingImage
                      ? null
                      : () {
                          Navigator.pop(dialogCtx);
                          _confirmDeleteItem(
                            collection: 'events',
                            docId: docId,
                            title: title,
                          );
                        },
                  child: Text(
                    'Delete',
                    style: GoogleFonts.sourceSans3(
                      color: Colors.red.shade700,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed:
                      isUpdatingImage ? null : () => Navigator.pop(dialogCtx),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kDeepOlive,
                    foregroundColor: kWarmCream,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showClassMomentPopup(Map<String, dynamic> data, String docId) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];

    final title = (data['title'] ?? 'Class Highlight').toString();
    final caption = (data['caption'] ?? '').toString().trim();
    final videoUrl = (data['videoUrl'] ?? '').toString().trim();
    final isVideo = (data['isVideo'] == true) || videoUrl.isNotEmpty;
    final isUploadedVideo = videoUrl.contains('firebasestorage.googleapis.com');
    final rawBase64 = (data['photoBase64'] ?? '').toString().trim();

    String postedDate = '';
    final createdAt = data['createdAt'];
    if (createdAt is Timestamp) {
      final dt = createdAt.toDate();
      postedDate = '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    }

    final bool hasImage = rawBase64.isNotEmpty;

    Future<void> openVideo() async {
      if (videoUrl.isEmpty) return;
      final uri = Uri.tryParse(videoUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        contentPadding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hasImage)
                  GestureDetector(
                    onTap: () => _showFullScreenImage(
                      context,
                      rawBase64,
                      'moment_$docId',
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CachedBase64Image(
                            source: rawBase64,
                            width: double.infinity,
                            fit: BoxFit.fitWidth,
                            decodeWidth: 720,
                          ),
                        if (isVideo)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.6),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 34,
                            ),
                          ),
                        Positioned(
                          bottom: 8,
                          right: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.55),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.fullscreen,
                                  color: Colors.white,
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Tap to zoom',
                                  style: GoogleFonts.sourceSans3(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    ),
                  )
                else if (isVideo)
                InkWell(
                  onTap: videoUrl.isNotEmpty ? openVideo : null,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: double.infinity,
                    height: 150,
                    decoration: BoxDecoration(
                      color: kDeepOlive.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.play_circle_fill_rounded,
                          size: 50,
                          color: kTerracotta,
                        ),
                        if (videoUrl.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            isUploadedVideo
                                ? 'Tap to Play Uploaded Video'
                                : 'Tap to Open Video / Reel',
                            style: GoogleFonts.sourceSans3(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: kDeepOlive,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              if (postedDate.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'Posted $postedDate',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: kTerracotta,
                    ),
                  ),
                ),
              Text(
                title,
                style: GoogleFonts.sourceSans3(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: kDeepOlive,
                ),
              ),
              if (caption.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  caption,
                  style: GoogleFonts.sourceSans3(
                    fontSize: 15,
                    height: 1.45,
                    color: kDeepOlive.withOpacity(0.85),
                  ),
                ),
              ],
              if (isVideo && videoUrl.isNotEmpty) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: openVideo,
                    icon: Icon(
                      isUploadedVideo
                          ? Icons.play_circle_outline_rounded
                          : Icons.open_in_new_rounded,
                      color: kTerracotta,
                      size: 18,
                    ),
                    label: Text(
                      isUploadedVideo
                          ? 'Watch Uploaded Video'
                          : 'Open Video / Reel Link',
                      style: GoogleFonts.sourceSans3(
                        color: kDeepOlive,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: kTerracotta.withOpacity(0.5)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                if (!isUploadedVideo) ...[
                  const SizedBox(height: 6),
                  SelectableText(
                    videoUrl,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 12,
                      color: kDeepOlive.withOpacity(0.65),
                    ),
                  ),
                ],
              ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              _confirmDeleteItem(
                collection: 'highlights',
                docId: docId,
                title: title,
                videoUrl: videoUrl,
              );
            },
            child: Text(
              'Delete',
              style: GoogleFonts.sourceSans3(
                color: Colors.red.shade700,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogCtx),
            style: ElevatedButton.styleFrom(
              backgroundColor: kDeepOlive,
              foregroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteItem({
    required String collection,
    required String docId,
    required String title,
    String? videoUrl,
  }) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Delete Item',
          style: GoogleFonts.sourceSans3(
            fontWeight: FontWeight.bold,
            color: kDeepOlive,
          ),
        ),
        content: Text(
          'Are you sure you want to delete "$title"?',
          style: GoogleFonts.sourceSans3(color: kDeepOlive),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text(
              'Cancel',
              style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.7)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              if (videoUrl != null &&
                  videoUrl.contains('firebasestorage.googleapis.com')) {
                try {
                  await FirebaseStorage.instance.refFromURL(videoUrl).delete();
                } catch (e) {
                  debugPrint('Storage video cleanup skipped: $e');
                }
              }

              await _firestore.collection(collection).doc(docId).delete();
              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}