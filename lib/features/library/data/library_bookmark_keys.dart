import 'package:shinga/features/library/domain/library_models.dart';

/// Stable storage keys for bookmark dictionary values.
abstract final class LibraryBookmarkKeys {
  static const _icons = <BookmarkIcon, String>{
    BookmarkIcon.book: 'book',
    BookmarkIcon.openBook: 'openBook',
    BookmarkIcon.closedBook: 'closedBook',
    BookmarkIcon.library: 'library',
    BookmarkIcon.bookmark: 'bookmark',
    BookmarkIcon.bookmarkOutline: 'bookmarkOutline',
    BookmarkIcon.bookmarks: 'bookmarks',
    BookmarkIcon.folder: 'folder',
    BookmarkIcon.folderOpen: 'folderOpen',
    BookmarkIcon.archive: 'archive',
    BookmarkIcon.list: 'list',
    BookmarkIcon.layers: 'layers',
    BookmarkIcon.check: 'check',
    BookmarkIcon.tick: 'tick',
    BookmarkIcon.checkCircle: 'checkCircle',
    BookmarkIcon.clock: 'clock',
    BookmarkIcon.clockFilled: 'clockFilled',
    BookmarkIcon.calendar: 'calendar',
    BookmarkIcon.hourglass: 'hourglass',
    BookmarkIcon.play: 'play',
    BookmarkIcon.pause: 'pause',
    BookmarkIcon.stop: 'stop',
    BookmarkIcon.replay: 'replay',
    BookmarkIcon.block: 'block',
    BookmarkIcon.heart: 'heart',
    BookmarkIcon.heartOutline: 'heartOutline',
    BookmarkIcon.heartRounded: 'heartRounded',
    BookmarkIcon.brokenHeart: 'brokenHeart',
    BookmarkIcon.brokenHeartFilled: 'brokenHeartFilled',
    BookmarkIcon.star: 'star',
    BookmarkIcon.starOutline: 'starOutline',
    BookmarkIcon.starRounded: 'starRounded',
    BookmarkIcon.trophy: 'trophy',
    BookmarkIcon.medal: 'medal',
    BookmarkIcon.award: 'award',
    BookmarkIcon.crown: 'crown',
    BookmarkIcon.thumbUp: 'thumbUp',
    BookmarkIcon.thumbDown: 'thumbDown',
    BookmarkIcon.smile: 'smile',
    BookmarkIcon.sad: 'sad',
    BookmarkIcon.fire: 'fire',
    BookmarkIcon.lightning: 'lightning',
    BookmarkIcon.sun: 'sun',
    BookmarkIcon.moon: 'moon',
    BookmarkIcon.sparkles: 'sparkles',
    BookmarkIcon.ghost: 'ghost',
    BookmarkIcon.skull: 'skull',
    BookmarkIcon.sword: 'sword',
    BookmarkIcon.swords: 'swords',
    BookmarkIcon.shield: 'shield',
    BookmarkIcon.magicWand: 'magicWand',
    BookmarkIcon.magicWandOutline: 'magicWandOutline',
    BookmarkIcon.rocket: 'rocket',
    BookmarkIcon.globe: 'globe',
    BookmarkIcon.flower: 'flower',
    BookmarkIcon.leaf: 'leaf',
    BookmarkIcon.coffee: 'coffee',
    BookmarkIcon.coffeeOutline: 'coffeeOutline',
    BookmarkIcon.music: 'music',
    BookmarkIcon.gamepad: 'gamepad',
    BookmarkIcon.paw: 'paw',
    BookmarkIcon.food: 'food',
    BookmarkIcon.school: 'school',
    BookmarkIcon.science: 'science',
    BookmarkIcon.compass: 'compass',
    BookmarkIcon.palette: 'palette',
    BookmarkIcon.movie: 'movie',
    BookmarkIcon.flag: 'flag',
    BookmarkIcon.pin: 'pin',
    BookmarkIcon.eye: 'eye',
    BookmarkIcon.eyeOff: 'eyeOff',
    BookmarkIcon.lock: 'lock',
    BookmarkIcon.gift: 'gift',
    BookmarkIcon.diamond: 'diamond',
    BookmarkIcon.diamondOutline: 'diamondOutline',
    BookmarkIcon.puzzle: 'puzzle',
    BookmarkIcon.lightbulb: 'lightbulb',
    BookmarkIcon.cloud: 'cloud',
    BookmarkIcon.umbrella: 'umbrella',
    BookmarkIcon.anchor: 'anchor',
  };

  static const _builtins = <BuiltinBookmark, String>{
    BuiltinBookmark.reading: 'reading',
    BuiltinBookmark.completed: 'completed',
    BuiltinBookmark.dropped: 'dropped',
    BuiltinBookmark.planning: 'planning',
  };

  static final Map<String, BookmarkIcon> _iconsByKey = {
    for (final entry in _icons.entries) entry.value: entry.key,
  };
  static final Map<String, BuiltinBookmark> _builtinsByKey = {
    for (final entry in _builtins.entries) entry.value: entry.key,
  };

  /// Returns a persisted icon key.
  static String icon(BookmarkIcon value) => _icons[value]!;

  /// Rejects unknown persisted icon keys.
  static BookmarkIcon parseIcon(String key) =>
      _iconsByKey[key] ?? (throw FormatException('Unknown bookmark icon key: $key'));

  /// Returns a persisted built-in bookmark key.
  static String builtin(BuiltinBookmark value) => _builtins[value]!;

  /// Rejects unknown persisted built-in keys.
  static BuiltinBookmark parseBuiltin(String key) =>
      _builtinsByKey[key] ?? (throw FormatException('Unknown built-in bookmark key: $key'));
}
