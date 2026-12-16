import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';

import '../config/app_config.dart';
import '../theme/app_tokens.dart';

/// 地图上固定显示的 OSM 署名（ODbL 要求，不折叠、不隐藏）。
///
/// 放在 [FlutterMap] 的 children 里或地图同级的 Stack 上都可以。
class OsmAttribution extends StatelessWidget {
  const OsmAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.s1),
      child: SimpleAttributionLayer(
        backgroundColor: c.bg.withValues(alpha: 0.92),
        foregroundColor: c.textSecondary,
        builder: (context) => Text(
          AppConfig.osmAttributionText,
          style: AppText.caption.copyWith(color: c.textSecondary),
        ),
      ),
    );
  }
}
