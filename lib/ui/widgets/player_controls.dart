import 'package:material_ui/material_ui.dart';

import '../../core/local_store.dart' show formatPlaybackTime;
import '../theme.dart';

/// 播放页顶部悬浮控制栏（圆角矩形浮层）。
///
/// 固定在视频区域正上方居中：第一行是播放/暂停、±10 秒、进度条、时间与全屏；
/// 第二行是音量、倍速、下一集、线路/选集。宽屏单行排布，窄屏自动折成三行。
/// 所有按钮都是圆角矩形 + 明确 tooltip / 语义标签，播放时 3 秒无操作自动淡出。
class PlayerControlBar extends StatelessWidget {
  const PlayerControlBar({
    super.key,
    required this.playing,
    required this.positionMs,
    required this.durationMs,
    required this.volume,
    required this.speedLabel,
    required this.canNext,
    required this.fullscreen,
    required this.onPlayPause,
    required this.onSeekStart,
    required this.onSeekChanged,
    required this.onSeekEnd,
    required this.onSeekBackward,
    required this.onSeekForward,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onCycleSpeed,
    required this.onNextEpisode,
    required this.onOpenPicker,
    required this.onToggleFullscreen,
    this.onHoverChanged,
  });

  final bool playing;
  final int positionMs;
  final int durationMs;
  final double volume;
  final String speedLabel;
  final bool canNext;
  final bool fullscreen;
  final VoidCallback onPlayPause;
  final ValueChanged<double>? onSeekStart;
  final ValueChanged<double>? onSeekChanged;
  final ValueChanged<double>? onSeekEnd;
  final VoidCallback onSeekBackward;
  final VoidCallback onSeekForward;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final VoidCallback onCycleSpeed;
  final VoidCallback onNextEpisode;
  final VoidCallback onOpenPicker;
  final VoidCallback onToggleFullscreen;
  final ValueChanged<bool>? onHoverChanged;

