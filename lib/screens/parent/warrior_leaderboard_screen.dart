import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/child.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class _WarriorTierStyle {
  final int level;
  final String name;
  final String emoji;
  final Color badgeBg;
  final Color badgeBorder;
  final Color badgeText;
  final Color bannerBg;
  final Color bannerBorder;
  final Color bannerTitle;
  final Color bannerBody;

  const _WarriorTierStyle({
    required this.level,
    required this.name,
    required this.emoji,
    required this.badgeBg,
    required this.badgeBorder,
    required this.badgeText,
    required this.bannerBg,
    required this.bannerBorder,
    required this.bannerTitle,
    required this.bannerBody,
  });
}

class WarriorLeaderboardScreen extends StatelessWidget {
  const WarriorLeaderboardScreen({super.key});

  _WarriorTierStyle _tierStyleForCompletedCodes(int completedCodesCount) {
    final int level = (1 + (completedCodesCount ~/ 5)).clamp(1, 5);

    switch (level) {
      case 1:
        return const _WarriorTierStyle(
          level: 1,
          name: 'Recruit',
          emoji: '🛡️',
          badgeBg: Color(0xFFF5F3EF),
          badgeBorder: Color(0xFFD6D0C4),
          badgeText: Color(0xFF3F3A32),
          bannerBg: Color(0xFFF5F3EF),
          bannerBorder: Color(0xFFD6D0C4),
          bannerTitle: Color(0xFF3F3A32),
          bannerBody: Color(0xFF5C554A),
        );
      case 2:
        return const _WarriorTierStyle(
          level: 2,
          name: 'Scout',
          emoji: '🧭',
          badgeBg: Color(0xFFFFFBEB),
          badgeBorder: Color(0xFFFDE68A),
          badgeText: Color(0xFF92400E),
          bannerBg: Color(0xFFFFFBEB),
          bannerBorder: Color(0xFFFDE68A),
          bannerTitle: Color(0xFF78350F),
          bannerBody: Color(0xFF92400E),
        );
      case 3:
        return const _WarriorTierStyle(
          level: 3,
          name: 'Guardian',
          emoji: '⚔️',
          badgeBg: Color(0xFFEEF5F0),
          badgeBorder: Color(0xFF9FC2AC),
          badgeText: Color(0xFF1A2F25),
          bannerBg: Color(0xFFEEF5F0),
          bannerBorder: Color(0xFF9FC2AC),
          bannerTitle: Color(0xFF1A2F25),
          bannerBody: Color(0xFF2D4A3C),
        );
      case 4:
        return const _WarriorTierStyle(
          level: 4,
          name: 'Champion',
          emoji: '🏆',
          badgeBg: Color(0xFFFDF2EC),
          badgeBorder: Color(0xFFE8A88E),
          badgeText: Color(0xFF7C2D12),
          bannerBg: Color(0xFFFDF2EC),
          bannerBorder: Color(0xFFE8A88E),
          bannerTitle: Color(0xFF7C2D12),
          bannerBody: Color(0xFF9A3412),
        );
      case 5:
      default:
        return const _WarriorTierStyle(
          level: 5,
          name: 'Warrior',
          emoji: '🌟',
          badgeBg: Color(0xFFFEF3C7),
          badgeBorder: Color(0xFFF59E0B),
          badgeText: Color(0xFF78350F),
          bannerBg: Color(0xFFFEF3C7),
          bannerBorder: Color(0xFFF59E0B),
          bannerTitle: Color(0xFF78350F),
          bannerBody: Color(0xFF92400E),
        );
    }
  }

