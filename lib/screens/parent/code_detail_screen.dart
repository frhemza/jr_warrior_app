import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/child.dart';
import '../../models/warrior_code.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class CodeDetailScreen extends StatefulWidget {
  final String childId;
  final String? codeId;

  const CodeDetailScreen({
    super.key,
    required this.childId,
    this.codeId,
  });

  @override
  State<CodeDetailScreen> createState() => _CodeDetailScreenState();
}

class _CodeDetailScreenState extends State<CodeDetailScreen> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _noteController = TextEditingController();

  Uint8List? _selectedImageBytes;
  String? _photoBase64;
  bool _isSubmitting = false;
  final Map<String, Uint8List> _base64Cache = {};

  late Stream<DocumentSnapshot> _childStream;
  String? _activeApprovalCodeId;
  String? _activeCodeId;
  Stream<DocumentSnapshot>? _approvalStream;
  Stream<DocumentSnapshot>? _codeStream;

  @override
  void initState() {
    super.initState();
    _childStream =
        _firestore.collection('children').doc(widget.childId).snapshots();
  }

  @override
  void didUpdateWidget(covariant CodeDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.childId != widget.childId) {
      _childStream =
          _firestore.collection('children').doc(widget.childId).snapshots();
      _activeApprovalCodeId = null;
      _approvalStream = null;
    }
    if (oldWidget.codeId != widget.codeId) {
      _activeApprovalCodeId = null;
      _approvalStream = null;
      _activeCodeId = null;
      _codeStream = null;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Uint8List? _decodeCachedBase64(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return null;
    }

    final existing = _base64Cache[trimmed];
    if (existing != null) return existing;

    try {
      final clean = trimmed.contains(',') ? trimmed.split(',').last.trim() : trimmed;
      final bytes = base64Decode(clean);
      _base64Cache[trimmed] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickPhotoProof() async {
    final XFile? pickedFile = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 75,
    );

    if (pickedFile != null) {
      final bytes = await pickedFile.readAsBytes();
      setState(() {
        _selectedImageBytes = bytes;
        _photoBase64 = base64Encode(bytes);
      });
    }
  }

  Future<void> _markAsPracticed(Child child, WarriorCode code) async {
    if (_isSubmitting) return;

    final String resolvedCodeId =
        (widget.codeId != null && widget.codeId!.trim().isNotEmpty)
            ? widget.codeId!.trim()
            : code.id.trim();
    final String approvalDocId = '${child.id}_$resolvedCodeId';

    if (_activeApprovalCodeId != approvalDocId || _approvalStream == null) {
      _activeApprovalCodeId = approvalDocId;
      _approvalStream = _firestore
          .collection('approvals_queue')
          .doc(approvalDocId)
          .snapshots();
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      await _firestore.collection('approvals_queue').doc(approvalDocId).set({
        'childId': child.id,
        'childName': child.name,
        'codeId': resolvedCodeId,
        'codeTitle': code.title,
        'parentId': child.parentId,
        'photoBase64': _photoBase64 ?? '',
        'note': _noteController.text.trim(),
        'status': 'pending',
        'submittedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await _firestore.collection('children').doc(child.id).update({
        'lastActive': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${child.name}\'s practice sent to Coach for approval!'),
            backgroundColor: kDeepOlive,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: kTerracotta,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _openCodeImageZoomModal(String imageSource) {
    final String cleaned = imageSource.trim();
    if (cleaned.isEmpty) return;

    final bool isNetwork =
        cleaned.startsWith('http://') || cleaned.startsWith('https://');

    Uint8List? decodedBytes;
    if (!isNetwork) {
      try {
        final rawBase64 =
            cleaned.contains(',') ? cleaned.split(',').last.trim() : cleaned;
        decodedBytes = base64Decode(rawBase64);
      } catch (_) {
        decodedBytes = null;
      }
    }

    if (!isNetwork && decodedBytes == null) return;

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
                  child: isNetwork
                      ? Image.network(
                          cleaned,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image,
                            color: Colors.white,
                            size: 48,
                          ),
                        )
                      : Image.memory(
                          decodedBytes!,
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

  Widget _buildCoachNoteBanner(Map<String, dynamic> childData) {
    final String? coachNote = childData['coachNote'] ?? childData['coach_note'];
    final String? coachId = childData['coachId'] ?? childData['coach_id'];

    if (coachNote == null || coachNote.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Card(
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
              FutureBuilder<DocumentSnapshot?>(
                future: () async {
                  if (coachId != null && coachId.isNotEmpty) {
                    return _firestore.collection('users').doc(coachId).get();
                  }
                  final snap = await _firestore
                      .collection('users')
                      .where('role', isEqualTo: 'coach')
                      .limit(1)
                      .get();
                  return snap.docs.isNotEmpty ? snap.docs.first : null;
                }(),
                builder: (context, userSnap) {
                  String? coachPhoto;
                  String coachName = 'Coach';

                  final doc = userSnap.data;
                  if (doc != null && doc.exists) {
                    final data = doc.data() as Map<String, dynamic>?;
                    coachPhoto = data?['photoBase64'] ?? data?['photoUrl'] ?? data?['profileImage'];
                    coachName = data?['name'] ?? 'Coach';
                  }

                  final avatarBytes = _decodeCachedBase64(coachPhoto);

                  return CircleAvatar(
                    radius: 22,
                    backgroundColor: const Color(0xFFFEF08A),
                    backgroundImage: avatarBytes != null ? MemoryImage(avatarBytes) : null,
                    child: (coachPhoto == null || coachPhoto.isEmpty)
                        ? Text(
                            coachName.isNotEmpty ? coachName[0].toUpperCase() : 'C',
                            style: GoogleFonts.sourceSans3(
                              fontWeight: FontWeight.bold,
                              color: const Color(0xFFCA8A04),
                              fontSize: 16,
                            ),
                          )
                        : null,
                  );
                },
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
      ),
    );
  }

  Widget _buildRejectedBanner(Map<String, dynamic> approvalData, Map<String, dynamic> childData) {
    final String coachNote = (approvalData['coachNote'] ??
            approvalData['coach_note'] ??
            approvalData['feedback'] ??
            'Keep pushing forward, a true warrior learns from every attempt!')
        .toString();
    final String? coachId = (approvalData['coachId'] ??
            approvalData['coach_id'] ??
            childData['coachId'] ??
            childData['coach_id'])
        ?.toString();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Card(
        color: const Color(0xFFFEF2F2),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFFCA5A5), width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FutureBuilder<DocumentSnapshot?>(
                future: () async {
                  if (coachId != null && coachId.trim().isNotEmpty) {
                    return _firestore.collection('users').doc(coachId.trim()).get();
                  }
                  final snap = await _firestore
                      .collection('users')
                      .where('role', isEqualTo: 'coach')
                      .limit(1)
                      .get();
                  return snap.docs.isNotEmpty ? snap.docs.first : null;
                }(),
                builder: (context, userSnap) {
                  String? coachPhoto;
                  String coachName = 'Coach';

                  final doc = userSnap.data;
                  if (doc != null && doc.exists) {
                    final data = doc.data() as Map<String, dynamic>?;
                    coachPhoto = (data?['photoBase64'] ??
                            data?['photoUrl'] ??
                            data?['profileImage'])
                        ?.toString();
                    coachName = (data?['name'] ?? 'Coach').toString();
                  }

                  final avatarBytes = _decodeCachedBase64(coachPhoto);

                  return CircleAvatar(
                    radius: 22,
                    backgroundColor: const Color(0xFFFEE2E2),
                    backgroundImage:
                        avatarBytes != null ? MemoryImage(avatarBytes) : null,
                    child: avatarBytes == null
                        ? Text(
                            coachName.isNotEmpty ? coachName[0].toUpperCase() : 'C',
                            style: GoogleFonts.sourceSans3(
                              fontWeight: FontWeight.bold,
                              color: const Color(0xFFDC2626),
                              fontSize: 16,
                            ),
                          )
                        : null,
                  );
                },
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Every setback is setup for a comeback!',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Note From Coach',
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFFB91C1C),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      coachNote,
                      style: GoogleFonts.sourceSans3(
                        fontSize: 13,
                        color: const Color(0xFF7F1D1D),
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: _childStream,
      builder: (context, childSnap) {
        if (!childSnap.hasData || !childSnap.data!.exists) {
          return const Scaffold(
            backgroundColor: kWarmCream,
            body: Center(child: CircularProgressIndicator(color: kTerracotta)),
          );
        }

        final childDocData = childSnap.data!.data() as Map<String, dynamic>? ?? {};
        final child = Child.fromDoc(childSnap.data!);
        final targetCodeId =
            (widget.codeId != null && widget.codeId!.trim().isNotEmpty)
                ? widget.codeId!.trim()
                : child.currentCodeId.trim();

        final approvalDocId = '${child.id}_$targetCodeId';
        if (_activeApprovalCodeId != approvalDocId || _approvalStream == null) {
          _activeApprovalCodeId = approvalDocId;
          _approvalStream = _firestore
              .collection('approvals_queue')
              .doc(approvalDocId)
              .snapshots();
        }

        if (_activeCodeId != targetCodeId || _codeStream == null) {
          _activeCodeId = targetCodeId;
          _codeStream = _firestore
              .collection('warrior_codes')
              .doc(targetCodeId)
              .snapshots();
        }

        return StreamBuilder<DocumentSnapshot>(
          stream: _approvalStream,
          builder: (context, approvalSnap) {
            String approvalStatus = '';
            Map<String, dynamic> approvalData = {};
            if (approvalSnap.hasData && approvalSnap.data!.exists) {
              approvalData = approvalSnap.data!.data() as Map<String, dynamic>? ?? {};
              approvalStatus = (approvalData['status'] ?? '').toString().toLowerCase();
            }

            return StreamBuilder<DocumentSnapshot>(
              stream: _codeStream,
              builder: (context, codeSnap) {
                if (codeSnap.connectionState == ConnectionState.waiting) {
                  return Scaffold(
                    backgroundColor: kWarmCream,
                    appBar: AppBar(title: const Text('Warrior Code')),
                    body: const Center(child: CircularProgressIndicator(color: kTerracotta)),
                  );
                }

                if (!codeSnap.hasData || !codeSnap.data!.exists) {
                  return Scaffold(
                    backgroundColor: kWarmCream,
                    appBar: AppBar(title: const Text('Warrior Code')),
                    body: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24.0),
                        child: Text(
                          'Warrior Code details are currently unavailable.',
                          style: GoogleFonts.sourceSans3(color: kDeepOlive, fontSize: 16),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  );
                }

                final code = WarriorCode.fromDoc(codeSnap.data!);
                final String normalizedCodeId = code.id.trim().isNotEmpty
                    ? code.id.trim()
                    : targetCodeId;
                final Set<String> completedIds = child.codesCompleted
                    .map((e) => e.toString().trim())
                    .where((id) => id.isNotEmpty)
                    .toSet();
                final bool isCompletedInChild =
                    completedIds.contains(normalizedCodeId);
                final bool isApproved =
                    approvalStatus == 'approved' || isCompletedInChild;
                final bool isRejected = approvalStatus == 'rejected' || approvalStatus == 'rejections';
                final bool isPending = approvalStatus == 'pending' || _isSubmitting;

                return Scaffold(
                  backgroundColor: kWarmCream,
                  appBar: AppBar(
                    title: Text(code.title),
                  ),
                  body: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (isRejected)
                        _buildRejectedBanner(approvalData, childDocData)
                      else
                        _buildCoachNoteBanner(childDocData),

                      if (code.imageUrl.isNotEmpty)
                        GestureDetector(
                          onTap: () => _openCodeImageZoomModal(code.imageUrl),
                          child: Stack(
                            alignment: Alignment.bottomRight,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: code.imageUrl.startsWith('http')
                                    ? Image.network(
                                        code.imageUrl,
                                        width: double.infinity,
                                        fit: BoxFit.fitWidth,
                                        gaplessPlayback: true,
                                        errorBuilder: (_, __, ___) => Container(
                                          height: 160,
                                          color: kDeepOlive.withOpacity(0.1),
                                          child: const Icon(Icons.shield, size: 64, color: kDeepOlive),
                                        ),
                                      )
                                    : Builder(
                                        builder: (context) {
                                          final bytes = _decodeCachedBase64(code.imageUrl);
                                          if (bytes == null) {
                                            return Container(
                                              height: 160,
                                              color: kDeepOlive.withOpacity(0.1),
                                              child: const Icon(Icons.shield, size: 64, color: kDeepOlive),
                                            );
                                          }
                                          return Image.memory(
                                            bytes,
                                            width: double.infinity,
                                            fit: BoxFit.fitWidth,
                                            gaplessPlayback: true,
                                            errorBuilder: (_, __, ___) => Container(
                                              height: 160,
                                              color: kDeepOlive.withOpacity(0.1),
                                              child: const Icon(Icons.shield, size: 64, color: kDeepOlive),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                              Container(
                                margin: const EdgeInsets.all(10),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.65),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.zoom_in_rounded, color: Colors.white, size: 16),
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
                      const SizedBox(height: 16),
                      Text(
                        code.title,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: kDeepOlive,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        code.description,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 16,
                          color: kDeepOlive.withOpacity(0.8),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        'How to Practise at Home',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: kDeepOlive,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (code.instructions.isEmpty)
                        Text(
                          'Practice the key habit daily with focus and respect.',
                          style: GoogleFonts.sourceSans3(fontSize: 15, color: kDeepOlive),
                        )
                      else
                        ...code.instructions.map(
                          (inst) => Padding(
                            padding: const EdgeInsets.only(bottom: 8.0),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.check_circle_outline, color: kTerracotta, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    inst,
                                    style: GoogleFonts.sourceSans3(
                                      fontSize: 15,
                                      color: kDeepOlive,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 20),
                      if (!isApproved && !isPending) ...[
                        Text(
                          'Attach Photo Proof (Optional)',
                          style: GoogleFonts.sourceSans3(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: kDeepOlive,
                          ),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: _pickPhotoProof,
                          child: Container(
                            height: 140,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: kDeepOlive.withOpacity(0.2)),
                            ),
                            child: _selectedImageBytes != null
                                ? Stack(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Image.memory(
                                          _selectedImageBytes!,
                                          fit: BoxFit.contain,
                                          width: double.infinity,
                                          height: double.infinity,
                                        ),
                                      ),
                                      Positioned(
                                        top: 8,
                                        right: 8,
                                        child: GestureDetector(
                                          onTap: () {
                                            setState(() {
                                              _selectedImageBytes = null;
                                              _photoBase64 = null;
                                            });
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.all(4),
                                            decoration: const BoxDecoration(
                                              color: Colors.black54,
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(Icons.close, size: 16, color: Colors.white),
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.add_a_photo_outlined, color: kTerracotta, size: 32),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Tap to select a photo of home practice',
                                        style: GoogleFonts.sourceSans3(
                                          fontSize: 13,
                                          color: kDeepOlive.withOpacity(0.6),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Add Note (Optional)',
                          style: GoogleFonts.sourceSans3(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: kDeepOlive,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _noteController,
                          maxLines: 3,
                          decoration: InputDecoration(
                            hintText: 'Add a note about this practice session...',
                            hintStyle: GoogleFonts.sourceSans3(
                              color: kDeepOlive.withOpacity(0.5),
                              fontSize: 14,
                            ),
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.all(16),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: kTerracotta, width: 1.5),
                            ),
                          ),
                          style: GoogleFonts.sourceSans3(
                            color: kDeepOlive,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 28),
                      ],
                      _buildBottomActionButton(
                        child: child,
                        code: code,
                        isPending: isPending,
                        isApproved: isApproved,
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


  Widget _buildBottomActionButton({
    required Child child,
    required WarriorCode code,
    required bool isPending,
    required bool isApproved,
  }) {
    if (isApproved) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.green.withOpacity(0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.green),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle, color: Colors.green),
            const SizedBox(width: 8),
            Text(
              'Approved By coach 🥳',
              style: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                color: Colors.green,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    if (isPending) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kTerracotta.withOpacity(0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kTerracotta),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: kTerracotta),
            ),
            const SizedBox(width: 12),
            Text(
              'Pending...',
              style: GoogleFonts.sourceSans3(
                fontWeight: FontWeight.bold,
                color: kTerracotta,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    return ElevatedButton.icon(
      onPressed: () => _markAsPracticed(child, code),
      icon: const Icon(Icons.verified),
      label: Text(
        'Mark as Practised',
        style: GoogleFonts.sourceSans3(
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: kTerracotta,
        foregroundColor: kWarmCream,
        padding: const EdgeInsets.symmetric(vertical: 16),
        minimumSize: const Size(double.infinity, 52),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}