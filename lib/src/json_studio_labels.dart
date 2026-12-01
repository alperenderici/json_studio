/// Every user-facing string of [JsonStudio]. Override what you need, or use
/// a preset such as [JsonStudioLabels.turkish].
///
/// ```dart
/// JsonStudio(labels: const JsonStudioLabels(tree: 'Baum', text: 'Text'))
/// ```
class JsonStudioLabels {
  const JsonStudioLabels({
    this.tree = 'Tree',
    this.text = 'Text',
    this.search = 'Search',
    this.searchHint = 'Search keys and values',
    this.noResults = 'No results',
    this.invalidRegex = 'Invalid regular expression',
    this.nextMatch = 'Next match',
    this.previousMatch = 'Previous match',
    this.caseSensitive = 'Match case',
    this.regex = 'Regular expression',
    this.close = 'Close',
    this.expandAll = 'Expand all',
    this.collapseAll = 'Collapse all',
    this.format = 'Format',
    this.minify = 'Minify',
    this.sortKeys = 'Sort keys',
    this.copy = 'Copy',
    this.copied = 'Copied',
    this.undo = 'Undo',
    this.redo = 'Redo',
    this.more = 'More',
    this.valid = 'Valid JSON',
    this.invalid = 'Invalid JSON',
    this.emptyDocument = 'Empty document',
    this.startObject = 'Start with { }',
    this.startArray = 'Start with [ ]',
    this.showInText = 'Show in text',
    this.fixErrorsToEdit = 'Fix the errors to edit the tree',
    this.lines = 'lines',
    this.characters = 'chars',
    this.editValue = 'Edit value',
    this.renameKey = 'Rename key',
    this.changeType = 'Change type',
    this.addProperty = 'Add property',
    this.addItem = 'Add item',
    this.duplicate = 'Duplicate',
    this.moveUp = 'Move up',
    this.moveDown = 'Move down',
    this.copyPath = 'Copy path',
    this.copyValue = 'Copy value',
    this.delete = 'Delete',
    this.typeObject = 'Object',
    this.typeArray = 'Array',
    this.typeString = 'String',
    this.typeNumber = 'Number',
    this.typeBoolean = 'Boolean',
    this.typeNull = 'Null',
    this.invalidNumber = 'Not a valid number',
    this.keyExists = 'Key already exists',
  });

  /// Turkish preset.
  const JsonStudioLabels.turkish()
    : tree = 'Ağaç',
      text = 'Metin',
      search = 'Ara',
      searchHint = 'Anahtar ve değerlerde ara',
      noResults = 'Sonuç yok',
      invalidRegex = 'Geçersiz düzenli ifade',
      nextMatch = 'Sonraki eşleşme',
      previousMatch = 'Önceki eşleşme',
      caseSensitive = 'Büyük/küçük harf duyarlı',
      regex = 'Düzenli ifade',
      close = 'Kapat',
      expandAll = 'Tümünü aç',
      collapseAll = 'Tümünü kapat',
      format = 'Biçimlendir',
      minify = 'Küçült',
      sortKeys = 'Anahtarları sırala',
      copy = 'Kopyala',
      copied = 'Kopyalandı',
      undo = 'Geri al',
      redo = 'Yinele',
      more = 'Daha fazla',
      valid = 'Geçerli JSON',
      invalid = 'Geçersiz JSON',
      emptyDocument = 'Boş doküman',
      startObject = '{ } ile başla',
      startArray = '[ ] ile başla',
      showInText = 'Metinde göster',
      fixErrorsToEdit = 'Ağacı düzenlemek için hataları düzeltin',
      lines = 'satır',
      characters = 'karakter',
      editValue = 'Değeri düzenle',
      renameKey = 'Anahtarı yeniden adlandır',
      changeType = 'Türü değiştir',
      addProperty = 'Özellik ekle',
      addItem = 'Öğe ekle',
      duplicate = 'Çoğalt',
      moveUp = 'Yukarı taşı',
      moveDown = 'Aşağı taşı',
      copyPath = 'Yolu kopyala',
      copyValue = 'Değeri kopyala',
      delete = 'Sil',
      typeObject = 'Nesne',
      typeArray = 'Dizi',
      typeString = 'Metin',
      typeNumber = 'Sayı',
      typeBoolean = 'Mantıksal',
      typeNull = 'Boş',
      invalidNumber = 'Geçerli bir sayı değil',
      keyExists = 'Bu anahtar zaten var';

  final String tree;
  final String text;
  final String search;
  final String searchHint;
  final String noResults;
  final String invalidRegex;
  final String nextMatch;
  final String previousMatch;
  final String caseSensitive;
  final String regex;
  final String close;
  final String expandAll;
  final String collapseAll;
  final String format;
  final String minify;
  final String sortKeys;
  final String copy;
  final String copied;
  final String undo;
  final String redo;
  final String more;
  final String valid;
  final String invalid;
  final String emptyDocument;
  final String startObject;
  final String startArray;
  final String showInText;
  final String fixErrorsToEdit;
  final String lines;
  final String characters;
  final String editValue;
  final String renameKey;
  final String changeType;
  final String addProperty;
  final String addItem;
  final String duplicate;
  final String moveUp;
  final String moveDown;
  final String copyPath;
  final String copyValue;
  final String delete;
  final String typeObject;
  final String typeArray;
  final String typeString;
  final String typeNumber;
  final String typeBoolean;
  final String typeNull;
  final String invalidNumber;
  final String keyExists;
}