  String _tierSubheading({
    required String warriorName,
    required int level,
    required int completedCodesCount,
  }) {
    final String safeName =
        warriorName.trim().isEmpty ? 'This warrior' : warriorName.trim();
    const int codesPerTier = 4;
    final int safeLevel = level.clamp(1, 5);
    final int safeCount = completedCodesCount < 0 ? 0 : completedCodesCount;
    final int nextLevelTarget = safeLevel * codesPerTier;
    final int remainingInTier =
        (nextLevelTarget - safeCount).clamp(1, codesPerTier);
    final String codeWord = remainingInTier == 1 ? 'code' : 'codes';

    switch (safeLevel) {
      case 1:
        return '$safeName is a Recruit: just beginning their Warrior journey. Every great Warrior starts here.';
      case 2:
        return '$safeName has risen to Scout: learning fast and growing braver every week.';
      case 3:
        return '$safeName is now a Guardian: strong, patient, and looking out for others. Halfway to Warrior.';
      case 4:
        return '$safeName has become a Champion: one rank from the top, and it shows. Is regularly called for assisting in the class and cheering for their peers.';
      case 5:
      default:
        return '$safeName is a WARRIOR: the highest rank. They’ve lived all the codes. This is who they’ve become. They can stay on to learn how to be a leader and assist in classes and take on more challenges.';
    }
  }

