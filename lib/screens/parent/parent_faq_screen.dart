import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

const Color kDeepOlive = Color(0xFF1A2F25);
const Color kWarmCream = Color(0xFFFBF9F5);
const Color kTerracotta = Color(0xFFC85A32);

class _FaqItem {
  final String question;
  final String answer;
  final bool hasContactActions;

  const _FaqItem({
    required this.question,
    required this.answer,
    this.hasContactActions = false,
  });
}

class _FaqCategory {
  final String title;
  final IconData icon;
  final List<_FaqItem> items;

  const _FaqCategory({
    required this.title,
    required this.icon,
    required this.items,
  });
}

class ParentFaqScreen extends StatefulWidget {
  const ParentFaqScreen({super.key});

  @override
  State<ParentFaqScreen> createState() => _ParentFaqScreenState();
}

class _ParentFaqScreenState extends State<ParentFaqScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  static const List<_FaqCategory> _categories = [
    _FaqCategory(
      title: 'About the Program',
      icon: Icons.shield_outlined,
      items: [
        _FaqItem(
          question: 'What is Jr. Warrior?',
          answer:
              'Jr. Warrior is a character-development program built around fun, high-energy fitness for children. Through games, challenges, and real physical activity, we help kids build confidence, focus, discipline, emotional strength, and the values that shape who they become.',
        ),
        _FaqItem(
          question: 'What age group is it for?',
          answer:
              'Jr. Warrior is designed for children aged 5 to 12, with activities adapted to suit each age and stage.',
        ),
        _FaqItem(
          question: 'What will my child actually do in a class?',
          answer:
              'Every session blends movement with meaning, exercises, team games, and challenges that build the body, alongside moments that teach character, focus, and how to handle emotions. No two classes feel the same, and your child will always leave having moved, played, and grown.',
        ),
      ],
    ),
    _FaqCategory(
      title: 'About the Warrior Codes',
      icon: Icons.military_tech_outlined,
      items: [
        _FaqItem(
          question: 'What are the Warrior Codes?',
          answer:
              'The Warrior Codes are the heart of our program. Each code is a single value, like courage, respect, or gratitude, that your child learns to live, both on the field and at home. As they practise and earn each code, they climb through the ranks toward becoming a full Warrior.',
        ),
        _FaqItem(
          question: 'How does my child progress?',
          answer:
              'Your child earns a code by living it at home and sharing how they did in class. Once their coach approves it, the next code unlocks. Every four codes earns a new rank, from Recruit all the way to Warrior.',
        ),
        _FaqItem(
          question: 'What do I need to do as a parent?',
          answer:
              'Just a little light accountability. When your child is working on a code, notice and gently encourage them at home. A warm question like “did you live your Warrior Code today?” is all it takes. Your interest is what makes it stick.',
        ),
        _FaqItem(
          question: 'How do I mark a code as practised?',
          answer:
              'Open your child’s current code, and once they’ve genuinely practised it at home, tap “Mark as Practised.” Their coach will review it and confirm, and the next code will unlock.',
        ),
      ],
    ),
    _FaqCategory(
      title: 'Using the App',
      icon: Icons.phone_android_outlined,
      items: [
        _FaqItem(
          question: 'What can I do in this app?',
          answer:
              'You can follow your child’s progress and rank, see their current Warrior Code, read updates from their coach, keep track of events and fees, and find simple parenting guidance in our “Parenting a Warrior” section.',
        ),
        _FaqItem(
          question: 'Will I be notified when my child earns a code or ranks up?',
          answer:
              'Yes. You’ll receive a notification each time your child earns a code, climbs to a new rank, or when their coach posts something new.',
        ),
      ],
    ),
    _FaqCategory(
      title: 'Fees & Scheduling',
      icon: Icons.event_note_outlined,
      items: [
        _FaqItem(
          question: 'How do I see my child’s fee status?',
          answer:
              'Your fee status, amount, and due date are shown in the Fees section. You’ll also receive a gentle reminder from your coach when a payment is due.',
        ),
        _FaqItem(
          question: 'How do I find out about upcoming classes and events?',
          answer:
              'All upcoming classes, special sessions, and guest coaches are listed in the Events section. Check back regularly so your child doesn’t miss anything exciting.',
        ),
      ],
    ),
    _FaqCategory(
      title: 'Something Else',
      icon: Icons.support_agent_outlined,
      items: [
        _FaqItem(
          question: 'I have a question that isn’t answered here.',
          answer:
              'We’d love to help. Reach out to Coach Suhaib directly at +92 331 2277735 or suhaib.serai@gmail.com, and we’ll get back to you.',
          hasContactActions: true,
        ),
      ],
    ),
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _launchUri(Uri uri, String errorMessage) async {
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchQuery.trim().toLowerCase();

    final filteredCategories = _categories
        .map((category) {
          if (query.isEmpty) return category;
          final matchingItems = category.items.where((item) {
            return item.question.toLowerCase().contains(query) ||
                item.answer.toLowerCase().contains(query) ||
                category.title.toLowerCase().contains(query);
          }).toList();
          return _FaqCategory(
            title: category.title,
            icon: category.icon,
            items: matchingItems,
          );
        })
        .where((category) => category.items.isNotEmpty)
        .toList();

    return Scaffold(
      backgroundColor: kWarmCream,
      appBar: AppBar(
        backgroundColor: kWarmCream,
        foregroundColor: kDeepOlive,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'Frequently Asked Questions',
          style: GoogleFonts.sourceSans3(
            color: kDeepOlive,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: kDeepOlive,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: kTerracotta,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.help_outline,
                    color: kWarmCream,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'FREQUENTLY ASKED QUESTIONS',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.0,
                          color: kWarmCream.withOpacity(0.75),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Everything you need to know about Jr. Warrior',
                        style: GoogleFonts.sourceSans3(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: kWarmCream,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _searchController,
            onChanged: (value) => setState(() => _searchQuery = value),
            style: GoogleFonts.sourceSans3(color: kDeepOlive, fontSize: 14.5),
            decoration: InputDecoration(
              hintText: 'Search questions...',
              hintStyle: GoogleFonts.sourceSans3(
                color: kDeepOlive.withOpacity(0.5),
              ),
              prefixIcon: const Icon(Icons.search, color: kTerracotta),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.close,
                        size: 18,
                        color: kDeepOlive.withOpacity(0.6),
                      ),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: kDeepOlive.withOpacity(0.14)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: kDeepOlive.withOpacity(0.14)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: kTerracotta, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (filteredCategories.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kDeepOlive.withOpacity(0.12)),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.search_off_rounded,
                    size: 36,
                    color: kDeepOlive.withOpacity(0.45),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No matching questions found.',
                    style: GoogleFonts.sourceSans3(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: kDeepOlive.withOpacity(0.75),
                    ),
                  ),
                ],
              ),
            )
          else
            ...filteredCategories.map((category) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(category.icon, size: 19, color: kTerracotta),
                        const SizedBox(width: 8),
                        Text(
                          category.title,
                          style: GoogleFonts.sourceSans3(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: kDeepOlive,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...category.items.map((item) => _buildFaqCard(item)),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildFaqCard(_FaqItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kDeepOlive.withOpacity(0.12)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded:
              _searchQuery.isNotEmpty || item.hasContactActions,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          iconColor: kTerracotta,
          collapsedIconColor: kDeepOlive.withOpacity(0.65),
          title: Text(
            item.question,
            style: GoogleFonts.sourceSans3(
              fontSize: 15.5,
              fontWeight: FontWeight.bold,
              color: kDeepOlive,
            ),
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                item.answer,
                style: GoogleFonts.sourceSans3(
                  fontSize: 14.5,
                  height: 1.45,
                  color: kDeepOlive.withOpacity(0.85),
                ),
              ),
            ),
            if (item.hasContactActions) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => _launchUri(
                      Uri.parse('https://wa.me/923312277735'),
                      'Could not open WhatsApp',
                    ),
                    icon: const Icon(Icons.chat_outlined, size: 16),
                    label: Text(
                      'WhatsApp Coach Suhaib',
                      style: GoogleFonts.sourceSans3(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kDeepOlive,
                      foregroundColor: kWarmCream,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _launchUri(
                      Uri.parse('mailto:suhaib.serai@gmail.com'),
                      'Could not open email app',
                    ),
                    icon: const Icon(
                      Icons.email_outlined,
                      size: 16,
                      color: kTerracotta,
                    ),
                    label: Text(
                      'Email Coach',
                      style: GoogleFonts.sourceSans3(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: kTerracotta,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: kTerracotta),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}