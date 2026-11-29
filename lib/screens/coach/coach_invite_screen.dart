import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class CoachInviteScreen extends StatelessWidget {
  const CoachInviteScreen({super.key});

  final String _parentSignupLink = 'https://jr-warrior-app.web.app/?mode=signup';

  void _copyLinkToClipboard(BuildContext context) {
    Clipboard.setData(ClipboardData(text: _parentSignupLink));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Parent sign-up link copied to clipboard!'),
        backgroundColor: kDeepOlive,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: AppBar(
        title: Text(
          'Invite New Warrior Parent',
          style: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, color: kDeepOlive),
        ),
        backgroundColor: kWarmCream,
        iconTheme: const IconThemeData(color: kDeepOlive),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Parent Registration Link',
              style: GoogleFonts.sourceSans3(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: kDeepOlive,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Share this sign-up link with parents so they can create their account and register their child.',
              style: GoogleFonts.sourceSans3(
                fontSize: 14,
                color: kDeepOlive.withOpacity(0.7),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 32),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kTerracotta.withOpacity(0.4), width: 1.5),
              ),
              child: Column(
                children: [
                  Text(
                    'PARENT SIGN-UP URL',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                      color: kDeepOlive.withOpacity(0.6),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    _parentSignupLink,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: kTerracotta,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kTerracotta,
                        foregroundColor: kWarmCream,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => _copyLinkToClipboard(context),
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(
                        'Copy Link',
                        style: GoogleFonts.sourceSans3(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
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
}