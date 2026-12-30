import 'package:flutter/material.dart';
import 'shared_chat.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../neural_chat/chat_glass_surface.dart';
import '../dashboard/analysis_workspace_theme.dart';
import '../dashboard/data_screen.dart';
import '../neural_chat/chat_console.dart';
import '../auth/management_shimmer.dart';

/// Focused AI analysis surface that reuses DataScreenState's existing
/// authenticated chat and report operations. Pipeline and data tools stay
/// in their existing Data Screen destinations.
class AiAnalyticsWorkspace extends StatefulWidget {
  final DataScreenState state;
  const AiAnalyticsWorkspace({super.key, required this.state});

  @override
  State<AiAnalyticsWorkspace> createState() => _AiAnalyticsWorkspaceState();
}

class _AiAnalyticsWorkspaceState extends State<AiAnalyticsWorkspace> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final loading = widget.state.isLoading && widget.state.analysisData == null;
    return SkeletonReveal(
      loading: loading,
      viewport: true,
      child: loading ? const _AiAnalyticsLoadingSkeleton() : _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final summary = widget.state.analysisData?['summary'];
    final rows = summary is Map ? summary['rows'] : null;
    final rowCount = widget.state.uploadedFile?.dataRowCount ??
        (rows is num ? rows.toInt() : null);
    final source = widget.state.dataSourceMode == DataSourceMode.uploadedFile
        ? (widget.state.currentFileName ?? 'Uploaded file')
        : widget.state.activeSheetName;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AiHeader(
            source: source,
            rowCount: rowCount,
            columns: widget.state.detectedHeaders.length,
            managed: widget.state.isManagedDatasetSession,
          ),
          const SizedBox(height: 14),
          Center(
            child: GlassTabBar.bottom(
              tabs: const [
                GlassTab(
                  icon: Icon(Icons.insights_outlined),
                  activeIcon: Icon(Icons.insights_rounded),
                  label: 'Snapshot',
                  glowColor: AnalysisWorkspaceTheme.accent,
                ),
                GlassTab(
                  icon: Icon(Icons.description_outlined),
                  activeIcon: Icon(Icons.description_rounded),
                  label: 'Report',
                  glowColor: AnalysisWorkspaceTheme.aqua,
                ),
                GlassTab(
                  icon: Icon(Icons.forum_outlined),
                  activeIcon: Icon(Icons.forum_rounded),
                  label: 'Ask Data',
                  glowColor: AnalysisWorkspaceTheme.blue,
                ),
                if (const bool.fromEnvironment('INSIGHTFLOW_SHARED_CHAT'))
                  GlassTab(
                    icon: Icon(Icons.devices_outlined),
                    activeIcon: Icon(Icons.devices_rounded),
                    label: 'Shared chat',
                    glowColor: AnalysisWorkspaceTheme.aqua,
                  ),
              ],
              selectedIndex: _selectedTab,
              onTabSelected: (index) => setState(() => _selectedTab = index),
              horizontalPadding: 8,
              verticalPadding: 0,
              barHeight: 56,
              iconSize: 19,
              labelFontSize: 10,
              magnification: 1.12,
              selectedLabelColor: AnalysisWorkspaceTheme.aqua,
              unselectedLabelColor: AnalysisWorkspaceTheme.textSecondary,
              indicatorColor: AnalysisWorkspaceTheme.accentSoft.withValues(alpha: .34),
              interactionGlowColor: AnalysisWorkspaceTheme.accent,
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final selectedContent = _selectedTab == 3 ? sharedChatForSession() : _selectedTab == 2
                    ? _ConversationPanel(state: widget.state)
                    : _AnalysisPanel(
                        state: widget.state,
                        selectedTab: _selectedTab,
                      );
                if (box.maxWidth < 820 && box.maxHeight < 520) {
                  return SingleChildScrollView(
                    physics: widget.state.isManagedDatasetSession
                        ? const AlwaysScrollableScrollPhysics()
                        : null,
                    child: SizedBox(height: 520, child: selectedContent),
                  );
                }
                return selectedContent;
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AiAnalyticsLoadingSkeleton extends StatelessWidget {
  const _AiAnalyticsLoadingSkeleton();

  Widget _line(double width, double height, {double radius = 7}) =>
      ManagementShimmerBlock(width: width, height: height, radius: radius);

  Widget _panel({required Widget child, bool report = false}) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AnalysisWorkspaceTheme.surface.withValues(alpha: .84),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AnalysisWorkspaceTheme.borderSoft),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _line(18, 18),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _line(report ? 130 : 140, 20),
            const SizedBox(height: 3),
            _line(report ? 250 : 290, 15),
          ],
        )),
        if (report) _line(105, 36, radius: 10),
      ]),
      const SizedBox(height: 16),
      Expanded(child: child),
    ]),
  );

  Widget _snapshot() => _panel(child: SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(), child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < 3; i++) ...[
        if (i > 0) const SizedBox(height: 10),
        _line(230, 34, radius: 9),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 7, runSpacing: 7, children: [
        _line(85, 27, radius: 20),
        _line(100, 27, radius: 20),
        _line(135, 27, radius: 20),
      ]),
    ],
  )));

  Widget _report() => _panel(report: true, child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _line(155, 24),
      const SizedBox(height: 10),
      _line(270, 16),
      const SizedBox(height: 8),
      _line(220, 16),
    ],
  ));

  Widget _conversation() => _panel(child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        _line(165, 32, radius: 16),
        _line(175, 32, radius: 16),
        _line(185, 32, radius: 16),
        _line(200, 32, radius: 16),
      ]),
      const SizedBox(height: 10),
      Expanded(child: Container(
        decoration: BoxDecoration(
          color: AnalysisWorkspaceTheme.surface.withValues(alpha: .65),
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _line(260, 18),
            const SizedBox(height: 12),
            _line(220, 18),
            const Spacer(),
            _line(300, 44, radius: 10),
          ],
        ),
      )),
    ],
  ));

  Widget _analysisColumn() => Column(children: [
    Expanded(flex: 6, child: _snapshot()),
    const SizedBox(height: 12),
    Expanded(flex: 5, child: _report()),
  ]);

  @override
  Widget build(BuildContext context) => ManagementShimmer(
    label: 'Loading AI Analytics',
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AnalysisWorkspaceTheme.surface.withValues(alpha: .92),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AnalysisWorkspaceTheme.borderSoft),
          ),
          child: Row(children: [
            _line(46, 46, radius: 14),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _line(155, 25),
                const SizedBox(height: 4),
                _line(290, 18),
                const SizedBox(height: 10),
                Wrap(spacing: 7, runSpacing: 6, children: [
                  _line(120, 27, radius: 20),
                  _line(95, 27, radius: 20),
                  _line(100, 27, radius: 20),
                ]),
              ],
            )),
          ]),
        ),
        const SizedBox(height: 12),
        Expanded(child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 820) {
            if (box.maxHeight < 620) {
              return SingleChildScrollView(child: Column(children: [
                SizedBox(height: 380, child: _analysisColumn()),
                const SizedBox(height: 12),
                SizedBox(height: 520, child: _conversation()),
              ]));
            }
            final chatHeight =
                (box.maxHeight * .64).clamp(270.0, 600.0).toDouble();
            return Column(children: [
              SizedBox(height: box.maxHeight - chatHeight - 10,
                  child: _analysisColumn()),
              const SizedBox(height: 10),
              SizedBox(height: chatHeight, child: _conversation()),
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 5, child: _analysisColumn()),
              const SizedBox(width: 12),
              Expanded(flex: 7, child: _conversation()),
            ],
          );
        })),
      ]),
    ),
  );
}

