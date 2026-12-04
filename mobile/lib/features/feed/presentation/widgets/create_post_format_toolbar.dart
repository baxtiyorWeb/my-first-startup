import 'package:material_ui/material_ui.dart';
import '../../../../core/rich_text/rich_text_document.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import 'formatted_text_editing_controller.dart';

class CreatePostFormatToolbar extends StatelessWidget {
  final FormattedTextEditingController controller;
  final bool isDark;
  final FocusNode? editorFocusNode;

  const CreatePostFormatToolbar({
    super.key,
    required this.controller,
    required this.isDark,
    this.editorFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = AppColors.cardSurface(isDark);
    final hairline = AppColors.hairline(isDark);
    final iconColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final disabledColor =
        isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final activeBg = AppColors.accentSurface(isDark);
    final activeFg = AppColors.accent(isDark);

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final block = controller.currentBlockType;
        final isBold = controller.isMarkActive(RichInlineMark.bold);
        final isItalic = controller.isMarkActive(RichInlineMark.italic);
        final isCode = controller.isMarkActive(RichInlineMark.code);
        final hasLink = controller.activeLinkHref != null;

        return FocusScope(
          canRequestFocus: false,
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: bgColor,
              border: Border(
                top: BorderSide(color: hairline, width: 0.7),
                bottom: BorderSide(color: hairline, width: 0.7),
              ),
            ),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              physics: const BouncingScrollPhysics(),
              children: [
                _FormatTextButton(
                  label: 'H2',
                  tooltip: 'Sarlavha 2 (H2)',
                  isDark: isDark,
                  isActive: block == RichBlockType.heading2,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleBlock(RichBlockType.heading2),
                ),
                const SizedBox(width: 4),
                _FormatTextButton(
                  label: 'H3',
                  tooltip: 'Kichik sarlavha (H3)',
                  isDark: isDark,
                  isActive: block == RichBlockType.heading3,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleBlock(RichBlockType.heading3),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.format_bold_rounded,
                  tooltip: 'Qalin (Bold)',
                  iconColor: iconColor,
                  isActive: isBold,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleMark(RichInlineMark.bold),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.format_italic_rounded,
                  tooltip: 'Qiya (Italic)',
                  iconColor: iconColor,
                  isActive: isItalic,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleMark(RichInlineMark.italic),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.format_quote_rounded,
                  tooltip: 'Iqtibos (Quote)',
                  iconColor: iconColor,
                  isActive: block == RichBlockType.blockquote,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleBlock(RichBlockType.blockquote),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.format_list_bulleted_rounded,
                  tooltip: 'Ro‘yxat (List)',
                  iconColor: iconColor,
                  isActive: block == RichBlockType.bulletList,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleBlock(RichBlockType.bulletList),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.format_list_numbered_rounded,
                  tooltip: 'Raqamli ro‘yxat',
                  iconColor: iconColor,
                  isActive: block == RichBlockType.orderedList,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleBlock(RichBlockType.orderedList),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.code_rounded,
                  tooltip: 'Kod (Code)',
                  iconColor: iconColor,
                  isActive: isCode,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => controller.toggleMark(RichInlineMark.code),
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.link_rounded,
                  tooltip: 'Havola (Link)',
                  iconColor: iconColor,
                  isActive: hasLink,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: () => _showInsertLinkDialog(context),
                ),
                const SizedBox(width: 6),
                VerticalDivider(
                  width: 8,
                  thickness: 0.7,
                  indent: 6,
                  endIndent: 6,
                  color: hairline,
                ),
                const SizedBox(width: 2),
                _FormatIconButton(
                  icon: Icons.undo_rounded,
                  tooltip: 'Bekor qilish (Undo)',
                  iconColor: controller.canUndo ? iconColor : disabledColor,
                  isActive: false,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: controller.canUndo ? controller.undo : null,
                ),
                const SizedBox(width: 4),
                _FormatIconButton(
                  icon: Icons.redo_rounded,
                  tooltip: 'Qaytarish (Redo)',
                  iconColor: controller.canRedo ? iconColor : disabledColor,
                  isActive: false,
                  activeBg: activeBg,
                  activeFg: activeFg,
                  onPressed: controller.canRedo ? controller.redo : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showInsertLinkDialog(BuildContext context) async {
    final sel = controller.selection;
    String initialLabel = '';
    if (sel.isValid && !sel.isCollapsed && sel.end <= controller.text.length) {
      initialLabel = controller.text.substring(sel.start, sel.end).trim();
    }
    final initialUrl = controller.activeLinkHref ?? '';

    final result = await showDialog<({String label, String url})>(
      context: context,
      builder: (_) => _InsertLinkDialog(
        initialLabel: initialLabel,
        initialUrl: initialUrl,
        isDark: isDark,
      ),
    );

    if (result != null) {
      controller.insertLink(
        defaultLabel: result.label,
        defaultUrl: result.url,
      );
    }
    editorFocusNode?.requestFocus();
  }
}

class _InsertLinkDialog extends StatefulWidget {
  final String initialLabel;
  final String initialUrl;
  final bool isDark;

  const _InsertLinkDialog({
    required this.initialLabel,
    required this.initialUrl,
    required this.isDark,
  });

  @override
  State<_InsertLinkDialog> createState() => _InsertLinkDialogState();
}

class _InsertLinkDialogState extends State<_InsertLinkDialog> {
  late final TextEditingController _labelController;
  late final TextEditingController _urlController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController(text: widget.initialLabel);
    _urlController = TextEditingController(text: widget.initialUrl);
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  void _submit() {
    final normalized = ContentUtils.normalizeSafeHref(_urlController.text);
    if (normalized == null) {
      setState(() {
        _errorText = 'To‘g‘ri havola kiriting (masalan: https://geters.uz)';
      });
      return;
    }
    var label = _labelController.text.trim();
    if (label.isEmpty) {
      final uri = Uri.tryParse(normalized);
      final path = (uri != null && uri.path != '/') ? uri.path : '';
      label = uri != null && uri.host.isNotEmpty
          ? '${uri.host}$path'
          : normalized;
    }
    Navigator.of(context).pop((label: label, url: normalized));
  }

  @override
  Widget build(BuildContext context) {
    final surface = AppColors.cardSurface(widget.isDark);
    final textColor =
        widget.isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;
    final subtleColor = widget.isDark
        ? AppColors.textSecondaryDark
        : AppColors.textSecondaryLight;
    final accent = AppColors.accent(widget.isDark);

    return AlertDialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      title: Text(
        'Havola qo‘shish',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _labelController,
            style: TextStyle(color: textColor, fontSize: 14.5),
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Havola matni',
              hintText: 'Masalan: Geters sayti',
              labelStyle: TextStyle(color: subtleColor),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _urlController,
            autofocus: true,
            keyboardType: TextInputType.url,
            style: TextStyle(color: textColor, fontSize: 14.5),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
            decoration: InputDecoration(
              labelText: 'URL manzili',
              hintText: 'https://geters.uz',
              errorText: _errorText,
              labelStyle: TextStyle(color: subtleColor),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Bekor qilish',
            style: TextStyle(color: subtleColor),
          ),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(
            'Qo‘shish',
            style: TextStyle(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _FormatIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color iconColor;
  final bool isActive;
  final Color activeBg;
  final Color activeFg;
  final VoidCallback? onPressed;

  const _FormatIconButton({
    required this.icon,
    required this.tooltip,
    required this.iconColor,
    required this.isActive,
    required this.activeBg,
    required this.activeFg,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive ? activeBg : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(8),
          onTap: onPressed,
          child: Container(
            width: 34,
            height: 32,
            alignment: Alignment.center,
            child: Icon(
              icon,
              size: 19,
              color: isActive ? activeFg : iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _FormatTextButton extends StatelessWidget {
  final String label;
  final String tooltip;
  final bool isDark;
  final bool isActive;
  final Color activeBg;
  final Color activeFg;
  final VoidCallback onPressed;

  const _FormatTextButton({
    required this.label,
    required this.tooltip,
    required this.isDark,
    required this.isActive,
    required this.activeBg,
    required this.activeFg,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isActive ? activeBg : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(8),
          onTap: onPressed,
          child: Container(
            width: 34,
            height: 32,
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: isActive
                    ? activeFg
                    : (isDark
                        ? AppColors.textPrimaryDark
                        : AppColors.textPrimaryLight),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
