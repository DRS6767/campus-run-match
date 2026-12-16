import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state.dart';
import '../application/campus_selection_controller.dart';
import '../domain/campus.dart';
import '../domain/location_fix.dart';
import 'campus_confirm_sheet.dart';

/// 搜索校区页：搜全部已收录校区（不受 1000 m 限制），选中后走同一个确认 sheet。
class CampusSearchPage extends StatefulWidget {
  const CampusSearchPage({
    super.key,
    required this.controller,
    this.lastFix,
  });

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
    return CupertinoPageScaffold(
      backgroundColor: c.bg,
      navigationBar: CupertinoNavigationBar(
        middle: const Text('搜索校区'),
        backgroundColor: c.bg,
        border: Border(bottom: BorderSide(color: c.separator, width: 0.5)),
      ),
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
                      padding: const EdgeInsets.only(
                        top: AppSpacing.s1,
                        bottom: AppSpacing.s3,
                      ),
                      children: [
                        for (final campus in results)
                          _SearchResultRow(
                            key: ValueKey('search-result-${campus.id}'),
                            campus: campus,
                            onTap: () => _pick(campus),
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
  const _SearchResultRow({super.key, required this.campus, required this.onTap});

  final Campus campus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.page,
            vertical: AppSpacing.s1,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSpacing.minTouch),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                campus.displayName,
                style: AppText.body.copyWith(color: c.textPrimary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}