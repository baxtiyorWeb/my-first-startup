import 'package:material_ui/material_ui.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/formatters.dart';
import 'formatted_text_editing_controller.dart';

class CreatePostFormatToolbar extends StatelessWidget {
  final FormattedTextEditingController controller;
  final bool isDark;

  const CreatePostFormatToolbar({
    super.key,
    required this.controller,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = AppColors.cardSurface(isDark);
    final hairline = AppColors.hairline(isDark);
    final iconColor =
        isDark ? AppColors.textPrimaryDark : AppColors.textPrimaryLight;

    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(
          top: BorderSide(color: hairline, width: 0.7),
          bottom: BorderSide(color: hairline, width: 0.7),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        physics: const BouncingScrollPhysics(),
        children: [
          _FormatTextButton(
            label: 'H2',
            tooltip: 'Sarlavha 2 (H2)',
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('## '),
          ),
          const SizedBox(width: 4),
          _FormatTextButton(
            label: 'H3',
            tooltip: 'Kichik sarlavha (H3)',
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('### '),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_bold_rounded,
            tooltip: 'Qalin (Bold)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyFormat('**', '**'),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_italic_rounded,
            tooltip: 'Qiya (Italic)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyFormat('*', '*'),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_quote_rounded,
            tooltip: 'Iqtibos (Quote)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('> '),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.format_list_bulleted_rounded,
            tooltip: 'Ro\'yxat (List)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyLinePrefix('• '),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.code_rounded,
            tooltip: 'Kod (Code)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => controller.applyFormat('`', '`'),
          ),
          const SizedBox(width: 4),
          _FormatIconButton(
            icon: Icons.link_rounded,
            tooltip: 'Havola (Link)',
            iconColor: iconColor,
            isDark: isDark,
            onPressed: () => _showInsertLinkDialog(context),
          ),
        ],
      ),
    );
  }

  Future<void> _showInsertLinkDialog(BuildContext context) async {
    final sel = controller.selection;
    String initialLabel = '';
    if (sel.isValid && !sel.isCollapsed && sel.end <= controller.text.length) {
      initialLabel = controller.text.substring(sel.start, sel.end).trim();
    }

    final result = await showDialog<({String label, String url})>(
      context: context,
      builder: (_) => _InsertLinkDialog(
        initialLabel: initialLabel,
        isDark: isDark,
      ),
    );

    if (result != null) {
      controller.insertLink(
        defaultLabel: result.label,
        defaultUrl: result.url,
      );
    }
  }
}

class _InsertLinkDialog extends StatefulWidget {
  final String initialLabel;
  final bool isDark;

  const _InsertLinkDialog({
    required this.initialLabel,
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
    _urlController = TextEditingController();
  }

  @override
  void dispose() {
    _labelController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  void _submit() {
    final normalized = ContentUtils.normalizeExternalUrl(_urlController.text);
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
  final bool isDark;
  final VoidCallback onPressed;

  const _FormatIconButton({
    required this.icon,
    required this.tooltip,
    required this.iconColor,
    required this.isDark,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onPressed,
          child: Container(
            width: 34,
            height: 32,
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: iconColor),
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
  final VoidCallback onPressed;

  const _FormatTextButton({
    required this.label,
    required this.tooltip,
    required this.isDark,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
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
                color: isDark
                    ? AppColors.textPrimaryDark
                    : AppColors.textPrimaryLight,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
