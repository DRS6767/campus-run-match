import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass.dart';
import '../../../core/widgets/ios_list.dart';
import '../../../core/widgets/liquid_glass_page.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus.dart';
import '../domain/location_fix.dart';
import 'campus_confirm_sheet.dart';

/// 搜索校区页：搜全部已收录校区（不受 1000 m 限制），选中后走同一个确认 sheet。
class CampusSearchPage extends StatefulWidget {
  const CampusSearchPage({super.key, required this.controller, this.lastFix});

  final CampusSelectionController controller;

  /// 最近一次定位（可选）：有就顺带显示距离与精度。
  final LocationFix? lastFix;

  @override
  State<CampusSearchPage> createState() => _CampusSearchPageState();
}

class _CampusSearchPageState extends State<CampusSearchPage> {
  final TextEditingController _queryController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<Campus> _results() {
    final q = _query.trim().toLowerCase();
    final all = widget.controller.campuses.where(
      (campus) => campus.status != CampusStatus.rejected,
    );
    if (q.isEmpty) return all.toList();
    return all.where((campus) {
      final haystack = [
        campus.school,
        campus.campusName,
        campus.city,
        campus.district,
        campus.province,
        campus.displayName,
      ].join(' ').toLowerCase();
      return haystack.contains(q);
    }).toList();
  }

  Future<void> _pick(Campus campus) async {
    final fix = widget.lastFix;
    double? edgeDistanceM;
    if (fix != null) {
      edgeDistanceM = math.max(
        0.0,
        haversineMeters(fix.coordinate, campus.center) - campus.radiusM,
      );
    }
    final confirmed = await showCampusConfirmSheet(
      context,
      campus: campus,
      edgeDistanceM: edgeDistanceM,
      accuracyM: fix?.accuracyM,
    );
    if (confirmed != true || !mounted) return;
    await widget.controller.confirm(campus);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final results = _results();
    return LiquidGlassPage(
      title: '搜索校区',
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.s2,
                AppSpacing.page,
                AppSpacing.s1,
              ),
              child: CupertinoSearchTextField(
                controller: _queryController,
                autofocus: true,
                onChanged: (value) => setState(() => _query = value),
                placeholder: '搜索学校或校区',
                style: AppText.body.copyWith(color: c.textPrimary),
                placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
                itemColor: c.textTertiary,
                backgroundColor: c.bgSecondary,
                borderRadius: BorderRadius.circular(AppRadius.s),
              ),
            ),
            Expanded(
              child: results.isEmpty
                  ? const EmptyState(title: '没有找到这个校区')
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.page,
                        AppSpacing.s1,
                        AppSpacing.page,
                        AppSpacing.s3,
                      ),
                      children: [
                        GlassCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < results.length; i++) ...[
                                if (i > 0) const IosInsetSeparator(),
                                _SearchResultRow(
                                  key: ValueKey(
                                    'search-result-${results[i].id}',
                                  ),
                                  campus: results[i],
                                  onTap: () => _pick(results[i]),
                                ),
                              ],
                            ],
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

class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({
    super.key,
    required this.campus,
    required this.onTap,
  });

  final Campus campus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 52),
      pressedOpacity: 0.55,
      onPressed: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s2),
          child: Row(
            children: [
              const IosIconTile(CupertinoIcons.location_fill),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  campus.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body.copyWith(color: c.textPrimary),
                ),
              ),
              const SizedBox(width: AppSpacing.s1),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 18,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