  void _showTierBannerSheet(
    BuildContext context, {
    required Child warrior,
    required int codesCount,
    required int totalTrophies,
  }) {
    final tier = _tierStyleForCompletedCodes(codesCount);
    final subheading = _tierSubheading(
      warriorName: warrior.name,
      level: tier.level,
      completedCodesCount: codesCount,
    );

    showModalBottomSheet(
      context: context,
      backgroundColor: kWarmCream,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
                warrior.name,
                style: GoogleFonts.sourceSans3(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: kDeepOlive,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Age: ${warrior.age} • $codesCount ${codesCount == 1 ? 'Code' : 'Codes'} Completed • $totalTrophies ${totalTrophies == 1 ? 'Trophy' : 'Trophies'}',
                style: GoogleFonts.sourceSans3(
                  fontSize: 13,
                  color: kDeepOlive.withOpacity(0.7),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: tier.bannerBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tier.bannerBorder,
                    width: tier.level == 5 ? 2.0 : 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${tier.emoji} Level ${tier.level} - ${tier.name}',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: tier.bannerTitle,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subheading,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        height: 1.4,
                        color: tier.bannerBody,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore firestore = FirebaseFirestore.instance;
    final String? currentUserId = FirebaseAuth.instance.currentUser?.uid;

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
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ShaderMask(
              shaderCallback: (bounds) => const LinearGradient(
                colors: [Colors.amber, Colors.orangeAccent],
              ).createShader(bounds),
              child: const Icon(Icons.emoji_events, color: Colors.white, size: 26),
            ),
            const SizedBox(width: 8),
            Text(
              'Warrior Leaderboard',
              style: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                color: kDeepOlive,
              ),
            ),
          ],
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: firestore.collection('children').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: kTerracotta),
            );
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return Center(
              child: Text(
                'No warriors found.',
                style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.6)),
              ),
            );
          }

          final docs = snapshot.data!.docs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            return (data['status'] ?? 'in_progress') != 'pending_coach_approval';
          }).toList();

          final warriorsData = docs.map((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final child = Child.fromMap(doc.id, data);
            final List<dynamic> trophies =
                List<dynamic>.from(data['trophiesEarned'] ?? []);
            final Set<String> uniqueCodes =
                (data['codesCompleted'] as List? ?? [])
                    .map((e) => e.toString().trim())
                    .where((id) => id.isNotEmpty)
                    .toSet();

            final int totalTrophies = trophies.length;
            final int codesCount = uniqueCodes.length;
            final String parentId = (data['parentId'] ??
                    data['parent_id'] ??
                    data['parentUid'] ??
                    '')
                .toString()
                .trim();
            final tier = _tierStyleForCompletedCodes(codesCount);

            return {
              'child': child,
              'totalTrophies': totalTrophies,
              'codesCount': codesCount,
              'level': tier.level,
              'parentId': parentId,
            };
          }).toList();

          warriorsData.sort((a, b) {
            final int trophiesA = a['totalTrophies'] as int;
            final int trophiesB = b['totalTrophies'] as int;
            if (trophiesA != trophiesB) {
              return trophiesB.compareTo(trophiesA);
            }
            final int codesA = a['codesCount'] as int;
            final int codesB = b['codesCount'] as int;
            return codesB.compareTo(codesA);
          });

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: warriorsData.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final item = warriorsData[index];
              final Child warrior = item['child'] as Child;
              final int totalTrophies = item['totalTrophies'] as int;
              final int level = item['level'] as int;
              final int codesCount = item['codesCount'] as int;
              final String parentId = item['parentId'] as String;
              final int rank = index + 1;

              final bool isMyWarrior =
                  currentUserId != null && parentId == currentUserId;
              final tier = _tierStyleForCompletedCodes(codesCount);

              Color rankColor = kDeepOlive.withOpacity(0.1);
              Color textColor = kDeepOlive;
              if (rank == 1) {
                rankColor = const Color(0xFFFFD700);
                textColor = const Color(0xFF78350F);
              } else if (rank == 2) {
                rankColor = const Color(0xFFC0C0C0);
                textColor = const Color(0xFF374151);
              } else if (rank == 3) {
                rankColor = const Color(0xFFCD7F32);
                textColor = const Color(0xFF7C2D12);
              }

              return Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _showTierBannerSheet(
                    context,
                    warrior: warrior,
                    codesCount: codesCount,
                    totalTrophies: totalTrophies,
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isMyWarrior ? const Color(0xFFF0FDF4) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isMyWarrior
                            ? Colors.green.shade400
                            : (rank <= 3
                                ? rankColor.withOpacity(0.6)
                                : kDeepOlive.withOpacity(0.1)),
                        width: isMyWarrior ? 2 : (rank <= 3 ? 1.5 : 1),
                      ),
                      boxShadow: [
                        if (isMyWarrior)
                          BoxShadow(
                            color: Colors.green.withOpacity(0.25),
                            blurRadius: 12,
                            spreadRadius: 2,
                            offset: const Offset(0, 2),
                          )
                        else
                          BoxShadow(
                            color: kDeepOlive.withOpacity(0.03),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: rankColor,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$rank',
                            style: GoogleFonts.sourceSans3(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                              color: rank <= 3 ? textColor : kDeepOlive,
                            ),
                          ),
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
                                      warrior.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.sourceSans3(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: kDeepOlive,
                                      ),
                                    ),
                                  ),
                                  if (isMyWarrior) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.green.shade100,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        'Your Warrior',
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.green.shade800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Age: ${warrior.age}',
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 12,
                                  color: kDeepOlive.withOpacity(0.6),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tier.badgeBg,
                                      borderRadius: BorderRadius.circular(8),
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
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.verified_rounded,
                                        size: 13,
                                        color: kDeepOlive.withOpacity(0.6),
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        '$codesCount ${codesCount == 1 ? 'Code' : 'Codes'}',
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: kDeepOlive.withOpacity(0.65),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Trophies Circle
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFFDE68A),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.emoji_events_rounded,
                                        color: Color(0xFFD97706),
                                        size: 13,
                                      ),
                                      const SizedBox(width: 2),
                                      Text(
                                        '$totalTrophies',
                                        style: GoogleFonts.sourceSans3(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          height: 1.1,
                                          color: const Color(0xFF78350F),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    totalTrophies == 1 ? 'Trophy' : 'Trophies',
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF92400E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            // Level Circle styled with tier colors
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: tier.badgeBg,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: tier.badgeBorder,
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$level',
                                    style: GoogleFonts.sourceSans3(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      height: 1.1,
                                      color: tier.badgeText,
                                    ),
                                  ),
                                  Text(
                                    'Level',
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: tier.badgeText.withOpacity(0.85),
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
          );
        },
      ),
    );
  }
}