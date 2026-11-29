import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class WarriorTier {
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

  const WarriorTier._({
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

  static const WarriorTier recruit = WarriorTier._(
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

  static const WarriorTier scout = WarriorTier._(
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

  static const WarriorTier guardian = WarriorTier._(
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

  static const WarriorTier champion = WarriorTier._(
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

  static const WarriorTier warrior = WarriorTier._(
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

  static const List<WarriorTier> all = [
    recruit,
    scout,
    guardian,
    champion,
    warrior,
  ];

  static int levelFromCompletedCodesCount(int completedCodesCount) {
    final safeCount = completedCodesCount < 0 ? 0 : completedCodesCount;
    return (1 + (safeCount ~/ 4)).clamp(1, 5);
  }

  static WarriorTier fromCompletedCodesCount(int completedCodesCount) {
    switch (levelFromCompletedCodesCount(completedCodesCount)) {
      case 1:
        return recruit;
      case 2:
        return scout;
      case 3:
        return guardian;
      case 4:
        return champion;
      case 5:
      default:
        return warrior;
    }
  }

  String get heading => '$emoji Level $level - $name';

  String subheadingFor({
    required String warriorName,
    required int completedCodesCount,
  }) {
    final safeName =
        warriorName.trim().isEmpty ? 'This warrior' : warriorName.trim();
    final safeCount = completedCodesCount < 0 ? 0 : completedCodesCount;
    final codesNeededForNextLevel = level * 4;
  final remainingInTier = (codesNeededForNextLevel - safeCount).clamp(1, 4);
  final codeWord = remainingInTier == 1 ? 'code' : 'codes';

  switch (level) {
    case 1:
      return '$safeName is a Recruit: just beginning their Warrior journey. Every great Warrior starts here. Complete $remainingInTier more $codeWord to earn Scout status.';
    case 2:
      return '$safeName has risen to Scout: learning fast and growing braver every week. Complete $remainingInTier more $codeWord to earn Guardian status.';
    case 3:
      return '$safeName is now a Guardian: strong, patient, and looking out for others. Halfway to Warrior. Complete $remainingInTier more $codeWord to earn Champion status.';
    case 4:
      return '$safeName has become a Champion: one rank from the top, and it shows. Is regularly called for assisting in the class and cheering for their peers. Complete $remainingInTier more $codeWord to become a Jr. Warrior.';
    }
  }

  Widget buildBanner({
    required String warriorName,
    required int completedCodesCount,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bannerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: bannerBorder,
          width: level == 5 ? 2.0 : 1.5,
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
              color: bannerTitle,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subheadingFor(
              warriorName: warriorName,
              completedCodesCount: completedCodesCount,
            ),
            style: GoogleFonts.sourceSans3(
              fontSize: 13,
              height: 1.4,
              color: bannerBody,
            ),
          ),
        ],
      ),
    );
  }
}