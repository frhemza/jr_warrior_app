import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'dart:typed_data';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class CoachSentNotificationsScreen extends StatefulWidget {
  const CoachSentNotificationsScreen({super.key});

  @override
  State<CoachSentNotificationsScreen> createState() =>
      _CoachSentNotificationsScreenState();
}

class _CoachSentNotificationsScreenState
    extends State<CoachSentNotificationsScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  String _searchQuery = '';
  bool _isSortDescending = true;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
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

  void _openFullScreenImage({
    Uint8List? imageBytes,
    String? imageUrl,
  }) {
    final bool hasUrl = imageUrl != null && imageUrl.startsWith('http');
    if (imageBytes == null && !hasUrl) return;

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
                  child: hasUrl
                      ? Image.network(
                          imageUrl,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image,
                            color: Colors.white70,
                            size: 48,
                          ),
                        )
                      : Image.memory(
                          imageBytes!,
                          fit: BoxFit.contain,
                        ),
                ),
              ),
            ),
            Positioned(
              top: 40,
              right: 16,
              child: IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                icon: const Icon(Icons.close, color: Colors.white, size: 26),
                onPressed: () => Navigator.pop(fullCtx),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditableImageEditor({
    required String? rawPhoto,
    required Uint8List? cachedBytes,
    required bool isSaving,
    required String emptyLabel,
    required String changeLabel,
    required VoidCallback onPickImage,
    required VoidCallback onRemoveImage,
  }) {
    final bool isNetwork = rawPhoto != null && rawPhoto.startsWith('http');
    final bool hasImage = rawPhoto != null &&
        rawPhoto.isNotEmpty &&
        (isNetwork || cachedBytes != null);

    if (!hasImage) {
      return InkWell(
        onTap: isSaving ? null : onPickImage,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 115,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kDeepOlive.withOpacity(0.25)),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.add_photo_alternate_outlined,
                color: kTerracotta,
                size: 30,
              ),
              const SizedBox(height: 6),
              Text(
                emptyLabel,
                style: GoogleFonts.sourceSans3(
                  color: kDeepOlive.withOpacity(0.75),
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => _openFullScreenImage(
            imageBytes: cachedBytes,
            imageUrl: isNetwork ? rawPhoto : null,
          ),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kDeepOlive.withOpacity(0.25)),
            ),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: isNetwork
                      ? Image.network(
                          rawPhoto,
                          width: double.infinity,
                          fit: BoxFit.fitWidth,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        )
                      : Image.memory(
                          cachedBytes!,
                          width: double.infinity,
                          fit: BoxFit.fitWidth,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                ),
                Positioned(
                  bottom: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.65),
                      borderRadius: BorderRadius.circular(20),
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
                          'Tap to view full',
                          style: GoogleFonts.sourceSans3(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: GestureDetector(
                    onTap: isSaving ? null : onRemoveImage,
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
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: isSaving ? null : onPickImage,
          icon: const Icon(
            Icons.add_a_photo_outlined,
            size: 17,
            color: kTerracotta,
          ),
          label: Text(
            changeLabel,
            style: GoogleFonts.sourceSans3(
              color: kDeepOlive,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: kDeepOlive.withOpacity(0.2)),
            padding: const EdgeInsets.symmetric(vertical: 10),
          ),
        ),
      ],
    );
  }

  void _editNotice(String docId, Map<String, dynamic> data) {
    final titleController = TextEditingController(text: data['title'] ?? '');
    final contentController = TextEditingController(text: data['content'] ?? '');

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        title: Text('Edit Announcement',
            style: GoogleFonts.sourceSans3(
                color: kDeepOlive, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: contentController,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Content'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: kTerracotta, foregroundColor: kWarmCream),
            onPressed: () async {
              try {
                await _firestore.collection('notices').doc(docId).update({
                  'title': titleController.text.trim(),
                  'content': contentController.text.trim(),
                  'updatedAt': FieldValue.serverTimestamp(),
                });
                if (mounted) {
                  Navigator.pop(dialogCtx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Announcement updated!')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to update: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Save Changes'),
          ),
        ],
      ),
    );
  }

  void _editHighlight(String docId, Map<String, dynamic> data) {
    final titleController = TextEditingController(text: data['title'] ?? '');
    final captionController =
        TextEditingController(text: data['caption'] ?? '');
    final videoUrlController =
        TextEditingController(text: data['videoUrl'] ?? '');

    String? selectedPhotoBase64 =
        (data['photoBase64'] ?? data['imageUrl']) as String?;
    Uint8List? cachedPhotoBytes;

    if (selectedPhotoBase64 != null &&
        selectedPhotoBase64.isNotEmpty &&
        !selectedPhotoBase64.startsWith('http')) {
      try {
        final cleaned = selectedPhotoBase64.contains(',')
            ? selectedPhotoBase64.split(',').last
            : selectedPhotoBase64;
        cachedPhotoBytes = base64Decode(cleaned);
      } catch (_) {
        cachedPhotoBytes = null;
      }
    }

    bool isSaving = false;
    final ImagePicker picker = ImagePicker();

    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> pickHighlightImage() async {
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
                  cachedPhotoBytes = bytes;
                  selectedPhotoBase64 = base64Str;
                });
              }
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text('Failed to pick image: $e'),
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
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Edit Class Moment',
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
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Title'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: captionController,
                      enabled: !isSaving,
                      maxLines: 3,
                      minLines: 1,
                      decoration: const InputDecoration(labelText: 'Caption'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: videoUrlController,
                      enabled: !isSaving,
                      decoration: const InputDecoration(
                        labelText: 'Media / Video URL',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Attached Photo',
                      style: GoogleFonts.sourceSans3(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: kDeepOlive,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _buildEditableImageEditor(
                      rawPhoto: selectedPhotoBase64,
                      cachedBytes: cachedPhotoBytes,
                      isSaving: isSaving,
                      emptyLabel: 'Select Image from Gallery',
                      changeLabel: 'Change Image from Gallery',
                      onPickImage: pickHighlightImage,
                      onRemoveImage: () {
                        setDialogState(() {
                          selectedPhotoBase64 = '';
                          cachedPhotoBytes = null;
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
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
                  onPressed: isSaving
                      ? null
                      : () async {
                          setDialogState(() => isSaving = true);
                          try {
                            await _firestore
                                .collection('highlights')
                                .doc(docId)
                                .update({
                              'title': titleController.text.trim(),
                              'caption': captionController.text.trim(),
                              'videoUrl': videoUrlController.text.trim(),
                              'photoBase64': selectedPhotoBase64 ?? '',
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            if (dialogCtx.mounted) {
                              Navigator.pop(dialogCtx);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text('Class moment updated!'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() => isSaving = false);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to update: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kWarmCream,
                          ),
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

  void _editArticle(String docId, Map<String, dynamic> data) {
    final titleController = TextEditingController(text: data['title'] ?? '');
    final summaryController = TextEditingController(text: data['summary'] ?? '');
    final contentController = TextEditingController(text: data['content'] ?? '');

    bool isSaving = false;
    String? articlePhotoBase64 = data['photoBase64'] as String?;
    Uint8List? cachedArticleBytes;

    if (articlePhotoBase64 != null &&
        articlePhotoBase64.isNotEmpty &&
        !articlePhotoBase64.startsWith('http')) {
      try {
        final cleaned = articlePhotoBase64.contains(',')
            ? articlePhotoBase64.split(',').last
            : articlePhotoBase64;
        cachedArticleBytes = base64Decode(cleaned);
      } catch (_) {
        cachedArticleBytes = null;
      }
    }

    final ImagePicker _picker = ImagePicker();

    Future<void> _pickArticleImage(StateSetter setDialogState) async {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 70,
      );
      if (image != null) {
        final bytes = await image.readAsBytes();
        setDialogState(() {
          cachedArticleBytes = bytes;
          articlePhotoBase64 = base64Encode(bytes);
        });
      }
    }

    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final bool hasImage = articlePhotoBase64 != null &&
              articlePhotoBase64!.isNotEmpty &&
              (articlePhotoBase64!.startsWith('http') ||
                  cachedArticleBytes != null);

          return PopScope(
            canPop: !isSaving,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Edit Article / News',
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
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Heading'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: summaryController,
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Sub Heading'),
                    ),
                    const SizedBox(height: 12),

                    _buildEditableImageEditor(
                      rawPhoto: articlePhotoBase64,
                      cachedBytes: cachedArticleBytes,
                      isSaving: isSaving,
                      emptyLabel: 'Add Newspaper Cover Image',
                      changeLabel: 'Change Newspaper Cover Image',
                      onPickImage: () => _pickArticleImage(setDialogState),
                      onRemoveImage: () => setDialogState(() {
                        articlePhotoBase64 = null;
                        cachedArticleBytes = null;
                      }),
                    ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: contentController,
                      enabled: !isSaving,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Intro (Optional)',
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
                    style: GoogleFonts.sourceSans3(color: kDeepOlive),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          if (title.isEmpty) return;

                          setDialogState(() => isSaving = true);
                          try {
                            await _firestore
                                .collection('articles')
                                .doc(docId)
                                .update({
                              'title': title,
                              'summary': summaryController.text.trim(),
                              'content': contentController.text.trim(),
                              'photoBase64': articlePhotoBase64,
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            if (dialogCtx.mounted) {
                              Navigator.pop(dialogCtx);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text('Newspaper updated!'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() => isSaving = false);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to update: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kWarmCream,
                          ),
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

  void _editParentingArticle(String docId, Map<String, dynamic> data) {
    final titleController = TextEditingController(text: data['title'] ?? '');
    final editionController = TextEditingController(text: data['edition'] ?? '');
    final summaryController = TextEditingController(text: data['summary'] ?? '');
    final contentController = TextEditingController(text: data['content'] ?? '');

    bool isSaving = false;
    String? articlePhotoBase64 = data['photoBase64'] as String?;
    Uint8List? cachedArticleBytes;

    if (articlePhotoBase64 != null &&
        articlePhotoBase64.isNotEmpty &&
        !articlePhotoBase64.startsWith('http')) {
      try {
        final cleaned = articlePhotoBase64.contains(',')
            ? articlePhotoBase64.split(',').last
            : articlePhotoBase64;
        cachedArticleBytes = base64Decode(cleaned);
      } catch (_) {
        cachedArticleBytes = null;
      }
    }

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
          cachedArticleBytes = bytes;
          articlePhotoBase64 = base64Encode(bytes);
        });
      }
    }

    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final bool hasImage = articlePhotoBase64 != null &&
              articlePhotoBase64!.isNotEmpty &&
              (articlePhotoBase64!.startsWith('http') ||
                  cachedArticleBytes != null);

          return PopScope(
            canPop: !isSaving,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Edit Parenting Article',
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
                      enabled: !isSaving,
                      decoration: const InputDecoration(
                        labelText: 'Bi-Weekly Issue / Tag',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleController,
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Article Title'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: summaryController,
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Summary'),
                    ),
                    const SizedBox(height: 12),
                    _buildEditableImageEditor(
                      rawPhoto: articlePhotoBase64,
                      cachedBytes: cachedArticleBytes,
                      isSaving: isSaving,
                      emptyLabel: 'Add Article Cover Image',
                      changeLabel: 'Change Article Cover Image',
                      onPickImage: () => pickArticleImage(setDialogState),
                      onRemoveImage: () => setDialogState(() {
                        articlePhotoBase64 = null;
                        cachedArticleBytes = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: contentController,
                      enabled: !isSaving,
                      maxLines: 5,
                      decoration: const InputDecoration(labelText: 'Article Body'),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
                  child: Text(
                    'Cancel',
                    style: GoogleFonts.sourceSans3(color: kDeepOlive),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kTerracotta,
                    foregroundColor: kWarmCream,
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          if (title.isEmpty) return;

                          final content = contentController.text.trim();
                          final wordCount = content.split(RegExp(r'\s+')).length;
                          final readMins = (wordCount / 200).ceil().clamp(1, 30);

                          setDialogState(() => isSaving = true);
                          try {
                            await _firestore
                                .collection('parenting_articles')
                                .doc(docId)
                                .update({
                              'title': title,
                              'edition': editionController.text.trim().isNotEmpty
                                  ? editionController.text.trim()
                                  : 'Bi-Weekly Release',
                              'summary': summaryController.text.trim(),
                              'content': content,
                              'photoBase64': articlePhotoBase64,
                              'readTime': '$readMins min read',
                              'updatedAt': FieldValue.serverTimestamp(),
                            });
                            if (dialogCtx.mounted) {
                              Navigator.pop(dialogCtx);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text('Parenting article updated!'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() => isSaving = false);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to update: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kWarmCream,
                          ),
                        )
                      : const Text('Save Changes'),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      titleController.dispose();
      editionController.dispose();
      summaryController.dispose();
      contentController.dispose();
    });
  }


  void _editEvent(String docId, Map<String, dynamic> data) {
    final titleController = TextEditingController(text: data['title'] ?? '');
    final descController = TextEditingController(text: data['description'] ?? '');
    final categoryController = TextEditingController(
      text: (data['category'] ?? data['badgeTitle'] ?? 'Event').toString(),
    );

    bool isSaving = false;
    String? eventPhoto = (data['imageUrl'] ?? data['photoBase64']) as String?;
    Uint8List? cachedEventBytes;

    if (eventPhoto != null &&
        eventPhoto.isNotEmpty &&
        !eventPhoto.startsWith('http')) {
      try {
        final cleaned = eventPhoto.contains(',')
            ? eventPhoto.split(',').last
            : eventPhoto;
        cachedEventBytes = base64Decode(cleaned);
      } catch (_) {
        cachedEventBytes = null;
      }
    }

    final ImagePicker picker = ImagePicker();

    Future<void> pickEventImage(StateSetter setDialogState) async {
      if (isSaving) return;
      try {
        final XFile? image = await picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: 720,
          imageQuality: 65,
        );
        if (image != null) {
          final bytes = await image.readAsBytes();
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
          setDialogState(() {
            cachedEventBytes = bytes;
            eventPhoto = base64Encode(bytes);
          });
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to pick image: $e'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }

    showDialog(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final bool hasImage = eventPhoto != null &&
              eventPhoto!.isNotEmpty &&
              (eventPhoto!.startsWith('http') || cachedEventBytes != null);

          return PopScope(
            canPop: !isSaving,
            child: AlertDialog(
              backgroundColor: kWarmCream,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Text(
                'Edit Event',
                style: GoogleFonts.sourceSans3(
                  color: kDeepOlive,
                  fontWeight: FontWeight.bold,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildEditableImageEditor(
                      rawPhoto: eventPhoto,
                      cachedBytes: cachedEventBytes,
                      isSaving: isSaving,
                      emptyLabel: 'Add Event Cover Image',
                      changeLabel: 'Change Event Cover Image',
                      onPickImage: () => pickEventImage(setDialogState),
                      onRemoveImage: () => setDialogState(() {
                        eventPhoto = null;
                        cachedEventBytes = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleController,
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Event Title'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descController,
                      enabled: !isSaving,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Description'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: categoryController,
                      enabled: !isSaving,
                      decoration: const InputDecoration(labelText: 'Category'),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(dialogCtx),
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
                  onPressed: isSaving
                      ? null
                      : () async {
                          final title = titleController.text.trim();
                          if (title.isEmpty) return;

                          final category = categoryController.text.trim();
                          setDialogState(() => isSaving = true);

                          try {
                            await _firestore
                                .collection('events')
                                .doc(docId)
                                .update({
                              'title': title,
                              'description': descController.text.trim(),
                              'category': category,
                              'badgeTitle': category.isNotEmpty
                                  ? category.toUpperCase()
                                  : 'EVENT',
                              'imageUrl': (eventPhoto != null &&
                                      eventPhoto!.isNotEmpty)
                                  ? eventPhoto
                                  : FieldValue.delete(),
                              'updatedAt': FieldValue.serverTimestamp(),
                            });

                            if (dialogCtx.mounted) {
                              Navigator.pop(dialogCtx);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Event updated!'),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogCtx.mounted) {
                              setDialogState(() => isSaving = false);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to update: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: kWarmCream,
                          ),
                        )
                      : const Text('Save Changes'),
                ),
              ],
            ),
          );
        },
      ),
    ).whenComplete(() {
      titleController.dispose();
      descController.dispose();
      categoryController.dispose();
    });
  }

  void _confirmDelete(String collection, String docId, String itemTitle) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: kWarmCream,
        title: Text('Delete Post?',
            style: GoogleFonts.sourceSans3(
                color: Colors.red.shade800, fontWeight: FontWeight.bold)),
        content: Text('Are you sure you want to delete "$itemTitle"?',
            style: GoogleFonts.sourceSans3(color: kDeepOlive)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: Text('Cancel', style: GoogleFonts.sourceSans3(color: kDeepOlive)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade800, foregroundColor: Colors.white),
            onPressed: () async {
              try {
                await _firestore.collection(collection).doc(docId).delete();
                if (mounted) {
                  Navigator.pop(dialogCtx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Deleted "$itemTitle"')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  Navigator.pop(dialogCtx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Failed to delete: $e'), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      color: kWarmCream,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchController,
              style: GoogleFonts.sourceSans3(fontSize: 14, color: kDeepOlive),
              decoration: InputDecoration(
                hintText: 'Search history by keyword...',
                hintStyle: GoogleFonts.sourceSans3(
                  fontSize: 14,
                  color: kDeepOlive.withOpacity(0.5),
                ),
                prefixIcon: const Icon(Icons.search, color: kDeepOlive, size: 20),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18, color: Colors.grey),
                        onPressed: () {
                          setState(() {
                            _searchController.clear();
                            _searchQuery = '';
                          });
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: kDeepOlive.withOpacity(0.2)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: kDeepOlive.withOpacity(0.15)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: kTerracotta, width: 1.5),
                ),
              ),
              onChanged: (val) {
                setState(() {
                  _searchQuery = val.trim().toLowerCase();
                });
              },
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: () {
              setState(() {
                _isSortDescending = !_isSortDescending;
              });
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: kDeepOlive.withOpacity(0.15)),
              ),
              child: Icon(
                _isSortDescending ? Icons.sort_by_alpha : Icons.swap_vert,
                color: kTerracotta,
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContentList({
    required String collection,
    required String timestampField,
    required IconData leadIcon,
    required void Function(String docId, Map<String, dynamic> data) onEdit,
  }) {
    return StreamBuilder<QuerySnapshot>(
      stream: _firestore.collection(collection).snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 40),
                  const SizedBox(height: 12),
                  Text(
                    'Error loading content:',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: kDeepOlive,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${snapshot.error}',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.sourceSans3(
                      fontSize: 12,
                      color: Colors.red.shade700,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: kTerracotta));
        }

        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return Center(
            child: Text(
              'No posts found in this section.',
              style: GoogleFonts.sourceSans3(
                fontSize: 14,
                color: kDeepOlive.withOpacity(0.6),
              ),
            ),
          );
        }

        final rawDocs = List<QueryDocumentSnapshot>.from(snapshot.data!.docs);

        rawDocs.sort((a, b) {
          final dataA = a.data() as Map<String, dynamic>;
          final dataB = b.data() as Map<String, dynamic>;

          final tsA = (dataA[timestampField] ?? dataA['createdAt'] ?? dataA['eventDate']) as Timestamp?;
          final tsB = (dataB[timestampField] ?? dataB['createdAt'] ?? dataB['eventDate']) as Timestamp?;

          final dtA = tsA?.toDate() ?? DateTime.fromMillisecondsSinceEpoch(0);
          final dtB = tsB?.toDate() ?? DateTime.fromMillisecondsSinceEpoch(0);

          return _isSortDescending ? dtB.compareTo(dtA) : dtA.compareTo(dtB);
        });

        final docs = rawDocs.where((doc) {
          if (_searchQuery.isEmpty) return true;
          final data = doc.data() as Map<String, dynamic>;
          final String title = (data['title'] ?? '').toString().toLowerCase();
          final String content = (data['content'] ?? '').toString().toLowerCase();
          final String caption = (data['caption'] ?? '').toString().toLowerCase();
          final String summary = (data['summary'] ?? '').toString().toLowerCase();
          final String desc = (data['description'] ?? '').toString().toLowerCase();
          final String category = (data['category'] ?? '').toString().toLowerCase();

          return title.contains(_searchQuery) ||
              content.contains(_searchQuery) ||
              caption.contains(_searchQuery) ||
              summary.contains(_searchQuery) ||
              desc.contains(_searchQuery) ||
              category.contains(_searchQuery);
        }).toList();

        if (docs.isEmpty) {
          return Center(
            child: Text(
              'No results matching "$_searchQuery".',
              style: GoogleFonts.sourceSans3(
                fontSize: 14,
                color: kDeepOlive.withOpacity(0.6),
              ),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data() as Map<String, dynamic>;

            final String title = data['title'] ?? 'Untitled';
            final String subtext = data['content'] ??
                data['caption'] ??
                data['summary'] ??
                data['description'] ??
                '';
            final Timestamp? ts = (data[timestampField] ?? data['createdAt'] ?? data['eventDate']) as Timestamp?;
            final String timeAgo = _getRelativeTime(ts?.toDate());

            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 12),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: kDeepOlive.withOpacity(0.12)),
              ),
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: CircleAvatar(
                  backgroundColor: kTerracotta.withOpacity(0.12),
                  child: Icon(leadIcon, color: kTerracotta, size: 22),
                ),
                title: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                    if (timeAgo.isNotEmpty)
                      Text(
                        timeAgo,
                        style: GoogleFonts.sourceSans3(
                          fontSize: 11,
                          color: kDeepOlive.withOpacity(0.55),
                        ),
                      ),
                  ],
                ),
                subtitle: subtext.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          subtext,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.sourceSans3(
                            fontSize: 13,
                            color: kDeepOlive.withOpacity(0.75),
                          ),
                        ),
                      )
                    : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined,
                          color: kDeepOlive, size: 20),
                      tooltip: 'Edit',
                      onPressed: () => onEdit(doc.id, data),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline,
                          color: Colors.red, size: 20),
                      tooltip: 'Delete',
                      onPressed: () => _confirmDelete(collection, doc.id, title),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: kDeepOlive),
        title: Text(
          'Published Content History',
          style: GoogleFonts.sourceSans3(
            color: kDeepOlive,
            fontWeight: FontWeight.bold,
            fontSize: 19,
          ),
        ),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: kTerracotta,
          labelColor: kTerracotta,
          unselectedLabelColor: Colors.grey.shade700,
          labelStyle: GoogleFonts.sourceSans3(fontWeight: FontWeight.bold, fontSize: 13),
          unselectedLabelStyle: GoogleFonts.sourceSans3(fontWeight: FontWeight.w600, fontSize: 13),
          tabs: const [
            Tab(child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Announcements'))),
            Tab(child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Class Moments'))),
            Tab(child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Parenting Newspapers'))),
            Tab(child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Parenting Articles'))),
            Tab(child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Events'))),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          Column(
            children: [
              _buildSearchBar(),
              Expanded(
                child: _buildContentList(
                  collection: 'notices',
                  timestampField: 'createdAt',
                  leadIcon: Icons.campaign,
                  onEdit: _editNotice,
                ),
              ),
            ],
          ),
          Column(
            children: [
              _buildSearchBar(),
              Expanded(
                child: _buildContentList(
                  collection: 'highlights',
                  timestampField: 'createdAt',
                  leadIcon: Icons.video_library,
                  onEdit: _editHighlight,
                ),
              ),
            ],
          ),
          Column(
            children: [
              _buildSearchBar(),
              Expanded(
                child: _buildContentList(
                  collection: 'articles',
                  timestampField: 'createdAt',
                  leadIcon: Icons.article,
                  onEdit: _editArticle,
                ),
              ),
            ],
          ),
          Column(
            children: [
              _buildSearchBar(),
              Expanded(
                child: _buildContentList(
                  collection: 'parenting_articles',
                  timestampField: 'createdAt',
                  leadIcon: Icons.menu_book_rounded,
                  onEdit: _editParentingArticle,
                ),
              ),
            ],
          ),
          Column(
            children: [
              _buildSearchBar(),
              Expanded(
                child: _buildContentList(
                  collection: 'events',
                  timestampField: 'eventDate',
                  leadIcon: Icons.event,
                  onEdit: _editEvent,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}