class _AiHeader extends StatelessWidget {
  final String source;
  final int? rowCount;
  final int columns;
  final bool managed;

  const _AiHeader({
    required this.source,
    required this.rowCount,
    required this.columns,
    required this.managed,
  });

  @override
  Widget build(BuildContext context) {
    final rowLabel = rowCount == null ? 'Rows not measured' : '$rowCount rows';
    return GlassContainer.card(
      padding: const EdgeInsets.all(20),
      shape: const LiquidRoundedSuperellipse(borderRadius: 22),
            useOwnLayer: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AnalysisWorkspaceTheme.accent, AnalysisWorkspaceTheme.aqua],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: AnalysisWorkspaceTheme.accent.withValues(alpha: .24),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: const Icon(Icons.auto_awesome_rounded,
                    color: AnalysisWorkspaceTheme.background, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'AI ANALYST',
                      style: TextStyle(
                        color: AnalysisWorkspaceTheme.aqua,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.8,
                      ),
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'Find the story in your data.',
                      style: TextStyle(
                        color: AnalysisWorkspaceTheme.textPrimary,
                        fontSize: 22,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.55,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Explore signals, build a report, and turn findings into your next decision.',
                      style: TextStyle(
                        color: AnalysisWorkspaceTheme.textSecondary,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill(icon: Icons.dataset_outlined,
                  label: source.isEmpty ? 'Current data source' : source),
              _Pill(icon: Icons.table_rows_outlined, label: rowLabel),
              _Pill(icon: Icons.view_column_outlined, label: '$columns columns'),
              if (managed)
                const _Pill(icon: Icons.verified_user_outlined,
                    label: 'Managed dataset'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Pill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: AnalysisWorkspaceTheme.surface.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: AnalysisWorkspaceTheme.borderSoft),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 13, color: AnalysisWorkspaceTheme.accentSoft),
      const SizedBox(width: 5),
      Text(label, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AnalysisWorkspaceTheme.textMuted, fontSize: 11)),
    ]),
  );
}

