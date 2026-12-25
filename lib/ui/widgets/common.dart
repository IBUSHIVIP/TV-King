import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import '../../core/site_client.dart';
import '../theme.dart';

/// 海报图片：空地址/失败/加载中都显示占位底图。
class PosterImage extends StatelessWidget {
  const PosterImage({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _placeholder(context);
    return Image.network(
      url,
      fit: BoxFit.cover,
      headers: const {
        'User-Agent': SiteClient.userAgent,
        'Referer': 'https://103.51.147.112:51120/',
      },
      errorBuilder: (context, _, _) => _placeholder(context),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return Stack(
          fit: StackFit.expand,
          children: [
            _placeholder(context),
            Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: context.c.accent,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _placeholder(BuildContext context) {
    final c = context.c;
    return Container(
      color: c.surfaceRaised,
      alignment: Alignment.center,
      child: Icon(Icons.movie_outlined, color: c.textTertiary, size: 34),
    );
  }
}

/// 海报卡片（首页 / 搜索 / 影视库共用）。
class VideoCardTile extends StatelessWidget {
  const VideoCardTile({super.key, required this.card, required this.onTap});

  final VideoCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    final compact = isCompactWidth(context);
    final meta = (card.meta != null && card.meta!.isNotEmpty)
        ? card.meta!
        : (card.category ?? '');
    final label = [
      card.title,
      if (meta.isNotEmpty) meta,
      if (card.note.isNotEmpty) card.note,
    ].join('，');
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    PosterImage(url: card.cover),
                    if (card.note.isNotEmpty)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            card.note,
                            style: TextStyle(
                              fontSize: compact ? 12 : 11.5,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(height: compact ? 6 : 7),
            Text(
              card.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.titleSmall?.copyWith(fontSize: compact ? 14.5 : 13.5),
            ),
            if (meta.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(
                    fontSize: compact ? 12.5 : 11.5,
                    color: c.textTertiary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 加载中的骨架屏网格：保持与影片网格相同的排版，加载完成时页面不跳动。
/// 系统开启「减弱动态效果」时不闪烁，只显示静态占位。
class SkeletonGrid extends StatefulWidget {
  const SkeletonGrid({super.key});

  @override
  State<SkeletonGrid> createState() => _SkeletonGridState();
}

class _SkeletonGridState extends State<SkeletonGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 1.0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final box = BoxDecoration(
      color: c.surfaceRaised,
      borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
    );
    final grid = LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: KekysSpace.grid(context),
        gridDelegate: gridDelegateFor(constraints.maxWidth),
        itemCount: 24,
        itemBuilder: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 2 / 3,
              child: DecoratedBox(
                decoration: box.copyWith(
                  borderRadius: BorderRadius.circular(KekysSpace.radiusCard),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: 104,
              height: 11,
              child: DecoratedBox(decoration: box),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 64,
              height: 9,
              child: DecoratedBox(decoration: box),
            ),
          ],
        ),
      ),
    );
    if (reduceMotion) return grid;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.5, end: 1.0).animate(_controller),
      child: grid,
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.text = '正在加载…'});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        liveRegion: true,
        label: text,
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              const SizedBox(height: 14),
              Text(text, style: context.t.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '重试',
    this.extra,
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final t = context.t;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 42, color: c.accentInk),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: c.textPrimary),
              ),
              if ((onRetry != null) || extra != null) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    if (onRetry != null)
                      FilledButton.icon(
                        onPressed: onRetry,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(retryLabel),
                      ),
                    ?extra,
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined, size: 44, color: c.textTertiary),
            const SizedBox(height: 10),
            Text(
              text,
              textAlign: TextAlign.center,
              style: context.t.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}