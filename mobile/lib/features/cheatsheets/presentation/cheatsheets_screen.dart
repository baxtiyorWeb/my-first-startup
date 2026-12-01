import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/badge_chip.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../data/cheatsheet_data.dart';
import '../models/cheatsheet.dart';
import 'cheatsheet_detail_screen.dart';

class CheatSheetsScreen extends StatefulWidget {
  const CheatSheetsScreen({super.key});

  @override
  State<CheatSheetsScreen> createState() => _CheatSheetsScreenState();
}

class _CheatSheetsScreenState extends State<CheatSheetsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<String> _queryNotifier = ValueNotifier<String>('');
  final ValueNotifier<String> _categoryNotifier =
      ValueNotifier<String>('Barchasi');
  bool _isOpeningDetail = false;
  String? _cachedQuery;
  String? _cachedCategory;
  List<CheatSheet> _cachedFiltered = CheatSheetsData.list;

  static const List<String> _categories = [
    'Barchasi',
    'DevOps & Tooling',
    'Mobile Development',
    'Database & Backend',
  ];

  @override
  void dispose() {
    _queryNotifier.dispose();
    _categoryNotifier.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<CheatSheet> _resolveFiltered(String q, String category) {
    if (_cachedQuery == q && _cachedCategory == category) {
      return _cachedFiltered;
    }
    final filtered = CheatSheetsData.list.where((sheet) {
      final matchesCat = category == 'Barchasi' || sheet.category == category;
      final matchesSearch = q.isEmpty ||
          sheet.title.toLowerCase().contains(q) ||
          sheet.shortDescription.toLowerCase().contains(q) ||
          sheet.sections.any((s) => s.commands.any((c) =>
              c.command.toLowerCase().contains(q) ||
              c.description.toLowerCase().contains(q)));
      return matchesCat && matchesSearch;
    }).toList(growable: false);
    _cachedQuery = q;
    _cachedCategory = category;
    _cachedFiltered = filtered;
    return filtered;
  }

  void _clearSearch() {
    _searchController.clear();
    _queryNotifier.value = '';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Qo\'llanmalar & Cheat Sheet'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (v) {
                final next = v.trim().toLowerCase();
                if (_queryNotifier.value != next) {
                  _queryNotifier.value = next;
                }
              },
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Buyruq yoki qo\'llanma qidirish...',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _searchController,
                  builder: (context, value, _) {
                    if (value.text.isEmpty) return const SizedBox.shrink();
                    return IconButton(
                      onPressed: _clearSearch,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      visualDensity: VisualDensity.compact,
                    );
                  },
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: ValueListenableBuilder<String>(
              valueListenable: _categoryNotifier,
              builder: (context, selectedCategory, _) {
                return Row(
                  children: _categories.map((cat) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: BadgeChip(
                        label: cat,
                        isSelected: selectedCategory == cat,
                        onTap: () => _categoryNotifier.value = cat,
                      ),
                    );
                  }).toList(growable: false),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([_queryNotifier, _categoryNotifier]),
              builder: (context, _) {
                final q = _queryNotifier.value;
                final selectedCategory = _categoryNotifier.value;
                final filtered = _resolveFiltered(q, selectedCategory);

                if (filtered.isEmpty) {
                  return EmptyStateWidget(
                    icon: Icons.code_off_rounded,
                    title: 'Qo\'llanma topilmadi',
                    description:
                        'Qidiruv so\'rovingizga mos buyruq yoki qo\'llanma topilmadi.',
                    actionText: 'Tozalash',
                    onAction: () {
                      _clearSearch();
                      if (_categoryNotifier.value != 'Barchasi') {
                        _categoryNotifier.value = 'Barchasi';
                      }
                    },
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  physics: const BouncingScrollPhysics(),
                  addAutomaticKeepAlives: false,
                  itemCount: filtered.length + 1,
                  itemBuilder: (context, index) {
                    if (index == filtered.length) {
                      return const KeyboardInsetPadding(
                        includeBottomSafeArea: true,
                        child: SizedBox(height: 16),
                      );
                    }
                    return _buildSheetCard(context, filtered[index], isDark);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSheetCard(BuildContext context, CheatSheet item, bool isDark) {
    final accent = AppColors.accent(isDark);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.cardSurface(isDark),
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () async {
            if (_isOpeningDetail) return;
            _isOpeningDetail = true;
            try {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => CheatSheetDetailScreen(sheet: item),
                ),
              );
            } finally {
              _isOpeningDetail = false;
            }
          },
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.accentSurface(isDark),
                        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                      ),
                      child: Icon(
                        _iconForKey(item.icon),
                        color: accent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            style: AppTypography.heading3.copyWith(
                              fontSize: 16,
                              color: isDark
                                  ? AppColors.textPrimaryDark
                                  : AppColors.textPrimaryLight,
                            ),
                          ),
                          Text(
                            item.category,
                            style: AppTypography.caption.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 14,
                      color: isDark
                          ? AppColors.textMutedDark
                          : AppColors.textMutedLight,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  item.shortDescription,
                  style: AppTypography.body.copyWith(
                    color: isDark
                        ? AppColors.textSecondaryDark
                        : AppColors.textSecondaryLight,
                  ),
                ),
                const SizedBox(height: 12),
                if (item.sections.isNotEmpty &&
                    item.sections.first.commands.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppColors.codeSurfaceDark
                          : AppColors.codeSurfaceLight,
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.chevron_right,
                          size: 16,
                          color: AppColors.codeAccent,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.sections.first.commands.first.command,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              color: AppColors.codeText,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _iconForKey(String icon) {
    switch (icon) {
      case 'terminal':
        return Icons.terminal_rounded;
      case 'layers':
        return Icons.layers_rounded;
      case 'phone_android':
        return Icons.phone_android_rounded;
      case 'storage':
        return Icons.storage_rounded;
      default:
        return Icons.code_rounded;
    }
  }
}