  static const Color _barBg = Color(0xF21B1F29);
  static const Color _border = Color(0x33FFFFFF);
  static const Color _ctrlBg = Color(0x1FFFFFFF);
  static const Color _textPrimary = Color(0xFFF5F7FA);
  static const Color _textSecondary = Color(0xFFC3CAD5);
  static const Color _trackInactive = Color(0xFF3D4656);
  static const Color _accent = Color(0xFFFFB020);
  static const Color _onAccent = Color(0xFF1A1300);

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => onHoverChanged?.call(true),
      onExit: (_) => onHoverChanged?.call(false),
      child: Container(
        decoration: BoxDecoration(
          color: _barBg,
          borderRadius: BorderRadius.circular(KekysSpace.radiusPanel),
          border: Border.all(color: _border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x73000000),
              blurRadius: 24,
              offset: Offset(0, 10),
            ),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 560;
            return compact ? _buildCompact() : _buildWide();
          },
        ),
      ),
    );
  }

  String get _volumeTooltip => volume <= 0.5 ? '取消静音（M）' : '静音（M）';

  IconData get _volumeIcon {
    if (volume <= 0.5) return Icons.volume_off_rounded;
    if (volume < 50) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  Widget _buildWide() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _PlayButton(
              playing: playing,
              width: 46,
              height: 38,
              onTap: onPlayPause,
            ),
            const SizedBox(width: 8),
            _IconCtrl(
              icon: Icons.replay_10_rounded,
              tooltip: '快退 10 秒（←）',
              onTap: onSeekBackward,
              size: 38,
            ),
            const SizedBox(width: 6),
            _IconCtrl(
              icon: Icons.forward_10_rounded,
              tooltip: '快进 10 秒（→）',
              onTap: onSeekForward,
              size: 38,
            ),
            const SizedBox(width: 10),
            _TimeLabel(_fmt(positionMs), width: 52),
            Expanded(child: _progressSlider()),
            _TimeLabel(_fmt(durationMs), width: 52, alignEnd: true),
            const SizedBox(width: 6),
            _fullscreenButton(size: 38),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            _IconCtrl(
              icon: _volumeIcon,
              tooltip: _volumeTooltip,
              onTap: onToggleMute,
              size: 38,
            ),
            const SizedBox(width: 6),
            SizedBox(width: 110, height: 30, child: _volumeSlider()),
            const Spacer(),
            _LabelCtrl(
              icon: Icons.speed_rounded,
              label: speedLabel,
              tooltip: '切换倍速（当前 $speedLabel）',
              onTap: onCycleSpeed,
              height: 36,
            ),
            if (canNext) ...[
              const SizedBox(width: 8),
              _LabelCtrl(
                icon: Icons.skip_next_rounded,
                label: '下一集',
                tooltip: '下一集（N）',
                onTap: onNextEpisode,
                height: 36,
              ),
            ],
            const SizedBox(width: 8),
            _LabelCtrl(
              icon: Icons.swap_horiz_rounded,
              label: '线路 / 选集',
              tooltip: '换线路 / 选集',
              onTap: onOpenPicker,
              height: 36,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCompact() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _PlayButton(
              playing: playing,
              width: 44,
              height: 44,
              onTap: onPlayPause,
            ),
            const SizedBox(width: 4),
            _IconCtrl(
              icon: Icons.replay_10_rounded,
              tooltip: '快退 10 秒（←）',
              onTap: onSeekBackward,
              size: 44,
            ),
            const SizedBox(width: 4),
            _IconCtrl(
              icon: Icons.forward_10_rounded,
              tooltip: '快进 10 秒（→）',
              onTap: onSeekForward,
              size: 44,
            ),
            const Spacer(),
            _fullscreenButton(size: 44),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            _TimeLabel(_fmt(positionMs), width: 52),
            Expanded(child: _progressSlider()),
            _TimeLabel(_fmt(durationMs), width: 52, alignEnd: true),
          ],
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            _IconCtrl(
              icon: _volumeIcon,
              tooltip: _volumeTooltip,
              onTap: onToggleMute,
              size: 44,
            ),
            const Spacer(),
            _LabelCtrl(
              icon: Icons.speed_rounded,
              label: speedLabel,
              tooltip: '切换倍速（当前 $speedLabel）',
              onTap: onCycleSpeed,
              height: 44,
            ),
            if (canNext) ...[
              const SizedBox(width: 6),
              _IconCtrl(
                icon: Icons.skip_next_rounded,
                tooltip: '下一集（N）',
                onTap: onNextEpisode,
                size: 44,
              ),
            ],
            const SizedBox(width: 6),
            _IconCtrl(
              icon: Icons.swap_horiz_rounded,
              tooltip: '换线路 / 选集',
              onTap: onOpenPicker,
              size: 44,
            ),
          ],
        ),
      ],
    );
  }

  Widget _fullscreenButton({required double size}) {
    return _IconCtrl(
      icon: fullscreen
          ? Icons.fullscreen_exit_rounded
          : Icons.fullscreen_rounded,
      tooltip: fullscreen ? '退出全屏（Esc）' : '全屏（F）',
      onTap: onToggleFullscreen,
      size: size,
    );
  }

  Widget _progressSlider() {
    final maxMs = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final value = durationMs > 0
        ? positionMs.clamp(0, durationMs).toDouble()
        : 0.0;
    final enabled = durationMs > 0;
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: _accent,
        inactiveTrackColor: _trackInactive,
        disabledActiveTrackColor: _accent.withValues(alpha: 0.5),
        disabledInactiveTrackColor: _trackInactive.withValues(alpha: 0.5),
        thumbColor: _accent,
        disabledThumbColor: _accent.withValues(alpha: 0.5),
        overlayColor: _accent.withValues(alpha: 0.16),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 6,
          disabledThumbRadius: 5,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Semantics(
        label: '播放进度',
        child: Slider(
          value: value.clamp(0.0, maxMs),
          max: maxMs,
          onChanged: enabled ? onSeekChanged : null,
          onChangeStart: enabled ? onSeekStart : null,
          onChangeEnd: enabled ? onSeekEnd : null,
          semanticFormatterCallback: (v) => _fmt(v.round()),
        ),
      ),
    );
  }

  Widget _volumeSlider() {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: _accent,
        inactiveTrackColor: _trackInactive,
        thumbColor: _accent,
        overlayColor: _accent.withValues(alpha: 0.16),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Semantics(
        label: '音量',
        child: Slider(
          value: volume.clamp(0.0, 100.0),
          max: 100,
          onChanged: onVolumeChanged,
          semanticFormatterCallback: (v) => '${v.round()}%',
        ),
      ),
    );
  }

  static String _fmt(int ms) => formatPlaybackTime(ms < 0 ? 0 : ms);
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.playing,
    required this.width,
    required this.height,
    required this.onTap,
  });

  final bool playing;
  final double width;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = playing ? '暂停（空格）' : '播放（空格）';
    return Tooltip(
      message: label,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: 25,
        ),
        style: IconButton.styleFrom(
          backgroundColor: PlayerControlBar._accent,
          foregroundColor: PlayerControlBar._onAccent,
          minimumSize: Size(width, height),
          fixedSize: Size(width, height),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
          ),
        ),
      ),
    );
  }
}

class _IconCtrl extends StatelessWidget {
  const _IconCtrl({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.size,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
      side: const BorderSide(color: PlayerControlBar._border),
    );
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: IconButton(
          onPressed: onTap,
          icon: Icon(icon, size: size >= 44 ? 22 : 20),
          style: IconButton.styleFrom(
            foregroundColor: PlayerControlBar._textPrimary,
            backgroundColor: PlayerControlBar._ctrlBg,
            minimumSize: Size(size, size),
            fixedSize: Size(size, size),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: shape,
          ),
        ),
      ),
    );
  }
}

class _LabelCtrl extends StatelessWidget {
  const _LabelCtrl({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    required this.height,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: TextButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
        ),
        style: TextButton.styleFrom(
          foregroundColor: PlayerControlBar._textPrimary,
          backgroundColor: PlayerControlBar._ctrlBg,
          minimumSize: Size(0, height),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KekysSpace.radiusControl),
            side: const BorderSide(color: PlayerControlBar._border),
          ),
        ),
      ),
    );
  }
}

class _TimeLabel extends StatelessWidget {
  const _TimeLabel(this.text, {this.width, this.alignEnd = false});

  final String text;
  final double? width;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignEnd ? Alignment.centerRight : Alignment.center,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: PlayerControlBar._textSecondary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}