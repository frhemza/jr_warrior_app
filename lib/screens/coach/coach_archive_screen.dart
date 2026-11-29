import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class CoachArchiveScreen extends StatelessWidget {
  const CoachArchiveScreen({super.key});

  // Helper method to open WhatsApp with a pre-filled personalized message
  Future<void> _openWhatsAppForParent({
    required BuildContext context,
    required String parentPhone,
    required String childName,
    required String parentName,
    required int daysInactive,
  }) async {
    String phoneToUse = parentPhone.trim();

    // If no phone number stored directly on child record, try querying parent document
    if (phoneToUse.isEmpty) {
      try {
        final parentQuery = await FirebaseFirestore.instance
            .collection('users')
            .where('name', isEqualTo: parentName)
            .limit(1)
            .get();

        if (parentQuery.docs.isNotEmpty) {
          final parentData = parentQuery.docs.first.data();
          phoneToUse = (parentData['phone'] ?? parentData['parentPhone'] ?? '').toString().trim();
        }
      } catch (_) {}
    }

    if (phoneToUse.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No phone number recorded for this parent in Firestore.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    // Format phone to international digits (e.g. 03001234567 -> 923001234567)
    String cleanPhone = phoneToUse.replaceAll(RegExp(r'[^\d]'), '');
    if (cleanPhone.startsWith('0')) {
      cleanPhone = '92${cleanPhone.substring(1)}';
    }

    // Pre-written text draft
    final String messageText =
        'Hi $parentName! This is Coach from Jr. Warrior App. 👋\n\n'
        'We noticed that $childName hasn\'t completed a Warrior Code in over $daysInactive days. '
        'Is everything okay? Let me know if you need any guidance with home practice!';

    final String encodedMsg = Uri.encodeComponent(messageText);
    final Uri whatsappUri = Uri.parse('https://wa.me/$cleanPhone?text=$encodedMsg');

    try {
      if (await canLaunchUrl(whatsappUri)) {
        await launchUrl(whatsappUri, mode: LaunchMode.externalApplication);
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not launch WhatsApp for $cleanPhone. Ensure WhatsApp is installed.'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error launching WhatsApp: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
          'Nudge a Warrior',
          style: GoogleFonts.sourceSans3(
            fontWeight: FontWeight.bold,
            fontSize: 22,
            color: kDeepOlive,
          ),
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('children').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: kTerracotta));
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return Center(
              child: Text(
                'No warriors found in database.',
                style: GoogleFonts.sourceSans3(color: kDeepOlive.withOpacity(0.6)),
              ),
            );
          }

          final now = DateTime.now();

          final stagnatedDocs = snapshot.data!.docs.where((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final String status = (data['status'] ?? '').toString().toLowerCase();

            if (status == 'stagnated') return true;

            final Timestamp? lastActiveTS = data['lastActive'] as Timestamp?;
            final Timestamp? updatedAtTS = data['updatedAt'] as Timestamp?;
            final Timestamp? createdAtTS = data['createdAt'] as Timestamp?;

            final DateTime lastActivityDate = lastActiveTS?.toDate() ??
                updatedAtTS?.toDate() ??
                createdAtTS?.toDate() ??
                DateTime.fromMillisecondsSinceEpoch(0);

            final int inactiveDays = now.difference(lastActivityDate).inDays;
            return inactiveDays >= 7;
          }).toList();

          if (stagnatedDocs.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_outline, size: 64, color: Colors.green),
                  const SizedBox(height: 12),
                  Text(
                    'No stagnated warriors! All warriors are actively practicing.',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: kDeepOlive,
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: stagnatedDocs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final data = stagnatedDocs[index].data() as Map<String, dynamic>;
              final childName = data['name'] ?? 'Warrior';
              final parentName = data['parentName'] ?? 'Parent';
              final parentPhone = data['parentPhone'] ?? data['phone'] ?? '';
              final codesCompleted = (data['codesCompleted'] as List?)?.length ?? 0;

              final Timestamp? lastActiveTS = data['lastActive'] as Timestamp?;
              final DateTime? lastActiveDate = lastActiveTS?.toDate();
              final int daysInactive = lastActiveDate != null
                  ? now.difference(lastActiveDate).inDays
                  : 7;

              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kTerracotta.withOpacity(0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: kTerracotta.withOpacity(0.12),
                          child: const Icon(
                            Icons.warning_amber_rounded,
                            color: kTerracotta,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                childName,
                                style: GoogleFonts.sourceSans3(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: kDeepOlive,
                                ),
                              ),
                              Text(
                                'Parent: $parentName • $codesCompleted codes completed',
                                style: GoogleFonts.sourceSans3(
                                  fontSize: 12,
                                  color: kDeepOlive.withOpacity(0.65),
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
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFEBEE),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'STAGNATED',
                                style: GoogleFonts.sourceSans3(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                  color: Colors.red.shade800,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Stuck For $daysInactive ${daysInactive == 1 ? "day" : "days"}',
                              style: GoogleFonts.sourceSans3(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: kDeepOlive.withOpacity(0.7),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: kDeepOlive.withOpacity(0.1)),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF25D366),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.chat, size: 18),
                        label: Text(
                          'Message on WhatsApp',
                          style: GoogleFonts.sourceSans3(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () => _openWhatsAppForParent(
                          context: context,
                          parentPhone: parentPhone,
                          childName: childName,
                          parentName: parentName,
                          daysInactive: daysInactive,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}