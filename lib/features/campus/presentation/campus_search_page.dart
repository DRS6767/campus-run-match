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
import '../domain/campus_search.dart';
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
  String? _province;
  String? _city;
  CampusSearchIndex? _index;
  final Map<String, _SearchResultRow> _rowCache = {};

  @override
  void didUpdateWidget(covariant CampusSearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lastFix != widget.lastFix) _rowCache.clear();
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  CampusSearchIndex _ensureIndex() {
    final campuses = widget.controller.campuses;
    final cached = _index;
    if (cached != null && identical(cached.source, campuses)) return cached;
    final index = CampusSearchIndex(campuses);
    _index = index;
    _rowCache.clear();
    return index;
  }

  Future<void> _pick(Campus campus) async {
    final fix = widget.lastFix?.normalized();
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

  String _formatDistance(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    final km = meters / 1000;
    return km < 10
        ? '${km.toStringAsFixed(1)} km'
        : '${km.toStringAsFixed(0)} km';
  }

  _SearchResultRow _rowFor(Campus campus, double? distanceM) {
    return _rowCache.putIfAbsent(
      campus.id,
      () => _SearchResultRow(
        key: ValueKey('search-result-${campus.id}'),
        campus: campus,
        distanceLabel: distanceM == null ? null : _formatDistance(distanceM),
        onTap: () => _pick(campus),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final index = _ensureIndex();
    final activeProvince =
        _province != null && index.provinces.contains(_province)
        ? _province
        : null;
    final cities = index.citiesIn(activeProvince);
    final activeCity = _city != null && cities.contains(_city) ? _city : null;
    final rawResults = index.search(
      query: _query,
      province: activeProvince,
      city: activeCity,
    );
    final fix = widget.lastFix?.normalized();
    final List<Campus> results;
    final Map<String, double>? distances;
    if (fix == null) {
      results = rawResults;
      distances = null;
    } else {
      final computed = <String, double>{
        for (final campus in rawResults)
          campus.id: haversineMeters(fix.coordinate, campus.center),
      };
      results = List<Campus>.of(rawResults)
        ..sort((a, b) => computed[a.id]!.compareTo(computed[b.id]!));
      distances = computed;
    }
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
                placeholder: '搜索学校、校区、城市或简称',
                style: AppText.body.copyWith(color: c.textPrimary),
                placeholderStyle: AppText.body.copyWith(color: c.textTertiary),
                itemColor: c.textTertiary,
                backgroundColor: c.bgSecondary,
                borderRadius: BorderRadius.circular(AppRadius.s),
              ),
            ),
            _FilterBar(
              keyPrefix: 'province-filter',
              entries: [
                (null, '全部'),
                for (final province in index.provinces)
                  (province, CampusSearchIndex.provinceShortName(province)),
              ],
              active: activeProvince,
              onChanged: (province) => setState(() {
                _province = province;
                _city = null;
              }),
            ),
            _FilterBar(
              keyPrefix: 'city-filter',
              listKey: ValueKey('city-filter-list-${activeProvince ?? 'all'}'),
              entries: [(null, '全部'), for (final city in cities) (city, city)],
              active: activeCity,
              onChanged: (city) => setState(() => _city = city),
            ),
            if (results.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.page + AppSpacing.s1,
                  AppSpacing.s1,
                  AppSpacing.page + AppSpacing.s1,
                  AppSpacing.s1,
                ),
                child: Row(
                  children: [
                    Text(
                      '共 ${results.length} 个校区',
                      key: const ValueKey('search-result-count'),
                      style: AppText.caption.copyWith(color: c.textTertiary),
                    ),
                    const Spacer(),
                    if (fix != null)
                      Text(
                        '已按距离排序',
                        key: const ValueKey('search-sorted-by-distance'),
                        style: AppText.caption.copyWith(color: c.textTertiary),
                      ),
                  ],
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
                                _rowFor(results[i], distances?[results[i].id]),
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

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.keyPrefix,
    required this.entries,
    required this.active,
    required this.onChanged,
    this.listKey,
  });

  final String keyPrefix;
  final Key? listKey;
  final List<(String?, String)> entries;
  final String? active;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: AppSpacing.minTouch,
      child: ListView.separated(
        key: listKey,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.s1),
        itemBuilder: (context, index) {
          final (value, label) = entries[index];
          return _FilterChip(
            key: ValueKey('$keyPrefix-${value ?? 'all'}'),
            label: label,
            selected: value == active,
            onTap: () => onChanged(value),
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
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
    this.distanceLabel,
  });

  final Campus campus;
  final VoidCallback onTap;
  final String? distanceLabel;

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
              if (distanceLabel != null) ...[
                const SizedBox(width: AppSpacing.s1),
                Text(
                  distanceLabel!,
                  maxLines: 1,
                  style: AppText.caption.copyWith(color: c.textTertiary),
                ),
              ],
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
