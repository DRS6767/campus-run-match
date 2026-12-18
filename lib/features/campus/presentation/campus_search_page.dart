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
  String? _city;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<Campus> _visibleCampuses() => widget.controller.campuses
      .where((campus) => campus.status != CampusStatus.rejected)
      .toList(growable: false);

  List<String> _cities() {
    final cities = <String>[];
    for (final campus in _visibleCampuses()) {
      if (campus.city.isNotEmpty && !cities.contains(campus.city)) {
        cities.add(campus.city);
      }
    }
    return cities;
  }

  List<Campus> _results(String? activeCity) {
    final q = _query.trim().toLowerCase();
    final all = _visibleCampuses();
    final scoped = activeCity == null
        ? all
        : all.where((campus) => campus.city == activeCity);
    if (q.isEmpty) return scoped.toList(growable: false);
    return scoped
        .where((campus) {
          final haystack = [
            campus.school,
            campus.campusName,
            campus.city,
            campus.district,
            campus.province,
            campus.displayName,
          ].join(' ').toLowerCase();
          return haystack.contains(q);
        })
        .toList(growable: false);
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
    final cities = _cities();
    final activeCity = _city != null && cities.contains(_city) ? _city : null;
    final results = _results(activeCity);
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
                placeholder: '搜索学校、校区或城市',
                style: AppText.body.copyWith(color: c.textPrimary),
                placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
                itemColor: c.textTertiary,
                backgroundColor: c.bgSecondary,
                borderRadius: BorderRadius.circular(AppRadius.s),
              ),
            ),
            _CityFilterBar(
              cities: cities,
              activeCity: activeCity,
              onChanged: (city) => setState(() => _city = city),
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

class _CityFilterBar extends StatelessWidget {
  const _CityFilterBar({
    required this.cities,
    required this.activeCity,
    required this.onChanged,
  });

  final List<String> cities;
  final String? activeCity;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final entries = <(String?, String)>[
      (null, '全部'),
      for (final city in cities) (city, city),
    ];
    return SizedBox(
      height: AppSpacing.minTouch,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.s1),
        itemBuilder: (context, index) {
          final (value, label) = entries[index];
          return _CityChip(
            key: ValueKey('city-filter-${value ?? 'all'}'),
            label: label,
            selected: value == activeCity,
            onTap: () => onChanged(value),
          );
        },
      ),
    );
  }
}

class _CityChip extends StatelessWidget {
  const _CityChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, AppSpacing.minTouch),
      pressedOpacity: 0.6,
      onPressed: () {
        if (selected) return;
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.accent : c.bgSecondary,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: selected ? c.accent : c.separator,
              width: 0.5,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: AppText.caption.copyWith(
              color: selected ? c.onAccent : c.textSecondary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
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
