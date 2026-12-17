import 'package:flutter/cupertino.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../theme/app_tokens.dart';
import 'app_wallpaper.dart';

/// 统一的液态玻璃页面骨架：分组灰底 + 真实折射 AppBar + 透明内容区。
///
/// 推入式页面（房间详情、附近房间、加入房间、记录详情等）都使用它，
/// 让 `GlassAppBar` 的悬浮玻璃胶囊、滚动底层模糊和背景折射保持原生 iOS
/// 26/27 观感；页面内容自身只负责排版，不再各自铺纯色底。
class LiquidGlassPage extends StatelessWidget {
  const LiquidGlassPage({
    super.key,
    required this.child,
    this.title,
    this.leading,
    this.actions,
    this.bottomBar,
    this.resizeToAvoidBottomInset,
  });

  final Widget child;
  final String? title;
  final Widget? leading;
  final List<Widget>? actions;
  final Widget? bottomBar;
  final bool? resizeToAvoidBottomInset;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final canPop = Navigator.of(context).canPop();
    final effectiveLeading =
        leading ??
        (canPop
            ? GlassIconButton(
                key: const ValueKey('glass-back-button'),
                icon: Icon(
                  CupertinoIcons.chevron_back,
                  color: c.textPrimary,
                  size: 20,
                ),
                iconColor: c.textPrimary,
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null);
    final appBar = title == null
        ? null
        : GlassAppBar(
            title: Text(
              title!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.title.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            leading: effectiveLeading,
            actions: actions,
            centerTitle: true,
          );
    return GlassScaffold(
      background: const AppWallpaper(),
      appBar: appBar,
      bottomBar: bottomBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      body: appBar == null
          ? child
          : MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + 52,
                ),
                child: child,
              ),
            ),
    );
  }
}
