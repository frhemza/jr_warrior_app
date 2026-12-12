import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

const Color _kDeepOlive = Color(0xFF1A2F25);
const Color _kWarmCream = Color(0xFFFBF9F5);

class TrophyCelebrationDialog extends StatelessWidget {
  final String childName;
  final String trophyName;
  final String? childPhotoBase64OrUrl;

  const TrophyCelebrationDialog({
    super.key,
    required this.childName,
    required this.trophyName,
    this.childPhotoBase64OrUrl,
  });

  static Future<void> show(
    BuildContext context, {
    required String childName,
    required String trophyName,
    String? childPhotoBase64OrUrl,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withOpacity(0.55),
      builder: (_) => TrophyCelebrationDialog(
        childName: childName,
        trophyName: trophyName,
        childPhotoBase64OrUrl: childPhotoBase64OrUrl,
      ),
    );
  }

  ImageProvider? _resolveAvatar(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return NetworkImage(trimmed);
    }
    try {
      final clean =
          trimmed.contains(',') ? trimmed.split(',').last.trim() : trimmed;
      final Uint8List bytes = base64Decode(clean);
      return MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final avatarProvider = _resolveAvatar(childPhotoBase64OrUrl);
    final String safeName =
        childName.trim().isEmpty ? 'Your Warrior' : childName.trim();

    return Dialog(
      backgroundColor: _kWarmCream,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Child Circular Avatar
            CircleAvatar(
              radius: 36,
              backgroundColor: const Color(0xFFFEF3C7),
              backgroundImage: avatarProvider,
              child: avatarProvider == null
                  ? Text(
                      safeName[0].toUpperCase(),
                      style: GoogleFonts.sourceSans3(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF92400E),
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 14),

            // Pill Badge (matches "Level 1 -> Level 2" pill style)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '🏆 New Trophy Earned!',
                style: GoogleFonts.sourceSans3(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Bold Heading
            Text(
              'Congratulations,\n$safeName!',
              textAlign: TextAlign.center,
              style: GoogleFonts.sourceSans3(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                height: 1.2,
                color: _kDeepOlive,
              ),
            ),
            const SizedBox(height: 16),

            // Highlighted Card with Trophy Title + Custom Message
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: const Color(0xFFFDE68A),
                  width: 1.5,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.emoji_events_rounded,
                        color: Color(0xFFD97706),
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          trophyName,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.sourceSans3(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: const Color(0xFF78350F),
                          ),
                        ),
                      ),
                    ],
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
            const SizedBox(height: 20),

            // Full-width "Awesome!" Button
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _kDeepOlive,
                  foregroundColor: _kWarmCream,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  'Awesome!',
                  style: GoogleFonts.sourceSans3(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}