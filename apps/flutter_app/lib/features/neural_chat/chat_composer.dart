import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../theme/flat_glass_settings.dart';
import '../dashboard/analysis_workspace_theme.dart';

class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    required this.busy,
    this.onPickDataset,
    this.replacesSession = false,
    this.placeholder = 'Ask about your data…',
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final bool busy;
  final VoidCallback? onPickDataset;
  final bool replacesSession;
  final String placeholder;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final _focus = FocusNode();
  bool _wrapped = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.busy ||
        widget.controller.text.trim().isEmpty ||
        !widget.controller.value.composing.isCollapsed)
      return;
    widget.onSend();
  }

  Future<void> _pick() async {
    if (widget.replacesSession) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Change dataset?'),
          content: const Text(
            'Loading a new dataset clears the current conversation and analysis.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Choose file'),
            ),
          ],
        ),
      );
      if (!mounted || proceed != true) return;
    }
    if (!widget.busy) widget.onPickDataset?.call();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (_, event) {
        final keys = HardwareKeyboard.instance;
        if (!_focus.hasFocus ||
            keys.isShiftPressed ||
            !widget.controller.value.composing.isCollapsed ||
            (event.logicalKey != LogicalKeyboardKey.enter &&
                event.logicalKey != LogicalKeyboardKey.numpadEnter)) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) _submit();
        return KeyEventResult.handled;
      },
      child: AnimatedSize(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        alignment: Alignment.bottomCenter,
        child: GlassTextField(
          controller: widget.controller,
          focusNode: _focus,
          placeholder: widget.placeholder,
          minLines: 1,
          maxLines: 5,
          minHeight: 44,
          maxHeight: 160,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          iconAlignment: CrossAxisAlignment.end,
          onLineCountChanged: (lines) {
            if (mounted && _wrapped != (lines > 1)) {
              setState(() => _wrapped = lines > 1);
            }
          },
          shape: LiquidRoundedSuperellipse(borderRadius: _wrapped ? 12 : 22),
          useOwnLayer: true,
          // Standard passes the calibrated thickness through unchanged on web.
          quality: GlassQuality.standard,
          settings: flatGlassSettings,
          interactionBehavior: GlassInteractionBehavior.full,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          bottom: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                if (widget.onPickDataset != null)
                  IconButton(
                    tooltip: 'Choose dataset',
                    icon: const Icon(
                      CupertinoIcons.paperclip,
                      size: 20,
                      color: AnalysisWorkspaceTheme.textSecondary,
                    ),
                    onPressed: widget.busy ? null : _pick,
                  ),
                const Spacer(),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: widget.controller,
                  builder: (context, value, _) {
                    final ready =
                        value.text.trim().isNotEmpty &&
                        value.composing.isCollapsed;
                    return AnimatedSwitcher(
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: ScaleTransition(scale: animation, child: child),
                      ),
                      child: IconButton(
                        key: ValueKey(
                          widget.busy
                              ? 'sending'
                              : ready
                              ? 'send'
                              : 'idle',
                        ),
                        tooltip: widget.busy
                            ? 'Waiting for response'
                            : 'Send message',
                        onPressed: ready && !widget.busy ? _submit : null,
                        color: AnalysisWorkspaceTheme.aqua,
                        disabledColor: AnalysisWorkspaceTheme.textMuted,
                        icon: widget.busy
                            ? const CupertinoActivityIndicator()
                            : const Icon(
                                CupertinoIcons.arrow_up_circle_fill,
                                size: 28,
                              ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