class _AnalysisPanel extends StatelessWidget {
  final DataScreenState state;
  final int selectedTab;
  const _AnalysisPanel({required this.state, required this.selectedTab});

  @override
  Widget build(BuildContext context) {
    final report = state.aiReport;
    final summary = state.analysisData?['summary'];
    final rows = summary is Map ? summary['rows'] : null;
    if (selectedTab == 0) {
      return _AnalystPanel(
        title: 'Analysis snapshot',
        subtitle: 'Signals from the current analysis, not a second dashboard.',
        icon: Icons.insights_outlined,
        child: ListView(
          children: [
            _SnapshotRow(label: 'Detected columns',
                value: state.detectedHeaders.length.toString(),
                icon: Icons.view_column_outlined),
            _SnapshotRow(label: 'Rows analyzed',
                value: rows is num ? rows.toString() : 'Not available',
                icon: Icons.table_rows_outlined),
            _SnapshotRow(label: 'Report status',
                value: state.isGeneratingReport
                    ? 'Generating'
                    : report == null ? 'Not generated' : 'Ready',
                icon: Icons.description_outlined),
            const SizedBox(height: 12),
            Wrap(spacing: 7, runSpacing: 7, children: [
              _CountChip(label: 'KPIs', value: report?.detectedKpis.length ?? 0),
              _CountChip(label: 'Outliers', value: report?.outliers.length ?? 0),
              _CountChip(label: 'Recommendations',
                  value: report?.recommendations.length ?? 0),
            ]),
            if (state.reportError?.isNotEmpty == true) ...[
              const SizedBox(height: 10),
              _Notice(message: state.reportError!),
            ],
            if (state.detailAnalysisError?.isNotEmpty == true) ...[
              const SizedBox(height: 8),
              _Notice(message: state.detailAnalysisError!),
            ],
          ],
        ),
      );
    }

    return _Panel(
      title: 'Report & next steps',
      subtitle: 'Generate a report through the existing analysis flow.',
      icon: Icons.summarize_outlined,
      trailing: FilledButton.tonalIcon(
        onPressed: state.isGeneratingReport ? null : state.generateReport,
        icon: state.isGeneratingReport
            ? const SizedBox(width: 15, height: 15,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.play_arrow, size: 17),
        label: Text(state.isGeneratingReport ? 'Working' : 'Generate'),
      ),
      child: state.reportText?.isNotEmpty == true
          ? SingleChildScrollView(
              child: SelectableText(state.reportText!,
                  style: const TextStyle(
                      color: AnalysisWorkspaceTheme.textPrimary,
                      height: 1.45, fontSize: 12)),
            )
          : const _EmptyPrompt(
              icon: Icons.auto_awesome_outlined,
              title: 'No report yet',
              message: 'Generate a report when you are ready to turn the current analysis into a summary.',
            ),
    );
  }
}

class _ConversationPanel extends StatelessWidget {
  final DataScreenState state;
  const _ConversationPanel({required this.state});

