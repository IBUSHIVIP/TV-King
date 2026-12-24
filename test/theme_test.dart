import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kekys/ui/theme.dart';

void main() {
  group('色板对比度（WCAG 2.x，I6 / apple-design 可访问性）', () {
    for (final entry in {'深色': KekysPalette.dark, '浅色': KekysPalette.light}.entries) {
      final name = entry.key;
      final p = entry.value;

      test('$name：正文/次级/三级文字在四种底色上都 ≥ 4.5:1', () {
        final backgrounds = {
          'bg': p.bg,
          'surface': p.surface,
          'surfaceRaised': p.surfaceRaised,
          'surfaceInput': p.surfaceInput,
        };
        for (final bg in backgrounds.entries) {
          for (final fg in {
            'textPrimary': p.textPrimary,
            'textSecondary': p.textSecondary,
            'textTertiary': p.textTertiary,
            'accentInk': p.accentInk,
          }.entries) {
            final ratio = contrastRatio(fg.value, bg.value);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason: '$name ${fg.key} on ${bg.key} = ${ratio.toStringAsFixed(2)}',
            );
          }
        }
      });

      test('$name：琥珀填充上的文字、错误文字、焦点环都 ≥ 4.5:1', () {
        expect(contrastRatio(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
        expect(
          contrastRatio(p.dangerText, p.dangerSurface),
          greaterThanOrEqualTo(4.5),
        );
        expect(contrastRatio(p.dangerText, p.surface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(p.focusRing, p.surface), greaterThanOrEqualTo(3.0));
        expect(contrastRatio(p.focusRing, p.bg), greaterThanOrEqualTo(3.0));
      });

      test('$name：强调填充与底色、表面之间 ≥ 3:1（非文本对比）', () {
        expect(contrastRatio(p.accent, p.surface), greaterThanOrEqualTo(3.0));
        expect(contrastRatio(p.accent, p.bg), greaterThanOrEqualTo(3.0));
      });
    }
  });

  group('主题与响应式刻度', () {
    test('深浅两套与紧凑/常规两种版式都能构建，并挂上扩展', () {
      for (final theme in [
        KekysTheme.dark(),
        KekysTheme.dark(compact: true),
        KekysTheme.light(),
        KekysTheme.light(compact: true),
      ]) {
        expect(theme.extension<KekysPalette>(), isNotNull);
        expect(theme.extension<KekysLayout>(), isNotNull);
      }
      expect(KekysTheme.dark(compact: true).extension<KekysLayout>()!.compact, isTrue);
      expect(KekysTheme.light().extension<KekysLayout>()!.compact, isFalse);
    });

    test('手机字号比桌面大，且最小字号不低于 11.5', () {
      final compact = KekysTheme.dark(compact: true).textTheme;
      final desktop = KekysTheme.dark().textTheme;
      expect(compact.bodyLarge!.fontSize!, greaterThan(desktop.bodyLarge!.fontSize!));
      expect(compact.bodyMedium!.fontSize!, greaterThanOrEqualTo(15));
      expect(compact.labelSmall!.fontSize!, greaterThanOrEqualTo(11.5));
      // 不用极细字重（HIG：避免 Light / Thin）。
      for (final style in [
        compact.bodyMedium,
        desktop.bodyMedium,
        compact.labelMedium,
        desktop.labelMedium,
      ]) {
        expect(style!.fontWeight!.index, greaterThanOrEqualTo(FontWeight.w400.index));
      }
    });

    test('控件最小高度：手机 ≥ 44，桌面 ≥ 28', () {
      final compact = KekysTheme.dark(compact: true);
      final desktop = KekysTheme.dark();
      expect(compact.filledButtonTheme.style!.minimumSize!.resolve({})!.height, 44);
      expect(desktop.filledButtonTheme.style!.minimumSize!.resolve({})!.height, 34);
      expect(compact.iconButtonTheme.style!.minimumSize!.resolve({})!.width, 44);
      expect(desktop.iconButtonTheme.style!.minimumSize!.resolve({})!.width, greaterThanOrEqualTo(28));
      expect(compact.textButtonTheme.style!.minimumSize!.resolve({})!.height, 44);
      expect(desktop.textButtonTheme.style!.minimumSize!.resolve({})!.height, greaterThanOrEqualTo(28));
    });

    test('网格列宽随宽度分档：窄屏卡片更窄更高', () {
      final narrow = gridDelegateFor(380) as SliverGridDelegateWithMaxCrossAxisExtent;
      final mid = gridDelegateFor(800) as SliverGridDelegateWithMaxCrossAxisExtent;
      final wide = gridDelegateFor(1400) as SliverGridDelegateWithMaxCrossAxisExtent;
      expect(narrow.maxCrossAxisExtent, lessThan(mid.maxCrossAxisExtent));
      expect(mid.maxCrossAxisExtent, lessThan(wide.maxCrossAxisExtent));
      // 卡片高宽比越小，卡片越高（标题/角标在紧凑宽度下更不容易被挤压）。
      expect(narrow.childAspectRatio, lessThan(wide.childAspectRatio));
    });

    test('播放页固定深色色板', () {
      final p = KekysTheme.dark().extension<KekysPalette>()!;
      expect(identical(kPlayerPalette, p) || kPlayerPalette.bg == p.bg, isTrue);
      expect(kPlayerPalette.isDark, isTrue);
      expect(contrastRatio(kPlayerPalette.textTertiary, kPlayerPalette.bg), greaterThanOrEqualTo(4.5));
    });
  });
}