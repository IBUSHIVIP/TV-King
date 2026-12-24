/// 应用内使用的纯数据模型（不依赖 Flutter / HTML 库）。
library;

class VideoCard {
  final String id;
  final String title;
  final String cover;
  final String note;
  final String? category;
  final String? meta;

  const VideoCard({
    required this.id,
    required this.title,
    required this.cover,
    this.note = '',
    this.category,
    this.meta,
  });
}

class Episode {
  final int index;
  final String title;
  final String playPath;

  const Episode({
    required this.index,
    required this.title,
    required this.playPath,
  });
}

class PlaySource {
  final String name;
  final String subtitle;
  final List<Episode> episodes;

  const PlaySource({
    required this.name,
    required this.subtitle,
    required this.episodes,
  });
}

class FilterOption {
  final String name;
  final String url;
  final bool active;

  const FilterOption({
    required this.name,
    required this.url,
    required this.active,
  });
}

class FilterGroup {
  final String label;
  final List<FilterOption> options;

  const FilterGroup({required this.label, required this.options});
}

/// 影视库（`/show/{type}-{class}-{area}-{lang}-{year}-{order}-{page}.html`）的一页。
class ShowPage {
  final List<FilterGroup> filters;
  final List<VideoCard> items;
  final String? prevUrl;
  final String? nextUrl;
  final int page;

  const ShowPage({
    required this.filters,
    required this.items,
    required this.prevUrl,
    required this.nextUrl,
    required this.page,
  });
}

class VideoDetail {
  final String id;
  final String title;
  final String cover;
  final List<String> tags;
  final String director;
  final String actors;
  final String description;
  final List<PlaySource> sources;

  const VideoDetail({
    required this.id,
    required this.title,
    required this.cover,
    required this.tags,
    required this.director,
    required this.actors,
    required this.description,
    required this.sources,
  });
}