  static const _prompts = [
    'Summarize the key findings',
    'Find unusual patterns or risks',
    'Explain the biggest changes',
    'What should I investigate next?',
  ];

  @override
  Widget build(BuildContext context) => _Panel(
    title: 'Ask your data',
    subtitle: 'Uses the existing chat and authorization flow.',
    icon: Icons.forum_outlined,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _prompts.map((prompt) => ChatGlassSurface(
            radius: 12,
            child: ActionChip(
              backgroundColor: Colors.transparent,
              side: BorderSide.none,
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.arrow_outward, size: 13),
              label: Text(prompt, style: const TextStyle(fontSize: 11)),
              onPressed: state.isSearchingChat ? null : () {
                state.chatController.text = prompt;
                state.processChatQuery();
              },
            ),
          )).toList(),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ChatConsole(state: state, fullHeight: true),
          ),
        ),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  const _Panel({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) => GlassContainer.card(
    padding: const EdgeInsets.all(14),
    shape: const LiquidRoundedSuperellipse(borderRadius: 16),
    useOwnLayer: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(icon, size: 18, color: AnalysisWorkspaceTheme.accentSoft),
          const SizedBox(width: 8),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(
                  color: AnalysisWorkspaceTheme.textPrimary, fontSize: 14,
                  fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(subtitle, style: const TextStyle(
                  color: AnalysisWorkspaceTheme.textMuted, fontSize: 11)),
            ],
          )),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ]),
        const SizedBox(height: 12),
        Expanded(child: child),
      ],
    ),
  );
}

class _AnalystPanel extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;
  const _AnalystPanel({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => GlassContainer.card(
    padding: const EdgeInsets.all(17),
    shape: const LiquidRoundedSuperellipse(borderRadius: 20),
    useOwnLayer: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AnalysisWorkspaceTheme.accent.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: AnalysisWorkspaceTheme.accent.withValues(alpha: .22),
              ),
            ),
            child: Icon(icon, size: 17, color: AnalysisWorkspaceTheme.accent),
          ),
          const SizedBox(width: 11),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(
                color: AnalysisWorkspaceTheme.textPrimary, fontSize: 14,
                fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(subtitle, style: const TextStyle(
                color: AnalysisWorkspaceTheme.textSecondary, fontSize: 11)),
            ],
          )),
        ]),
        const SizedBox(height: 15),
        Expanded(child: child),
      ],
    ),
  );
}

class _SnapshotRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  const _SnapshotRow({required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(children: [
      Icon(icon, size: 16, color: AnalysisWorkspaceTheme.textMuted),
      const SizedBox(width: 9),
      Expanded(child: Text(label,
          style: const TextStyle(color: AnalysisWorkspaceTheme.textMuted, fontSize: 12))),
      Flexible(child: Text(value, textAlign: TextAlign.end,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AnalysisWorkspaceTheme.textPrimary,
              fontSize: 12, fontWeight: FontWeight.w600))),
    ]),
  );
}

class _CountChip extends StatelessWidget {
  final String label;
  final int value;
  const _CountChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: AnalysisWorkspaceTheme.accentSoft.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AnalysisWorkspaceTheme.accentSoft.withValues(alpha: 0.2)),
    ),
    child: Text('$label  $value', style: const TextStyle(
        color: AnalysisWorkspaceTheme.textPrimary, fontSize: 11, fontWeight: FontWeight.w600)),
  );
}

class _Notice extends StatelessWidget {
  final String message;
  const _Notice({required this.message});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AnalysisWorkspaceTheme.error.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AnalysisWorkspaceTheme.error.withValues(alpha: 0.25)),
    ),
    child: Text(message, style: const TextStyle(
        color: AnalysisWorkspaceTheme.textPrimary, fontSize: 11)),
  );
}

class _EmptyPrompt extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const _EmptyPrompt({required this.icon, required this.title, required this.message});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 28, color: AnalysisWorkspaceTheme.textMuted),
        const SizedBox(height: 9),
        Text(title, style: const TextStyle(
            color: AnalysisWorkspaceTheme.textPrimary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        Text(message, textAlign: TextAlign.center,
            style: const TextStyle(color: AnalysisWorkspaceTheme.textMuted,
                fontSize: 12, height: 1.4)),
      ]),
    ),
  );
}
