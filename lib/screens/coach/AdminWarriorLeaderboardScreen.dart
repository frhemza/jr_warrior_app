import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../utils/fcm_service.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class _CoachTierStyle {
  final int level;
  final String name;
  final String emoji;
  final Color badgeBg;
  final Color badgeBorder;
  final Color badgeText;

  const _CoachTierStyle({
    required this.level,
    required this.name,
    required this.emoji,
    required this.badgeBg,
    required this.badgeBorder,
    required this.badgeText,
  });
}

class AdminWarriorLeaderboardScreen extends StatefulWidget {
  const AdminWarriorLeaderboardScreen({super.key});

  @override
  State<AdminWarriorLeaderboardScreen> createState() =>
      _AdminWarriorLeaderboardScreenState();
}

class _AdminWarriorLeaderboardScreenState
    extends State<AdminWarriorLeaderboardScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  _CoachTierStyle _tierStyleForCompletedCodes(int completedCodesCount) {
    final int level = (1 + (completedCodesCount ~/ 4)).clamp(1, 5);

    switch (level) {
      case 1:
        return const _CoachTierStyle(
          level: 1,
          name: 'Recruit',
          emoji: '🛡️',
          badgeBg: Color(0xFFF5F3EF),
          badgeBorder: Color(0xFFD6D0C4),
          badgeText: Color(0xFF3F3A32),
        );
      case 2:
        return const _CoachTierStyle(
          level: 2,
          name: 'Scout',
          emoji: '🧭',
          badgeBg: Color(0xFFFFFBEB),
          badgeBorder: Color(0xFFFDE68A),
          badgeText: Color(0xFF92400E),
        );
      case 3:
        return const _CoachTierStyle(
          level: 3,
          name: 'Guardian',
          emoji: '⚔️',
          badgeBg: Color(0xFFEEF5F0),
          badgeBorder: Color(0xFF9FC2AC),
          badgeText: Color(0xFF1A2F25),
        );
      case 4:
        return const _CoachTierStyle(
          level: 4,
          name: 'Champion',
          emoji: '🏆',
          badgeBg: Color(0xFFFDF2EC),
          badgeBorder: Color(0xFFE8A88E),
          badgeText: Color(0xFF7C2D12),
        );
      case 5:
      default:
        return const _CoachTierStyle(
          level: 5,
          name: 'Warrior',
          emoji: '🌟',
          badgeBg: Color(0xFFFEF3C7),
          badgeBorder: Color(0xFFF59E0B),
          badgeText: Color(0xFF78350F),
        );
    }
  }

  // Dialog to Add or Remove Custom Trophies for a Specific Warrior
  void _showManageTrophiesDialog(
    String warriorId,
    String warriorName,
    String parentId,
    List<dynamic> initialTrophies,
  ) {
    final TextEditingController trophyController = TextEditingController();
    List<dynamic> currentTrophies = List<dynamic>.from(initialTrophies);
    bool isAddingTrophy = false;

    showDialog(
      context: context,
      barrierDismissible: !isAddingTrophy,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: kWarmCream,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Manage Trophies: $warriorName',
            style: GoogleFonts.sourceSans3(
              fontWeight: FontWeight.bold,
              color: kDeepOlive,
            ),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Current Trophies / Awards:',
                  style: GoogleFonts.sourceSans3(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: kDeepOlive,
                  ),
                ),
                const SizedBox(height: 8),
                currentTrophies.isEmpty
                    ? Text(
                        'No custom trophies assigned yet.',
                        style: GoogleFonts.sourceSans3(color: Colors.grey),
                      )
                    : ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: currentTrophies.length,
                          itemBuilder: (context, index) {
                            final trophy = currentTrophies[index];
                            final trophyLabel = trophy is Map
                                ? (trophy['title'] ?? trophy['name'] ?? '')
                                    .toString()
                                : trophy.toString();

                            return ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.emoji_events,
                                color: Colors.amber,
                                size: 20,
                              ),
                              title: Text(
                                trophyLabel,
                                style: GoogleFonts.sourceSans3(
                                  color: kDeepOlive,
                                ),
                              ),
                              trailing: IconButton(
                                icon: const Icon(
                                  Icons.remove_circle_outline,
                                  color: Colors.red,
                                  size: 18,
                                ),
                                onPressed: isAddingTrophy
                                    ? null
                                    : () async {
                                  final updatedList =
                                      List<dynamic>.from(currentTrophies)
                                        ..removeAt(index);
                                  await _firestore
                                      .collection('children')
                                      .doc(warriorId)
                                      .update({'trophiesEarned': updatedList});
                                  setDialogState(() {
                                    currentTrophies = updatedList;
                                  });
                                },
                              ),
                            );
                          },
                        ),
                      ),
                const Divider(height: 24),
                TextField(
                  controller: trophyController,
                  enabled: !isAddingTrophy,
                  decoration: InputDecoration(
                    labelText: 'Add Custom Trophy Name',
                    labelStyle: GoogleFonts.sourceSans3(color: kDeepOlive),
                    focusedBorder: const OutlineInputBorder(
                      borderSide: BorderSide(color: kTerracotta),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderSide: BorderSide(
                        color: kDeepOlive.withOpacity(0.3),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: isAddingTrophy ? null : () => Navigator.pop(dialogCtx),
              child: Text(
                'Done',
                style: GoogleFonts.sourceSans3(color: kDeepOlive),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: kTerracotta,
                foregroundColor: Colors.white,
              ),
              onPressed: isAddingTrophy
                  ? null
                  : () async {
                      final newTrophy = trophyController.text.trim();
                      if (newTrophy.isEmpty) return;

                      setDialogState(() => isAddingTrophy = true);
                      try {
                        final updatedList = List<dynamic>.from(currentTrophies)
                          ..add(newTrophy);
                        await _firestore
                            .collection('children')
                            .doc(warriorId)
                            .update({'trophiesEarned': updatedList});

                        debugPrint(
                          'Sending trophy push -> parentId: "$parentId", warriorId: "$warriorId", trophy: "$newTrophy"',
                        );
                        if (parentId.isNotEmpty) {
                          await FcmService.sendTrophyAwardedNotification(
                            parentId: parentId,
                            childName: warriorName,
                            trophyName: newTrophy,
                            childId: warriorId,
                          );
                        } else {
                          debugPrint(
                            'Skipped trophy push: parentId is empty on child doc $warriorId',
                          );
                        }

                        trophyController.clear();
                        setDialogState(() {
                          currentTrophies = updatedList;
                        });
                      } finally {
                        if (dialogCtx.mounted) {
                          setDialogState(() => isAddingTrophy = false);
                        }
                      }
                    },
              child: isAddingTrophy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Text('Add Trophy'),
            ),
          ],
        ),
      ),
    ).whenComplete(trophyController.dispose);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: AppBar(
        backgroundColor: kWarmCream,
        elevation: 0,
        title: Text(
          'Leaderboard Management',
          style: GoogleFonts.sourceSans3(
            fontWeight: FontWeight.bold,
            color: kDeepOlive,
          ),
        ),
        iconTheme: const IconThemeData(color: kDeepOlive),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _firestore.collection('children').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: kTerracotta),
            );
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return Center(
              child: Text(
                'No warriors available on the leaderboard.',
                style: GoogleFonts.sourceSans3(color: kDeepOlive),
              ),
            );
          }

          // Filter out unapproved warriors and sort automatically by trophies, then codes completed
          final docs = snapshot.data!.docs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            return (data['status'] ?? 'in_progress') != 'pending_coach_approval';
          }).toList()
            ..sort((a, b) {
              final dataA = a.data() as Map<String, dynamic>;
              final dataB = b.data() as Map<String, dynamic>;

              final trophiesA = List<dynamic>.from(dataA['trophiesEarned'] ?? []);
              final trophiesB = List<dynamic>.from(dataB['trophiesEarned'] ?? []);
              if (trophiesA.length != trophiesB.length) {
                return trophiesB.length.compareTo(trophiesA.length);
              }

              final codesA = List<dynamic>.from(dataA['codesCompleted'] ?? []);
              final codesB = List<dynamic>.from(dataB['codesCompleted'] ?? []);
              return codesB.length.compareTo(codesA.length);
            });

          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '💡 Tip: Rankings update automatically based on trophies and codes completed. Tap a warrior to manage trophies.',
                  style: GoogleFonts.sourceSans3(
                    fontSize: 13,
                    color: kDeepOlive.withOpacity(0.7),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data() as Map<String, dynamic>;
                      final String name =
                          data['name']?.toString() ?? 'Unnamed Warrior';
                      final String parentId = (data['parentId'] ??
                              data['parent_id'] ??
                              data['parentUid'] ??
                              '')
                          .toString()
                          .trim();
                      final dynamic age = data['age'] ?? 0;
                      final List<dynamic> trophies =
                          List<dynamic>.from(data['trophiesEarned'] ?? []);
                      final Set<String> uniqueCodes =
                          (data['codesCompleted'] as List? ?? [])
                              .map((e) => e.toString().trim())
                              .where((id) => id.isNotEmpty)
                              .toSet();
                      final int codesCount = uniqueCodes.length;
                      final tier = _tierStyleForCompletedCodes(codesCount);
                      final int level = tier.level;

                      final int totalTrophies = trophies.length;
                      final int rank = index + 1;

                      return Card(
                        key: ValueKey(doc.id),
                        color: Colors.white,
                        elevation: 1,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _showManageTrophiesDialog(
                            doc.id,
                            name,
                            parentId,
                            trophies,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                // Rank Circle Avatar
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: rank == 1
                                      ? Colors.amber
                                      : kDeepOlive.withOpacity(0.1),
                                  child: Text(
                                    '$rank',
                                    style: GoogleFonts.sourceSans3(
                                      fontWeight: FontWeight.bold,
                                      color: rank == 1 ? Colors.white : kDeepOlive,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),

                                // Name, Age, Tier Pill, & Codes Completed Stacked
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: GoogleFonts.sourceSans3(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 16,
                                          color: kDeepOlive,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Age: $age years old',
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 13,
                                          color: kDeepOlive.withOpacity(0.7),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: tier.badgeBg,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: tier.badgeBorder,
                                              ),
                                            ),
                                            child: Text(
                                              '${tier.emoji} ${tier.name}',
                                              style: GoogleFonts.sourceSans3(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                color: tier.badgeText,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            'Codes Completed: $codesCount',
                                            style: GoogleFonts.sourceSans3(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: kTerracotta,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),

                                // Dual Badges (Trophies & Tier-Styled Level Pill)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // 1. Trophies Badge Circle
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade50,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: Colors.amber.shade300,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.military_tech,
                                            color: Colors.amber,
                                            size: 16,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '$totalTrophies',
                                            style: GoogleFonts.sourceSans3(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.brown.shade900,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),

                                    // 2. Tier-Styled Level Pill
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tier.badgeBg,
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: tier.badgeBorder,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.shield_outlined,
                                            color: tier.badgeText,
                                            size: 15,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Level $level',
                                            style: GoogleFonts.sourceSans3(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: tier.badgeText,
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
                        ),
                      );
                    },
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