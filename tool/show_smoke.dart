// ignore_for_file: avoid_print
import 'package:kekys/data/site_repository.dart';

/// 影视库（/show）链路冒烟：直接打站点，验证筛选条件与分页解析。
Future<void> main() async {
  final repo = SiteRepository();
  final paths = ['/show/1------.html', '/show/1-----3-2.html'];
  String? sampleFilterUrl;
  for (final path in paths) {
    final sw = Stopwatch()..start();
    final page = await repo.fetchShow(path);
    print('[show] $path');
    print('  page=${page.page} items=${page.items.length} '
        'filters=${page.filters.map((g) => '${g.label}(${g.options.length})').join(', ')}');
    print('  prev=${page.prevUrl} next=${page.nextUrl} (${sw.elapsedMilliseconds}ms)');
    if (page.items.isNotEmpty) {
      final first = page.items.first;
      print('  first=${first.id} ${first.title} [${first.note}] ${first.cover}');
    }
    for (final g in page.filters) {
      for (final o in g.options) {
        if (o.active) print('  active: ${g.label} -> ${o.name}');
      }
    }
    if (sampleFilterUrl == null && page.filters.isNotEmpty) {
      // 取第一个「非全部」的选项，验证切换筛选
      final opts = page.filters.first.options;
      for (final o in opts) {
        if (!o.active) {
          sampleFilterUrl = o.url;
          break;
        }
      }
    }
  }

  if (sampleFilterUrl != null) {
    final sw = Stopwatch()..start();
    final page = await repo.fetchShow(sampleFilterUrl);
    print('[show] filtered $sampleFilterUrl');
    print('  page=${page.page} items=${page.items.length} next=${page.nextUrl} '
        '(${sw.elapsedMilliseconds}ms)');
    for (final g in page.filters) {
      for (final o in g.options) {
        if (o.active) print('  active: ${g.label} -> ${o.name}');
      }
    }
    if (page.items.isNotEmpty) {
      print('  first=${page.items.first.id} ${page.items.first.title}');
    }
  }
}